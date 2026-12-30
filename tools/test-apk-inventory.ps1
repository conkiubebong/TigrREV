param(
    [string]$ModuleRoot,
    [switch]$IncludeElfFixture,
    [switch]$RunNativeRanges,
    [switch]$RunNativeSet,
    [switch]$RunArm64DirectCalls,
    [string]$WslAapt,
    [string]$WslFramework,
    [string]$WslRv64Clang,
    [string]$WslRv64Objdump,
    [string]$D8Jar,
    [string]$JdkBin
)

$ErrorActionPreference = "Stop"
$repoRoot = Split-Path -Parent $PSScriptRoot
if (-not $ModuleRoot) { $ModuleRoot = Split-Path -Parent $repoRoot }
if ($WslRv64Objdump -and -not $WslRv64Clang) {
    throw 'pass -WslRv64Clang with -WslRv64Objdump to run the RV64 runtime fixture'
}

Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem

# Ported pure-Tigr FFI oracles (.tg) that replace the Python ctypes oracles.
# @extern/FFI only runs in a native build, so these cannot be `daomai run`:
# build each once to a native binary under /tmp and reuse it. Native Tigr
# sys.argv excludes the program name, so the invocations below pass exactly the
# same real arguments the python3 calls did (the script name is simply dropped).
$script:TgOracleBinaries = @{}
function Resolve-TgOracle {
    param([string]$WslRepo, [string]$RelativeTgPath, [string]$OutName)
    if (-not $script:TgOracleBinaries.ContainsKey($OutName)) {
        $out = "/tmp/$OutName"
        & wsl.exe -- /usr/local/bin/daomai build "$WslRepo/$RelativeTgPath" `
            --path "$WslRepo/modules/tigr_process" --path "$WslRepo/modules/tigr_posix" -o $out
        if ($LASTEXITCODE -ne 0) { throw "could not build the Tigr oracle $RelativeTgPath" }
        $script:TgOracleBinaries[$OutName] = $out
    }
    return $script:TgOracleBinaries[$OutName]
}

function Get-Rv64FixtureInstructions {
    param([string]$Symbol, [string]$Path)
    $dump = @(& wsl.exe -- $WslRv64Objdump "--disassemble=$Symbol" $Path)
    if ($LASTEXITCODE -ne 0) { throw "GNU objdump failed for $Symbol in $Path" }
    foreach ($line in $dump) {
        if ($line -cmatch '^\s*[0-9a-f]+:\s+([0-9a-f]+)\s+(.*)$') {
            $opcode = $Matches[1]
            if ($Matches[2] -cmatch '^jal\s+[0-9a-f]+ <mix>$') { 'jal mix' }
            else { $opcode }
        }
    }
}

function Write-ApkEntries {
    param([string]$Path, [string[]]$Names, [string]$DexPath, [string]$ManifestPath)
    $archive = [System.IO.Compression.ZipFile]::Open(
        $Path, [System.IO.Compression.ZipArchiveMode]::Create)
    try {
        foreach ($name in $Names) {
            if ($name -ceq "AndroidManifest.xml" -and $ManifestPath) {
                $null = [System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile(
                    $archive, $ManifestPath, $name)
            } elseif ($name -ceq "classes.dex" -and $DexPath) {
                $null = [System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile(
                    $archive, $DexPath, $name)
            } else {
                $null = $archive.CreateEntry($name)
            }
        }
    } finally {
        $archive.Dispose()
    }
}

function Test-DexSplitBundle {
    param([string]$Cli, [string]$Work, [string]$ManifestWriter, [string]$Manifest)

    $java = 'java'
    $javac = 'javac'
    if ($JdkBin) {
        $java = Join-Path $JdkBin 'java.exe'
        $javac = Join-Path $JdkBin 'javac.exe'
    }
    $classes = (New-Item -ItemType Directory (Join-Path $Work 'bundle-jvm')).FullName
    $sources = @(Get-ChildItem tests/fixtures/dex-apk-set/*.java | ForEach-Object FullName)
    & $javac -Xlint:-options --release 8 -d $classes @sources
    if ($LASTEXITCODE -ne 0) { throw 'could not compile the Java split fixture' }

    $archives = @()
    $digests = @()
    $fixtureTypes = [ordered]@{ base = 'BundleEntry'; bridge = 'BundleBridge'; leaf = 'BundleLeaf' }
    foreach ($kind in $fixtureTypes.Keys) {
        $directory = (New-Item -ItemType Directory (Join-Path $Work "bundle-$kind")).FullName
        $type = $fixtureTypes[$kind]
        $inputs = @(Get-ChildItem "$classes/fixture/set/$type*.class" | ForEach-Object FullName)
        & $java -cp $D8Jar com.android.tools.r8.D8 --no-desugaring --min-api 23 --output $directory @inputs
        if ($LASTEXITCODE -ne 0) { throw "could not convert $type to DEX" }
        $memberManifest = $Manifest
        if ($kind -ne 'base') {
            $memberManifest = Join-Path $directory 'AndroidManifest.xml'
            & $ManifestWriter --split $kind 42 $memberManifest
            if ($LASTEXITCODE -ne 0) { throw "could not write the $kind manifest" }
        }
        $apk = Join-Path $Work "bundle-$kind.apk"
        $dex = Join-Path $directory 'classes.dex'
        Write-ApkEntries $apk @('AndroidManifest.xml', 'classes.dex') $dex $memberManifest
        $archives += $apk
        $digests += (Get-FileHash -LiteralPath $dex).Hash.ToLowerInvariant()
    }

    $methods = @(& $Cli dex-symbols $archives[0] classes.dex)
    if ($LASTEXITCODE -ne 0) { throw 'could not list fixture methods' }
    $offsets = @{}
    foreach ($line in $methods) {
        if ($line -match 'Lfixture/set/BundleEntry;->(entry|caught|guarded|cycle) code_off=(\d+)') {
            $offsets[$Matches[1]] = $Matches[2]
        }
    }
    if ($offsets.Count -ne 4) { throw "missing fixture methods: $methods" }

    $cases = @{
        entry = @('0','0','1','-1','-2147483648','9223372036854775807','2147483647','-9223372036854775808',
            '2147483647','9223372036854775807','-2147483648','-9223372036854775808')
        caught = @('0','0','1','0','-7','3','7','-3','-2147483648','-1','2147483647','2')
    }
    $random = [System.Random]::new(42)
    for ($i = 0; $i -lt 37; $i++) {
        $bytes = [byte[]]::new(8)
        $random.NextBytes($bytes)
        $cases.entry += @("$([BitConverter]::ToInt32($bytes, 0))", "$([BitConverter]::ToInt64($bytes, 0))")
    }
    foreach ($method in 'entry', 'caught') {
        $output = Join-Path $Work "bundle-$method.tg"
        $report = @(& $Cli export-dex-set-tigr 0 classes.dex $offsets[$method] $output @archives)
        $root = $report -cmatch '^dex_export function=\w+ arity=2 code_off='
        if ($LASTEXITCODE -ne 0 -or $root.Count -ne 1) { throw "could not export $method : $report" }
        $name = ($root[0] -split '[ =]')[2]
        $code = @(Get-Content -LiteralPath $output)
        $members = @(0, 2)
        if ($method -eq 'entry') { $members = @(0, 1, 2) }
        foreach ($member in $members) {
            if ($code -cnotcontains "# apk=$member member=classes.dex sha256=$($digests[$member])") {
                throw "missing member provenance for $method in APK $member"
            }
        }
        $arguments = $cases[$method]
        $reference = @(& $java -cp $classes fixture.set.BundleEntry $method @arguments)
        if ($LASTEXITCODE -ne 0) { throw "JVM oracle failed for $method" }
        for ($i = 0; $i -lt $arguments.Count; $i += 2) {
            $left = $arguments[$i]
            $right = $arguments[$i + 1]
            if ($right -eq '-9223372036854775808') { $right = '(-9223372036854775807 - 1)' }
            $code += "print($name($left, $right))"
        }
        $replay = Join-Path $Work "bundle-$method-replay.tg"
        $exe = Join-Path $Work "bundle-$method.exe"
        Set-Content -LiteralPath $replay -Encoding Ascii -Value $code
        & daomai build --strict --release --path . $replay -o $exe
        if ($LASTEXITCODE -ne 0) { throw "Tigr bundle failed to build for $method" }
        $actual = @(& $exe)
        if ($LASTEXITCODE -ne 0 -or $actual.Count -ne ($arguments.Count / 2) -or
            (($actual -join "`n") -cne ($reference -join "`n"))) {
            throw "Tigr bundle diverged from the JVM for $method"
        }
        Write-Host "APK DEX split $method matched the JVM ($($actual.Count) cases)"
    }

    $refused = Join-Path $Work 'bundle-refused.tg'
    $subset = @($archives[0], $archives[1])
    foreach ($case in @(
        @{ Method = 'guarded'; Apks = $archives; Error = 'unresolved static Dalvik call' },
        @{ Method = 'cycle'; Apks = $archives; Error = 'recursive Dalvik call chain' },
        @{ Method = 'entry'; Apks = $subset; Error = 'unresolved static Dalvik call' }
    )) {
        $apks = $case.Apks
        $report = @(& $Cli export-dex-set-tigr 0 classes.dex $offsets[$case.Method] $refused @apks)
        if ($LASTEXITCODE -ne 1 -or -not ($report -cmatch $case.Error) -or (Test-Path -LiteralPath $refused)) {
            throw "bundle refusal failed for $($case.Method): $report"
        }
    }
    Write-Host 'APK DEX split bundle refusals: ok'
}

function Test-NativeRanges {
    param([string]$Cli, [string]$Work, [string]$WorkRelative, [string]$WslWork, [string]$WslRepo)
    $lib = Join-Path $Work 'libunwind.so'
    $apk = Join-Path $Work 'unwind.apk'
    $member = 'lib/arm64-v8a/libunwind.so'
    & wsl.exe -- aarch64-linux-gnu-as "$WslRepo/tests/fixtures/apk-native-unwind.s" -o "$WslWork/unwind.o"
    if ($LASTEXITCODE -ne 0) { throw 'could not assemble the unwind fixture' }
    & wsl.exe -- aarch64-linux-gnu-ld -shared --eh-frame-hdr "$WslWork/unwind.o" -o "$WslWork/unwind-original.so"
    if ($LASTEXITCODE -ne 0) { throw 'could not link the unwind fixture' }
    $frames = @(& wsl.exe -- aarch64-linux-gnu-readelf --debug-dump=frames "$WslWork/unwind-original.so")
    if ($LASTEXITCODE -ne 0) { throw 'could not read the reference FDE ranges' }
    $spans = @($frames | ForEach-Object {
        if ($_ -match 'pc=([0-9a-f]+)\.\.([0-9a-f]+)') {
            @{ Start = [Convert]::ToInt64($Matches[1], 16); End = [Convert]::ToInt64($Matches[2], 16) }
        }
    })
    if ($spans.Count -ne 2 -or $spans[0].End - $spans[0].Start -ne 8) {
        throw 'unexpected reference FDE ranges'
    }
    & wsl.exe -- aarch64-linux-gnu-strip --strip-section-headers -o "$WslWork/libunwind.so" "$WslWork/unwind-original.so"
    if ($LASTEXITCODE -ne 0) { throw 'could not prepare the sectionless ELF fixture' }
    $file = [System.IO.File]::Open($lib, [System.IO.FileMode]::Open, [System.IO.FileAccess]::Write)
    try { $file.SetLength(12MB) } finally { $file.Dispose() }
    $zip = [System.IO.Compression.ZipFile]::Open($apk, [System.IO.Compression.ZipArchiveMode]::Create)
    try {
        $null = $zip.CreateEntry('AndroidManifest.xml')
        $null = [System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, $lib, $member)
    } finally {
        $zip.Dispose()
    }
    $originalApkDigest = (Get-FileHash -LiteralPath $apk).Hash
    $digest = (Get-FileHash -LiteralPath $lib).Hash.ToLowerInvariant()
    $identity = "apk_member=$member abi=arm64-v8a member_sha256=$digest"
    $ranges = @(& $Cli native-ranges $apk $member)
    if ($LASTEXITCODE -ne 0 -or $ranges -cnotcontains $identity -or
        $ranges -cnotcontains 'unwind_starts=2 verified_ranges=2') {
        throw "missing APK range provenance: $ranges"
    }
    foreach ($span in $spans) {
        if ($ranges -cnotcontains "unwind_start=$($span.Start) fde_pc_end=$($span.End)") {
            throw 'APK unwind range disagrees with GNU readelf'
        }
    }
    $output = "$WorkRelative/unnamed.tg"
    $report = @(& $Cli decompile-native-rva $apk $member "$($spans[0].Start)" $output)
    if ($LASTEXITCODE -ne 0 -or $report -cnotcontains 'start_source=unwind end_source=fde-pc-range' -or
        (Get-Content -LiteralPath $output -TotalCount 1) -cne "# $identity") {
        throw "missing address-based APK export provenance: $report"
    }
    & daomai build --strict --path . $output -o "$WorkRelative/unnamed.exe"
    if ($LASTEXITCODE -ne 0) { throw 'generated Tigr candidate failed to build' }
    $blocked = "$WorkRelative/refused.tg"
    foreach ($address in @(($spans[0].Start + 4), $spans[1].Start)) {
        $null = & $Cli decompile-native-rva $apk $member "$address" $blocked
        if ($LASTEXITCODE -eq 0 -or (Test-Path -LiteralPath $blocked)) {
            throw "export accepted an interior address or oversized range: $address"
        }
    }
    if ((Get-FileHash -LiteralPath $apk).Hash -cne $originalApkDigest) {
        throw 'APK was modified during analysis'
    }
    Write-Host 'APK native unwind ranges and address export: ok'
}

function Write-NativeSplit {
    param([string]$Apk, [string]$Manifest, [string]$Library, [string]$Member)
    $zip = [System.IO.Compression.ZipFile]::Open($Apk, [System.IO.Compression.ZipArchiveMode]::Create)
    try {
        $null = [System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, $Manifest, 'AndroidManifest.xml')
        $null = [System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, $Library, $Member)
    } finally {
        $zip.Dispose()
    }
}

function Test-NativeSet {
    param([string]$Cli, [string]$Work, [string]$WslWork, [string]$WslRepo,
          [string]$ManifestWriter, [string]$BaseManifest)
    foreach ($kind in @('main', 'support')) {
        & wsl.exe -- aarch64-linux-gnu-as "$WslRepo/tests/fixtures/apk-native-$kind.s" -o "$WslWork/set-$kind.o"
        if ($LASTEXITCODE -ne 0) { throw "could not assemble $kind" }
    }
    & wsl.exe -- aarch64-linux-gnu-ld -shared -soname libsupport.so "$WslWork/set-support.o" -o "$WslWork/set-support.so"
    if ($LASTEXITCODE -ne 0) { throw 'could not link split library' }
    & wsl.exe -- aarch64-linux-gnu-ld -shared "$WslWork/set-main.o" --no-as-needed "$WslWork/set-support.so" -o "$WslWork/set-main.so"
    if ($LASTEXITCODE -ne 0) { throw 'could not link base library' }
    $base = Join-Path $Work 'base-native-set.apk'
    $source = 'lib/arm64-v8a/libmain.so'
    $target = 'lib/arm64-v8a/libsupport.so'
    $support = Join-Path $Work 'set-support.so'
    Write-NativeSplit $base $BaseManifest (Join-Path $Work 'set-main.so') $source
    foreach ($case in @(
        @{ Name='feature'; Split='feature'; Version=42; Member=$target; Library=$support },
        @{ Name='duplicate'; Split='config.arm64'; Version=42; Member=$target; Library=$support },
        @{ Name='wrong-version'; Split='older'; Version=41; Member=$target; Library=$support },
        @{ Name='wrong-abi'; Split='badabi'; Version=42; Member=$target; Library=$BaseManifest },
        @{ Name='other-abi'; Split='config.x86'; Version=42; Member='lib/x86_64/libsupport.so'; Library=$support }
    )) {
        $manifest = Join-Path $Work "$($case.Name)-split.xml"
        & $ManifestWriter --split $case.Split $case.Version $manifest
        if ($LASTEXITCODE -ne 0) { throw "could not write $($case.Name) split manifest" }
        Write-NativeSplit (Join-Path $Work "$($case.Name)-native-set.apk") $manifest $case.Library $case.Member
    }
    $split = Join-Path $Work 'feature-native-set.apk'
    $prefix = "edge=DT_NEEDED from_apk=0 from=$source name=libsupport.so status="
    $digest = (Get-FileHash -LiteralPath $support).Hash.ToLowerInvariant()
    $baseDigest = (Get-FileHash -LiteralPath $base).Hash
    $splitDigest = (Get-FileHash -LiteralPath $split).Hash
    $report = @(& $Cli native-set $base $split)
    if ($LASTEXITCODE -ne 0 -or $report -cnotcontains "library apk=1 member=$target status=verified sha256=$digest" -or
        $report -cnotcontains "$($prefix)package_candidate to_apk=1 to=$target") {
        throw "split target was not identified: $report"
    }
    $dot = @(& $Cli native-set-dot $base $split)
    if ($LASTEXITCODE -ne 0 -or $dot[0] -cne 'digraph apk {' -or -not ($dot -match 'DT_NEEDED libsupport.so')) {
        throw 'missing cross-APK graph edge'
    }
    $duplicate = @(& $Cli native-set $base $split (Join-Path $Work 'duplicate-native-set.apk'))
    if ($LASTEXITCODE -ne 0 -or $duplicate -cnotcontains "$($prefix)ambiguous") { throw 'duplicate candidate was accepted' }
    $unverified = @(& $Cli native-set $base (Join-Path $Work 'wrong-abi-native-set.apk'))
    if ($LASTEXITCODE -ne 0 -or $unverified -cnotcontains "$($prefix)target_unverified") { throw 'invalid ELF target was accepted' }
    $absent = @(& $Cli native-set $base (Join-Path $Work 'other-abi-native-set.apk'))
    if ($LASTEXITCODE -ne 0 -or $absent -cnotcontains "$($prefix)not_packaged") { throw 'other ABI was accepted' }
    foreach ($bad in @(
        @{ A=$split; B=$base },
        @{ A=$base; B=(Join-Path $Work 'wrong-version-native-set.apk') }
    )) {
        $invalid = @(& $Cli native-set $bad.A $bad.B)
        if ($LASTEXITCODE -eq 0 -or ($invalid -match '^edge=')) { throw 'incompatible APK set was accepted' }
    }
    $repeatedSplit = @(& $Cli native-set $base $split $split)
    if ($LASTEXITCODE -eq 0 -or ($repeatedSplit -match '^edge=')) { throw 'duplicate split identity was accepted' }
    if ((Get-FileHash -LiteralPath $base).Hash -cne $baseDigest -or
        (Get-FileHash -LiteralPath $split).Hash -cne $splitDigest) {
        throw 'APK set was modified during analysis'
    }
    Write-Host 'APK native set: ok (cross-split dependency, ambiguity, ABI and manifest identity)'
}

function Test-Arm64DirectCalls {
    param([string]$Cli, [string]$Work, [string]$WorkRelative, [string]$WslWork, [string]$WslRepo)
    $library = Join-Path $Work 'libarm-call.so'
    $apk = Join-Path $Work 'arm-direct.apk'
    $member = 'lib/arm64-v8a/libarm-call.so'
    & wsl.exe -- aarch64-linux-gnu-as -o "$WslWork/arm-direct.o" "$WslRepo/tests/fixtures/apk-arm64-direct-call.s"
    if ($LASTEXITCODE -ne 0) { throw 'could not assemble the ARM64 call fixture' }
    & wsl.exe -- aarch64-linux-gnu-ld -shared -Bsymbolic -o "$WslWork/libarm-call.so" "$WslWork/arm-direct.o"
    if ($LASTEXITCODE -ne 0) { throw 'could not link the ARM64 APK member' }
    & wsl.exe -- aarch64-linux-gnu-ld -static -o "$WslWork/arm-direct-original" "$WslWork/arm-direct.o"
    if ($LASTEXITCODE -ne 0) { throw 'could not link the ARM64 call reference' }
    foreach ($function in @(@('arm_scalar_call', 4), @('arm_scalar_framed', 7), @('arm_xor', 2),
            @('arm_shifted_call', 4), @('arm_shifted', 2), @('arm_shift_suite_call', 4), @('arm_shift_suite', 5),
            @('arm_add_call', 4), @('arm_add', 2), @('arm_arithmetic_call', 4), @('arm_arithmetic', 5),
            @('arm_word_call', 4), @('arm_word_mix', 3), @('arm_extended_call', 4), @('arm_extended', 2),
            @('arm_extended_argument', 5), @('arm_narrow_extensions_call', 4), @('arm_narrow_extensions', 5),
            @('arm_full_extensions_call', 4), @('arm_full_extensions', 4),
            @('arm_word_extensions_call', 4), @('arm_word_extensions', 3),
            @('arm_cmp_unsigned', 7), @('arm_cmp_word_join', 7), @('arm_cmp_extended', 6),
            @('arm_select_call', 4), @('arm_select_chain', 9), @('arm_select_alias', 7), @('arm_select_word', 7))) {
        $encodings = foreach ($image in @('libarm-call.so', 'arm-direct-original')) {
            $dump = @(& wsl.exe -- aarch64-linux-gnu-objdump "--disassemble=$($function[0])" "$WslWork/$image")
            if ($LASTEXITCODE -ne 0) { throw "could not disassemble ARM64 fixture $image" }
            $code = @(foreach ($line in $dump) {
                if ($line -cmatch '^\s*[0-9a-f]+:\s+([0-9a-f]{8})\s+') { $Matches[1] }
            })
            if ($code.Count -ne $function[1]) { throw "unexpected ARM64 fixture length in $image" }
            $code -join ' '
        }
        if ($encodings[0] -cne $encodings[1]) { throw "ARM64 fixture encodings differ for $($function[0])" }
    }
    & wsl.exe -- qemu-aarch64 "$WslWork/arm-direct-original"
    if ($LASTEXITCODE -ne 0) { throw 'ARM64 fixture results did not match under QEMU' }
    $addresses = @{}
    $symbols = @(& wsl.exe -- aarch64-linux-gnu-nm --defined-only "$WslWork/libarm-call.so")
    if ($LASTEXITCODE -ne 0) { throw 'could not read the ARM64 symbols' }
    foreach ($line in $symbols) {
        if ($line -cmatch '^([0-9a-f]+) t (arm_\w+)$') {
            $addresses[$Matches[2]] = [Convert]::ToInt64($Matches[1], 16)
        }
    }
    if ($addresses.Count -ne 13) { throw 'expected thirteen local ARM64 target symbols' }
    $archive = [IO.Compression.ZipFile]::Open($apk, 'Create')
    try {
        $null = [IO.Compression.ZipFileExtensions]::CreateEntryFromFile(
            $archive, (Join-Path $repoRoot 'tests/fixtures/AndroidManifest.xml'), 'AndroidManifest.xml')
        $null = [IO.Compression.ZipFileExtensions]::CreateEntryFromFile($archive, $library, $member)
    } finally {
        $archive.Dispose()
    }
    $digest = (Get-FileHash -LiteralPath $library -Algorithm SHA256).Hash.ToLowerInvariant()
    $contract = Join-Path $Work 'arm-direct.abi'
    $header = 'TIGRSTUDIO_ELF_DIRECT_CALL_ABI/1'
    $extensionInputs = @('6,3', '-9223372036854775808,-1', '0,4294967296', '11,4294934657', '9223372036854775807,2147483648')
    $selectInputs = @('6,3', '-1,-9223372036854775808', '9223372036854775807,9223372036854775807',
        '0,4294967295', '-9223372036854775808,9223372036854775807')
    $verifiedCallers = @(
        @{ Name = 'arm_scalar_call'; Target = 'arm_xor'; Args = 'arg_x0, arg_x1'; Code = 'x0_v1 = arg_x0 \^ arg_x1'; Returns = @('5', '9223372036854775807', '4294967299', '4294967296') },
        @{ Name = 'arm_scalar_framed'; Target = 'arm_xor'; Args = 'x0_v1, arg_x1'; Code = 'x0_v1 = arg_x0 \^ arg_x1'; Returns = @('4', '0', '4294967296', '0') },
        @{ Name = 'arm_shifted_call'; Target = 'arm_shifted'; Args = 'arg_x0, arg_x1'; Code = 'x0_v1 = arg_x0 \^ .*<< 1'; Returns = @('0', '9223372036854775806', '4294967302', '8589934592') },
        @{ Name = 'arm_shift_suite_call'; Target = 'arm_shift_suite'; Args = 'arg_x0, arg_x1'; Code = 'x0_v1 = .*<< 31.*& 4294967295'; Returns = @('1', '1', '1', '2147483648') }
        @{ Name = 'arm_add_call'; Target = 'arm_add'; Args = 'arg_x0, arg_x1'; Code = 'x0_v1 = wrap_add_i64\(arg_x0, arg_x1\)';
           Inputs = @('9223372036854775807,1', '-9223372036854775808,-1', '4294967296,3');
           Returns = @('-9223372036854775808', '9223372036854775807', '4294967299') }
        @{ Name = 'arm_arithmetic_call'; Target = 'arm_arithmetic'; Args = 'arg_x0, arg_x1'; Code = 'x0_v1 = wrap_sub_i64\(x2_v3, 1\)';
           Inputs = @('9223372036854775807,0', '-9223372036854775808,-1', '9223372036854771712,0');
           Returns = @('-9223372036854771714', '-9223372036854771711', '9223372036854775807') }
        @{ Name = 'arm_word_call'; Target = 'arm_word_mix'; Args = 'arg_x0, arg_x1'; Code = 'x0_v1 = .* - 1.*& 4294967295';
           Inputs = @('4294967295,1', '0,0', '0,2147483648', '2147483648,0');
           Returns = @('0', '4294967295', '4294967295', '2147483647') }
        @{ Name = 'arm_extended_call'; Target = 'arm_extended'; Args = 'arg_x0, arg_x1';
           Code = 'x0_v1 = wrap_add_i64\(arg_x0, .*2147483648'; Inputs = $extensionInputs;
           Returns = @('18', '9223372036854775804', '0', '-130545', '9223372028264841215') }
        @{ Name = 'arm_extended_argument'; Target = 'arm_xor'; Args = 'x0_v1, arg_x1';
           Code = 'x0_v1 = wrap_add_i64\(arg_x0, .*2147483648'; Inputs = $extensionInputs;
           Returns = @('17', '-9223372036854775805', '4294967296', '-4294868338', '9223372026117357567') }
        @{ Name = 'arm_narrow_extensions_call'; Target = 'arm_narrow_extensions'; Args = 'arg_x0, arg_x1';
           Code = 'x0_v1 = wrap_sub_i64\(x2_v3, .*32768'; Inputs = $extensionInputs;
           Returns = @('-24', '-9223372036854250998', '0', '786177', '9223372036854775807') }
        @{ Name = 'arm_full_extensions_call'; Target = 'arm_full_extensions'; Args = 'arg_x0, arg_x1';
           Code = 'x0_v1 = wrap_add_i64\(x2_v2, .*<< 2'; Inputs = $extensionInputs;
           Returns = @('60', '-9223371968135299090', '8589934592', '77308823837', '-9223371998200070145') }
        @{ Name = 'arm_word_extensions_call'; Target = 'arm_word_extensions'; Args = 'arg_x0, arg_x1';
           Code = 'x0_v1 = .* - .*& 4294967295'; Inputs = $extensionInputs;
           Returns = @('48', '4294967282', '0', '63257', '4294967295') }
        @{ Name = 'arm_select_call'; Target = 'arm_select_chain'; Args = 'arg_x0, arg_x1';
           Code = '    x3_v1 = wrap_add_i64\(arg_x0, 1\)'; Inputs = $selectInputs;
           Returns = @('-441352763482306564', '9146810843189477887', '-9146810843189477376',
               '153122387328500224', '-9002695655113620992') }
    )
    foreach ($caller in $verifiedCallers) {
        $name = $caller.Name
        $target = $addresses[$caller.Target]
        [IO.File]::WriteAllLines($contract, [string[]]@($header, $digest, "$target|$($caller.Target)|i64|i64,i64"))
        $candidate = Join-Path $Work "$name.tg"
        $report = @(& $Cli decompile-native $apk $member $name $candidate --call-abi $contract)
        if ($LASTEXITCODE -ne 0 -or -not ($report -cmatch '^exported=.* complete=True warnings=0$')) {
            throw "ARM64 private-frame export was incomplete for $name"
        }
        $source = Get-Content -Raw -LiteralPath $candidate
        if ($source -cnotmatch "(?m)^def $name\(arg_x0: int, arg_x1: int\) -> int:" -or
                $source -cnotmatch "tigr_local_${target}\($($caller.Args)\) # ELF direct call ABI contract:" -or
                $source -cnotmatch "(?m)^    $($caller.Code)" -or
                $source -cnotmatch 'Private AArch64 ABI frame verified' -or
                $source -cmatch '(?m)^    stack_(save|restore)\(') {
            throw "ARM64 private-frame export lost ABI data or kept frame operations for $name"
        }
    }
    $target = $addresses['arm_xor']
    [IO.File]::WriteAllLines($contract, [string[]]@($header, $digest, "$target|arm_xor|i64|i64,i64"))
    foreach ($name in @('arm_stack_reader', 'arm_mismatched_frame', 'arm_extended_stack')) {
        $incomplete = Join-Path $Work "$name.tg"
        $report = @(& $Cli decompile-native $apk $member $name $incomplete --call-abi $contract)
        if ($LASTEXITCODE -ne 0 -or -not ($report -cmatch '^warning=ARM64 stack frame requires a target runtime adapter$')) {
            throw "ARM64 elided the unsupported frame in $name"
        }
    }
    foreach ($name in @('arm_stale_call', 'arm_select_stale_argument')) {
        $refused = Join-Path $Work "$name-refused.tg"
        $report = @(& $Cli decompile-native $apk $member $name $refused --call-abi $contract)
        if ($LASTEXITCODE -ne 1 -or -not ($report -cmatch 'unresolved call register 0') -or
                (Test-Path -LiteralPath $refused)) {
            throw "ARM64 accepted an unresolved call argument in $name"
        }
    }
    foreach ($unsupported in @('arm_flagged', 'arm_extended_flags')) {
        $candidate = Join-Path $Work "$unsupported.tg"
        $target = $addresses[$unsupported]
        [IO.File]::WriteAllLines($contract, [string[]]@($header, $digest, "$target|$unsupported|i64|i64,i64"))
        $report = @(& $Cli decompile-native $apk $member "${unsupported}_call" $candidate --call-abi $contract)
        if ($LASTEXITCODE -ne 0 -or -not ($report -ccontains 'warning=external call stub requires a target runtime adapter') -or
                -not ($report -ccontains 'warning=ARM64 stack frame requires a target runtime adapter')) {
            throw "ARM64 dropped a stub or frame warning for $unsupported"
        }
    }

    $verifiedPredicates = @(
        @{ Name = 'arm_cmp_unsigned'; Code = 'if \(\(arg_x0 \^ .*\) > \(arg_x1 \^ ';
           Inputs = @('6,3', '9223372036854775807,-9223372036854775808', '-1,0', '-9223372036854775808,9223372036854775807');
           Returns = @('6', '0', '-1', '-9223372036854775808') },
        @{ Name = 'arm_cmp_word_join'; Code = 'if \(.*arg_x0 & 2147483648.* < .*arg_x1 & 2147483648';
           Inputs = @('4294967295,1', '2147483647,2147483648', '4294967302,4294967303', '-2147483648,-1');
           Returns = @('1', '2147483647', '7', '4294967295') },
        @{ Name = 'arm_cmp_extended'; Code = 'if \(arg_x0 == .*arg_x1 & 2147483648.*<< 2';
           Inputs = @('-4,4294967295', '4,4294967297', '0,4294967296', '-1,4294967295');
           Returns = @('1', '1', '1', '0') }
        @{ Name = 'arm_select_alias'; Code = 'x2_v1 = wrap_add_i64\(arg_x0, 1\)'; Inputs = $selectInputs;
           Returns = @('-54043195528446330', '0', '-9218868437227405185', '549755813759', '9218868437227405183') }
        @{ Name = 'arm_select_word'; Code = 'x3_v1 = \(-1\) & 4294967295'; Inputs = $selectInputs;
           Returns = @('5', '0', '4294967295', '4294967295', '4294967295') }
    )
    foreach ($predicate in $verifiedPredicates) {
        $name = $predicate.Name
        $candidate = Join-Path $Work "$name.tg"
        $report = @(& $Cli decompile-native $apk $member $name $candidate)
        if ($LASTEXITCODE -ne 0 -or -not ($report -cmatch '^exported=.* complete=True warnings=0$') -or
                -not (Select-String -Quiet -LiteralPath $candidate -Pattern $predicate.Code)) {
            throw "ARM64 comparison reconstruction did not preserve the predicate in $name"
        }
    }
    $clobbered = Join-Path $Work 'arm_cmp_clobbered.tg'
    $report = @(& $Cli decompile-native $apk $member arm_cmp_clobbered $clobbered)
    if ($LASTEXITCODE -ne 0 -or -not ($report -ccontains 'warning=unstructured control flow remains an evidence comment')) {
        throw 'ARM64 resolved a comparison after its flags had been clobbered'
    }
    $clobberedSelect = Join-Path $Work 'arm_select_clobbered.tg'
    $report = @(& $Cli decompile-native $apk $member arm_select_clobbered $clobberedSelect)
    if ($LASTEXITCODE -ne 0 -or
            -not ($report -ccontains 'warning=condition evaluation is partial; unsupported flags require target runtime adapter')) {
        throw 'ARM64 resolved a conditional select after its flags had been clobbered'
    }

    & daomai build --strict --release cli/main.tg --path . -o out/tigrrev.exe
    if ($LASTEXITCODE -ne 0) { throw 'could not build the native packaging CLI' }
    $defaultInputs = @('6,3', '-9223372036854775808,-1', '4294967296,3', '0,4294967296')
    foreach ($caller in ($verifiedCallers + $verifiedPredicates)) {
        $name = $caller.Name
        $inputs = if ($caller.Inputs) { $caller.Inputs } else { $defaultInputs }
        & .\tools\package-tigr-candidate.ps1 -CandidatePath "$Work/$name.tg" `
            -FunctionName $name -Arity 2 -ProjectDir "$WorkRelative/$name-project" -OutputPath "$WorkRelative/$name.so"
        if ($LASTEXITCODE -ne 0) { throw "could not package the ARM64 fixture $name" }
        for ($i = 0; $i -lt $inputs.Count; $i++) {
            $harness = Resolve-TgOracle $WslRepo 'tools/candidate_abi_harness.tg' 'tigrrev-candidate-abi-harness'
            & wsl.exe -- $harness "$WslWork/$name.so" `
                $name $caller.Returns[$i] "tigrrev-i64/1:${name}:2" 2 $inputs[$i]
            if ($LASTEXITCODE -ne 0) { throw "ARM64 fixture $name did not match for $($inputs[$i])" }
        }
    }
    Write-Host 'ARM64 APK reconstruction: ok (78 scalar cases, direct calls and conditional operations)'
}

Push-Location $repoRoot
try {
    $modulePaths = @("--path", $repoRoot)
    foreach ($module in @("tigr_zip", "tigr_deflate", "tigr_checksums", "tigr_bytesutil", "tigr_sha256")) {
        $modulePath = Join-Path $ModuleRoot $module
        if (-not (Test-Path -LiteralPath $modulePath -PathType Container)) {
            throw "missing dependency checkout: $modulePath"
        }
        $modulePaths += @("--path", $modulePath)
    }
    $workRelative = "work/apk-inventory/" + [guid]::NewGuid().ToString("N")
    $work = Join-Path $repoRoot $workRelative
    New-Item -ItemType Directory -Force -Path $work, "out" | Out-Null
    $cli = Join-Path $repoRoot "out/tigrrev-apk.exe"
    & daomai build --release cli/apk_inspect.tg @modulePaths -o $cli
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    $dexWriter = Join-Path $work "write-fixture.exe"
    $dexPath = Join-Path $work "native-fixture.dex"
    & daomai build --strict --path . tests/fixtures/write_dex_native_fixture.tg -o $dexWriter
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    & $dexWriter $dexPath
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    $manifestWriter = Join-Path $work "write-manifest.exe"
    $manifestPath = Join-Path $work "fixture-manifest.xml"
    & daomai build --strict --path . tests/fixtures/write_android_manifest_fixture.tg -o $manifestWriter
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    & $manifestWriter $manifestPath
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

    if ($D8Jar) {
        Test-DexSplitBundle $cli $work $manifestWriter $manifestPath
    }

    $apk = Join-Path $work "inventory.apk"
    Write-ApkEntries $apk @(
        "AndroidManifest.xml", "classes.dex", "classes2.dex", "classes10.dex",
        "classes1.dex", "classes02.dex", "other/classes.dex",
        "lib/arm64-v8a/libmain.so", "lib/arm64-v8a/libsupport.so",
        "lib/armeabi-v7a/libmain.so", "lib/../libbad.so",
        "lib/arm64-v8a/nested/libbad.so", "assets/table.bin",
        "res/raw/data.bin", "resources.arsc"
    ) $dexPath $manifestPath
    $before = (Get-FileHash -LiteralPath $apk).Hash
    $output = @(& $cli inspect $apk)
    if ($LASTEXITCODE -ne 0) { throw "APK inventory failed" }
    foreach ($expected in @(
            "TIGRSTUDIO_APK_INVENTORY/1",
            "members=15 manifest_members=1",
            "member=dex path=classes10.dex size=0",
            "member=native declared_abi=arm64-v8a path=lib/arm64-v8a/libsupport.so size=0",
            "member=native declared_abi=armeabi-v7a path=lib/armeabi-v7a/libmain.so size=0",
            "dex_members=3 native_members=3 asset_members=1 resource_members=2")) {
        if ($output -cnotcontains $expected) { throw "missing inventory line: $expected" }
    }
    if ($output -match "libbad\.so|classes1\.dex|classes02\.dex" -or
            (Get-FileHash -LiteralPath $apk).Hash -ne $before) {
        throw "invalid member was listed or the APK was modified"
    }
    $ambiguous = Join-Path $work "ambiguous.apk"
    Write-ApkEntries $ambiguous @("AndroidManifest.xml", "AndroidManifest.xml")
    $rejected = & $cli inspect $ambiguous
    if ($LASTEXITCODE -ne 1 -or $rejected -notmatch "expected one AndroidManifest") {
        throw "ambiguous manifest was not rejected"
    }
    $rejected = & $cli inspect README.md
    if ($LASTEXITCODE -ne 1 -or $rejected -notmatch "malformed or unreadable") {
        throw "non-archive input was not rejected"
    }
    $graph = @(& $cli analyze $apk)
    if ($LASTEXITCODE -ne 0 -or $graph -cnotcontains "TIGRSTUDIO_APK_GRAPH/1" -or
            $graph -cnotcontains "content=dex path=classes2.dex status=invalid_dex" -or
            $graph -cnotcontains "dex_native path=classes.dex status=ok declarations=2" -or
            $graph -cnotcontains "content=manifest path=AndroidManifest.xml status=ok" -or
            $graph -cnotcontains 'manifest package=org.example.fixture version_name="1.2 qa" version_code=42 version_code_major=1 compile_sdk=absent min_sdk=23 target_sdk=35 max_sdk=absent' -or
            $graph -cnotcontains "declaration=native path=classes.dex owner=LExample; name=call signature=(I)I dispatch=static" -or
            $graph -cnotcontains "declaration=native path=classes.dex owner=LExample; name=call signature=(J)I dispatch=instance" -or
            $graph -cnotcontains "content_attempts=7 content_skipped=0") {
        throw "APK analysis failed to classify headers and native declarations"
    }
    $largeApk = Join-Path $work "large-member.apk"
    $largeZip = [System.IO.Compression.ZipFile]::Open(
        $largeApk, [System.IO.Compression.ZipArchiveMode]::Create)
    try {
        $null = $largeZip.CreateEntry("AndroidManifest.xml")
        $large = $largeZip.CreateEntry("classes.dex").Open()
        try {
            [byte[]]$page = New-Object byte[] 65536
            for ($pageIndex = 0; $pageIndex -lt 128; $pageIndex++) {
                $large.Write($page, 0, $page.Length)
            }
            $large.WriteByte(0)
        } finally {
            $large.Dispose()
        }
    } finally {
        $largeZip.Dispose()
    }
    $largeGraph = @(& $cli analyze $largeApk)
    if ($LASTEXITCODE -ne 0 -or
            $largeGraph -cnotcontains "member=classes.dex status=budget_skipped" -or
            $largeGraph -cnotcontains "content_attempts=1 content_skipped=1") {
        throw "oversized member was not skipped before body analysis"
    }

    $dexApk = Join-Path $work "dex-analysis.apk"
    Write-ApkEntries $dexApk @("AndroidManifest.xml", "classes.dex") '' $manifestPath
    $zip = [IO.Compression.ZipFile]::Open($dexApk, 'Update')
    try {
        $null = [IO.Compression.ZipFileExtensions]::CreateEntryFromFile(
            $zip, $dexPath, 'classes2.dex')
    } finally {
        $zip.Dispose()
    }
    $apkHash = (Get-FileHash -LiteralPath $dexApk).Hash
    $dexHash = (Get-FileHash -LiteralPath $dexPath).Hash.ToLowerInvariant()
    $symbols = @(& $cli dex-symbols $dexApk classes2.dex)
    $provenance = "apk_member=classes2.dex member_sha256=$dexHash"
    if ($LASTEXITCODE -ne 0 -or $symbols -cnotcontains $provenance -or
            $symbols -cnotcontains 'symbol=LExample;->work code_off=400 size=34' -or
            $symbols -cnotcontains 'symbols=1') {
        throw 'APK DEX symbols did not identify the requested secondary member'
    }
    $cfg = @(& $cli dex-cfg $dexApk classes2.dex 400)
    if ($LASTEXITCODE -ne 0 -or $cfg -cnotcontains $provenance -or
            $cfg -cnotcontains 'edge=416 -> 424 kind=branch status=resolved' -or
            $cfg -cnotcontains 'edge=416 -> 420 kind=fallthrough status=resolved') {
        throw 'APK DEX CFG did not preserve the branch and fallthrough'
    }
    $calls = @(& $cli dex-calls $dexApk classes2.dex 400)
    if ($LASTEXITCODE -ne 0 -or $calls -cnotcontains $provenance -or $calls -cnotcontains
            'call_site=424 method_index=0 opcode=invoke-static reference=LExample;->call(I)I status=native_declaration declared_native=True') {
        throw 'APK DEX call report did not identify the native overload'
    }
    $code = @(& $cli decompile-dex $dexApk classes2.dex 400)
    if ($LASTEXITCODE -ne 0 -or $code -cnotcontains $provenance -or
            $code -cnotcontains '    if (v1 == 0) goto dex_424;' -or
            (Get-FileHash -LiteralPath $dexApk).Hash -ne $apkHash) {
        throw 'APK DEX pseudocode or archive integrity check failed'
    }
    $rejected = @(& $cli dex-cfg $dexApk classes2.dex 416)
    if ($LASTEXITCODE -ne 1 -or $rejected -cnotcontains 'function not found at DEX code_off=416') {
        throw 'raw instruction offsets must not select an APK DEX method'
    }
    $rejected = @(& $cli dex-symbols $dexApk other/classes2.dex)
    if ($LASTEXITCODE -ne 2 -or $rejected -notmatch 'expected a canonical root DEX member') {
        throw 'noncanonical APK DEX member was accepted'
    }
    $rejected = @(& $cli dex-symbols $dexApk classes3.dex)
    if ($LASTEXITCODE -ne 1 -or $rejected -cnotcontains 'APK DEX analysis requires one manifest and one regular member=classes3.dex') {
        throw 'missing APK DEX member was accepted'
    }
    $rejected = @(& $cli dex-symbols $dexApk classes.dex)
    if ($LASTEXITCODE -ne 1 -or $rejected -cnotcontains 'expected a readable DEX member=classes.dex') {
        throw 'invalid primary DEX was accepted'
    }
    $rejected = @(& $cli dex-symbols $largeApk classes.dex)
    if ($LASTEXITCODE -ne 1 -or $rejected -cnotcontains 'APK member exceeds DEX analysis budget bytes=8388608') {
        throw 'oversized APK DEX member was accepted'
    }
    $duplicateDex = Join-Path $work 'duplicate-dex.apk'
    Write-ApkEntries $duplicateDex @('AndroidManifest.xml', 'classes.dex', 'classes.dex') $dexPath $manifestPath
    $rejected = @(& $cli dex-symbols $duplicateDex classes.dex)
    if ($LASTEXITCODE -ne 1 -or $rejected -cnotcontains 'APK DEX analysis requires one manifest and one regular member=classes.dex') {
        throw 'duplicate APK DEX member was accepted'
    }
    Write-Host 'APK DEX analysis: ok (secondary-member symbols, CFG, pseudocode and rejection checks)'

    $crossCaller = Join-Path $work 'cross-caller.dex'
    $crossTarget = Join-Path $work 'cross-target.dex'
    & $dexWriter --cross-caller $crossCaller
    if ($LASTEXITCODE -ne 0) { throw 'could not write caller DEX fixture' }
    & $dexWriter --cross-target $crossTarget
    if ($LASTEXITCODE -ne 0) { throw 'could not write target DEX fixture' }
    $crossApk = Join-Path $work 'cross-member.apk'
    Write-ApkEntries $crossApk @('AndroidManifest.xml', 'classes.dex') $crossCaller $manifestPath
    $zip = [IO.Compression.ZipFile]::Open($crossApk, 'Update')
    try {
        $null = [IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, $crossTarget, 'classes2.dex')
    } finally {
        $zip.Dispose()
    }
    $targetHash = (Get-FileHash -LiteralPath $crossTarget).Hash.ToLowerInvariant()
    $ir = @(& $cli dex-ir $crossApk classes2.dex 400)
    if ($LASTEXITCODE -ne 0 -or $ir -cnotcontains "apk_member=classes2.dex member_sha256=$targetHash" -or
            $ir -cnotcontains 'ir=416 size=2 reg.move reads=[] writes=[v0] immediate=1 effects=[width=32]' -or
            $ir -cnotcontains 'ssa=418 control.return reads=[v0#1] writes=[]') {
        throw "APK DEX IR did not preserve the selected member's value flow: $ir"
    }
    $scalarTigr = Join-Path $work 'dex-scalar.tg'
    $export = @(& $cli export-dex-tigr $crossApk classes2.dex 400 $scalarTigr)
    if ($LASTEXITCODE -ne 0 -or $export -cnotcontains "apk_member=classes2.dex member_sha256=$targetHash" -or
            $export -cnotcontains "exported=$scalarTigr complete=True warnings=0") {
        throw "APK DEX Tigr export failed: $export"
    }
    Add-Content -LiteralPath $scalarTigr -Value 'assert LTarget___call_400(-2147483648) == 1'
    $scalarExe = Join-Path $work 'dex-scalar.exe'
    & daomai build --strict $scalarTigr --path . -o $scalarExe
    if ($LASTEXITCODE -ne 0) { throw 'APK DEX scalar Tigr candidate did not compile' }
    & $scalarExe
    if ($LASTEXITCODE -ne 0) { throw 'APK DEX scalar Tigr candidate returned the wrong value' }
    $bundleDex = Join-Path $work 'local-calls.dex'
    & $dexWriter --local-calls $bundleDex
    if ($LASTEXITCODE -ne 0) { throw 'could not write the local-call DEX fixture' }
    $bundleApk = Join-Path $work 'local-calls.apk'
    Write-ApkEntries $bundleApk @('AndroidManifest.xml', 'classes.dex') $bundleDex $manifestPath
    $bundleTigr = Join-Path $work 'local-calls.tg'
    $export = @(& $cli export-dex-tigr $bundleApk classes.dex 436 $bundleTigr)
    if ($LASTEXITCODE -ne 0 -or $export -cnotcontains "exported=$bundleTigr complete=True warnings=0") {
        throw "APK local-call export did not bundle its helper: $export"
    }
    Add-Content -LiteralPath $bundleTigr -Value 'assert LExample___work_436(37) == 7'
    $bundleExe = Join-Path $work 'local-calls.exe'
    & daomai build --strict $bundleTigr --path . -o $bundleExe
    if ($LASTEXITCODE -ne 0) { throw 'APK local-call Tigr bundle did not compile' }
    & $bundleExe
    if ($LASTEXITCODE -ne 0) { throw 'APK local-call Tigr bundle returned the wrong result' }
    $calls = @(& $cli dex-calls $crossApk classes.dex 400)
    $prefix = 'call_site=424 method_index=0 opcode=invoke-static reference=LTarget;->call(I)I status='
    if ($LASTEXITCODE -ne 0 -or $calls -cnotcontains
            "${prefix}apk_static_candidate target_member=classes2.dex target_member_sha256=$targetHash target_code_off=400") {
        throw "cross-member call did not select the matching overload: $calls"
    }
    $callDot = @(& $cli dex-call-dot $crossApk classes.dex 400)
    if ($LASTEXITCODE -ne 0 -or $callDot[0] -cne 'digraph apk {' -or $callDot[-1] -cne '}' -or
            !($callDot -cmatch 'DEX method\\nLExample;->work\(I\)I\\nclasses.dex code_off 400') -or
            !($callDot -cmatch 'DEX method\\nLTarget;->call\(I\)I\\nclasses2.dex code_off 400') -or
            !($callDot -cmatch "classes2.dex\\nSHA-256 $targetHash") -or
            !($callDot -cmatch 'invoke-static\\nDEX byte 424\\napk_static_candidate')) {
        throw "cross-member DOT lost the method identity, member, or call site: $callDot"
    }
    foreach ($variant in @('duplicate', 'unreadable')) {
        $variantPath = Join-Path $work "cross-$variant.apk"
        [IO.File]::Copy($crossApk, $variantPath)
        $zip = [IO.Compression.ZipFile]::Open($variantPath, 'Update')
        try {
            if ($variant -eq 'duplicate') {
                $null = [IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, $crossTarget, 'classes3.dex')
            } else {
                $null = $zip.CreateEntry('classes3.dex')
            }
        } finally {
            $zip.Dispose()
        }
        $status = if ($variant -eq 'duplicate') { 'ambiguous_apk_definition' } else { 'apk_dex_index_incomplete' }
        $calls = @(& $cli dex-calls $variantPath classes.dex 400)
        if ($LASTEXITCODE -ne 0 -or $calls -cnotcontains "$prefix$status" -or $calls -match 'target_member=') {
            throw "cross-member call claimed a unique target for $variant DEX evidence: $calls"
        }
    }
    Write-Host 'APK cross-DEX calls: ok (exact overload, duplicate owner and incomplete index)'

    $dexBase = Join-Path $work 'dex-set-base.apk'
    $dexTarget = Join-Path $work 'dex-set-target.apk'
    $dexCaller = Join-Path $work 'dex-set-caller.apk'
    $dexDuplicate = Join-Path $work 'dex-set-duplicate.apk'
    $dexUnreadable = Join-Path $work 'dex-set-unreadable.apk'
    $targetManifest = Join-Path $work 'dex-target-manifest.xml'
    $extraManifest = Join-Path $work 'dex-extra-manifest.xml'
    & $manifestWriter --split dex_target 42 $targetManifest
    if ($LASTEXITCODE -ne 0) { throw 'could not write target split manifest' }
    & $manifestWriter --split dex_extra 42 $extraManifest
    if ($LASTEXITCODE -ne 0) { throw 'could not write extra split manifest' }
    Write-ApkEntries $dexBase @('AndroidManifest.xml', 'classes.dex') $crossCaller $manifestPath
    Write-ApkEntries $dexTarget @('AndroidManifest.xml', 'classes.dex') $crossTarget $targetManifest
    Write-ApkEntries $dexCaller @('AndroidManifest.xml', 'classes.dex') $crossCaller $extraManifest
    Write-ApkEntries $dexDuplicate @('AndroidManifest.xml', 'classes.dex') $crossTarget $extraManifest
    Write-ApkEntries $dexUnreadable @('AndroidManifest.xml', 'classes.dex') $manifestPath $extraManifest
    $setCalls = @(& $cli dex-set-calls 0 classes.dex 400 $dexBase $dexTarget)
    if ($LASTEXITCODE -ne 0 -or $setCalls -cnotcontains
            "${prefix}apk_static_candidate target_member=classes.dex target_member_sha256=$targetHash target_apk=1 target_code_off=400") {
        throw "DEX split call did not preserve its APK and exact method: $setCalls"
    }
    $setDot = @(& $cli dex-set-call-dot 0 classes.dex 400 $dexBase $dexTarget)
    if ($LASTEXITCODE -ne 0 -or $setDot[0] -cne 'digraph apk {' -or
        !($setDot -cmatch 'APK 0 / classes.dex code_off 400') -or !($setDot -cmatch 'APK 1 / classes.dex code_off 400')) {
        throw 'DEX split graph did not distinguish the two classes.dex members'
    }
    $reverseBase = Join-Path $work 'dex-set-reverse-base.apk'
    Write-ApkEntries $reverseBase @('AndroidManifest.xml', 'classes.dex') $crossTarget $manifestPath
    $reverse = @(& $cli dex-set-calls 1 classes.dex 400 $reverseBase $dexCaller)
    if ($LASTEXITCODE -ne 0 -or $reverse -cnotcontains
            "${prefix}apk_static_candidate target_member=classes.dex target_member_sha256=$targetHash target_apk=0 target_code_off=400") {
        throw "DEX split-to-base call did not resolve to the base APK: $reverse"
    }
    foreach ($case in @(
        @{ Apk=$dexDuplicate; Status='ambiguous_apk_definition' },
        @{ Apk=$dexUnreadable; Status='apk_dex_index_incomplete' }
    )) {
        $setCalls = @(& $cli dex-set-calls 0 classes.dex 400 $dexBase $dexTarget $case.Apk)
        if ($LASTEXITCODE -ne 0 -or $setCalls -cnotcontains "$prefix$($case.Status)" -or $setCalls -match 'target_apk=') {
            throw "DEX split lookup accepted unsafe evidence: $setCalls"
        }
    }
    $mismatch = @(& $cli dex-set-calls 0 classes.dex 400 $dexBase $dexTarget $dexTarget)
    if ($LASTEXITCODE -eq 0 -or $mismatch -match '^call_site=') { throw 'duplicate split produced call evidence' }
    Write-Host 'APK split DEX calls: ok (bidirectional origin, DOT, overload and unresolved states)'

    if ($IncludeElfFixture -or $RunArm64DirectCalls -or $RunNativeRanges -or $RunNativeSet -or
        $WslAapt -or $WslFramework -or $WslRv64Clang) {
        $wslWork = (& wsl.exe -- wslpath -a $work.Replace("\", "/")).Trim()
        $wslRepo = (& wsl.exe -- wslpath -a $repoRoot.Replace("\", "/")).Trim()
        if ($LASTEXITCODE -ne 0 -or -not $wslWork -or -not $wslRepo) {
            throw "could not map the test paths to WSL"
        }
    }
    if ($IncludeElfFixture -or $RunNativeRanges) {
        Test-NativeRanges $cli $work $workRelative $wslWork $wslRepo
    }
    if ($IncludeElfFixture -or $RunNativeSet) {
        Test-NativeSet $cli $work $wslWork $wslRepo $manifestWriter $manifestPath
    }
    if ($WslRv64Clang) {
        $library = Join-Path $work 'libcall-contract.so'
        $member = 'lib/riscv64/libcall-contract.so'
        & wsl.exe -- $WslRv64Clang --target=riscv64-linux-gnu -march=rv64gc -O2 -ffreestanding `
            -nostdlib -shared -fPIC -fuse-ld=lld '-Wl,-Bsymbolic-functions' -DTEST_RV64_CALL_EVIDENCE `
            "$wslRepo/tests/fixtures/acceptance-compiler.c" -o "$wslWork/libcall-contract.so"
        if ($LASTEXITCODE -ne 0) { throw 'could not build the RV64 APK member' }
        $symbols = @(& wsl.exe -- readelf -Ws "$wslWork/libcall-contract.so")
        if ($LASTEXITCODE -ne 0) { throw 'could not read RV64 reference symbols' }
        $targets = @($symbols | ForEach-Object {
            if ($_ -cmatch '^\s*\d+:\s+([0-9a-f]+)\s+\d+\s+FUNC\s+.*\s+mix$') {
                [Convert]::ToInt64($Matches[1], 16)
            }
        } | Sort-Object -Unique)
        if ($targets.Count -ne 1) { throw 'expected one defined mix address' }
        $target = $targets[0]
        $apk = Join-Path $work 'rv64-call.apk'
        $zip = [IO.Compression.ZipFile]::Open($apk, 'Create')
        try {
            $null = [IO.Compression.ZipFileExtensions]::CreateEntryFromFile(
                $zip, (Join-Path $repoRoot 'tests/fixtures/AndroidManifest.xml'), 'AndroidManifest.xml')
            $null = [IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip, $library, $member)
        } finally {
            $zip.Dispose()
        }
        $digest = (Get-FileHash -LiteralPath $library -Algorithm SHA256).Hash.ToLowerInvariant()
        $contractPath = Join-Path $work 'rv64-call.abi'
        $candidate = Join-Path $work 'rv64-bound.tg'
        $unbound = Join-Path $work 'rv64-unbound.tg'
        & $cli decompile-native $apk $member sum_calls $unbound | Out-Null
        if ($LASTEXITCODE -ne 0 -or -not (Select-String -Quiet -LiteralPath $unbound -Pattern '= mix\(\)$')) {
            throw 'uncontracted RV64 call lost its unresolved argument status'
        }
        $header = 'TIGRSTUDIO_ELF_DIRECT_CALL_ABI/1'
        [IO.File]::WriteAllLines($contractPath, [string[]]@($header, $digest, "$target|mix|i64|i64"))
        $report = @(& $cli decompile-native $apk $member sum_calls $candidate --call-abi $contractPath)
        if ($LASTEXITCODE -ne 0 -or -not ($report -cmatch '^exported=.* complete=False warnings=')) {
            throw 'RV64 direct call contract did not produce an evidence-scoped candidate'
        }
        $source = Get-Content -Raw -LiteralPath $candidate
        if ($source -cnotmatch "= tigr_local_${target}\(x10_v[0-9]+\) # ELF direct call ABI contract: i64 mix\(i64\)") {
            throw 'RV64 direct call did not retain the a0 value or declaration'
        }
        if ($source -cnotmatch "(?m)^def tigr_local_${target}\(arg_x10: int\) -> int:\r?$" -or
                $source -cnotmatch '(?m)^    x10_v2 = wrap_add_i64\(x10_v1, 1\)\r?$') {
            throw 'RV64 direct call did not link the arithmetic mix body'
        }
        if ($source -cmatch '(?m)^# - external call stub requires a target runtime adapter[ \t]*\r?$') {
            throw 'RV64 bound sum retained the external call stub warning'
        }
        & daomai build --strict --release $candidate -o (Join-Path $work 'rv64-bound.exe')
        if ($LASTEXITCODE -ne 0) { throw 'RV64 call candidate failed native build' }

        $fallback = Join-Path $work 'rv64-arity-fallback.tg'
        [IO.File]::WriteAllLines($contractPath, [string[]]@($header, $digest, "$target|mix|i64|-"))
        $report = @(& $cli decompile-native $apk $member sum_calls $fallback --call-abi $contractPath)
        if ($LASTEXITCODE -ne 0 -or -not ($report -cmatch '^exported=.* complete=False warnings=')) {
            throw 'RV64 body outside the declared ABI did not produce an incomplete candidate'
        }
        $fallbackSource = Get-Content -Raw -LiteralPath $fallback
        if ($fallbackSource -cnotmatch "(?m)^def tigr_local_${target}\(\) -> int:\r?\n    return 0\r?$" -or
                $fallbackSource -cnotmatch '(?m)^# - external call stub requires a target runtime adapter\r?$') {
            throw 'RV64 body using an undeclared register was linked instead of retaining its stub'
        }

        $refused = Join-Path $work 'rv64-refused.tg'
        foreach ($invalid in @(
                @{ Digest = ('0' * 64); Row = "$target|mix|i64|i64"; Error = 'does not match the member SHA-256' },
                @{ Digest = $digest; Row = "$($target + 2)|mix|i64|i64"; Error = 'no direct call matches target' },
                @{ Digest = $digest; Row = "$target|sum_calls|i64|i64"; Error = 'no direct call matches target' },
                @{ Digest = $digest; Row = "$target|mix|i64|i64,i64"; Error = 'unresolved call register 1' })) {
            [IO.File]::WriteAllLines($contractPath, [string[]]@($header, $invalid.Digest, $invalid.Row))
            $report = @(& $cli decompile-native $apk $member sum_calls $refused --call-abi $contractPath)
            if ($LASTEXITCODE -ne 1 -or -not ($report -cmatch $invalid.Error) -or
                    (Test-Path -LiteralPath $refused)) {
                throw "RV64 contract accepted invalid evidence: $($invalid.Row)"
            }
        }
        [IO.File]::WriteAllLines($contractPath, [string[]]@($header, $digest, "$target|mix|i64|i64"))
        $report = @(& $cli decompile-native $apk $member call_stale_register $refused --call-abi $contractPath)
        if ($LASTEXITCODE -ne 1 -or -not ($report -cmatch 'unresolved call register 0') -or
                (Test-Path -LiteralPath $refused)) {
            throw 'RV64 contract treated arithmetic on a clobbered register as a defined value'
        }
        Write-Host 'RV64 APK direct call ABI: ok (SHA-256, exact target, a0, native build and rejected clobbers)'
        if ($WslRv64Objdump) {
            & wsl.exe -- $WslRv64Clang --target=riscv64-linux-gnu -march=rv64gc -O2 -ffreestanding `
                -fPIC -nostdlib -static -fuse-ld=lld -DTEST_SUM_CALLS -DTEST_RV64_CALL_EVIDENCE `
                "$wslRepo/tests/fixtures/acceptance-compiler.c" `
                "$wslRepo/tests/fixtures/acceptance-compiler-runner.c" -o "$wslWork/rv64-sum-original"
            if ($LASTEXITCODE -ne 0) { throw 'could not build the native RV64 sum reference' }
            foreach ($function in @(@('sum_calls', 25), @('mix', 4))) {
                $memberCode = @(Get-Rv64FixtureInstructions $function[0] "$wslWork/libcall-contract.so")
                $referenceCode = @(Get-Rv64FixtureInstructions $function[0] "$wslWork/rv64-sum-original")
                if ($memberCode.Count -ne $function[1] -or
                        ($memberCode -join ' ') -cne ($referenceCode -join ' ')) {
                    throw "RV64 reference instructions differ for $($function[0])"
                }
                if ($function[0] -ceq 'sum_calls' -and (
                        ($memberCode[0..4] -join ' ') -cne '1101 ec06 e822 e426 e04a' -or
                        ($memberCode[19..24] -join ' ') -cne '60e2 6442 64a2 6902 6105 8082' -or
                        @($memberCode -ceq 'jal mix').Count -ne 1)) {
                    throw 'RV64 fixture no longer has the verified private frame and direct call'
                }
            }
            # Capture qemu-riscv64 stdout to the results file via shell redirection
            # (no Python; bash preserves the raw bytes a PowerShell pipe would mangle).
            & wsl.exe -- bash -lc "qemu-riscv64 '$wslWork/rv64-sum-original' > '$wslWork/sum-results.bin'"
            if ($LASTEXITCODE -ne 0) { throw 'native RV64 sum reference failed under QEMU' }
            # `bind` ported to pure Tigr: a self-contained Python-subset parser
            # + line-surgery in verify-rv64-memory.tg reproduces the ast rewrite
            # byte-for-byte (validated vs the old .py on both --function modes and
            # every reject branch). Built native because the file's verify path
            # declares @extern (interpreter refuses those); Resolve-TgOracle caches.
            $rv64Verify = Resolve-TgOracle $wslRepo 'tests/fixtures/verify-rv64-memory.tg' 'tigrrev-verify-rv64-memory'
            & wsl.exe -- $rv64Verify bind "$wslWork/rv64-bound.tg" `
                "$wslWork/sum-runtime.tg" --function sum_calls
            if ($LASTEXITCODE -ne 0) { throw 'sum runtime adapter rejected the candidate' }
            $altered = $source.Replace('memory[x2, 24]', 'memory[x2, 20]')
            [IO.File]::WriteAllText((Join-Path $work 'bad-frame.tg'), $altered)
            # Expect reject: run bind on the altered frame, require exit 1 + the
            # specific stderr message and no output file (no Python; bash captures
            # stderr to a temp file, PowerShell checks it).
            $frameReject = & wsl.exe -- bash -lc "$rv64Verify bind '$wslWork/bad-frame.tg' '$wslWork/bad-runtime.tg' --function sum_calls 1>/dev/null 2>/tmp/fr_err; echo rc=`$?; cat /tmp/fr_err"
            $frameRejectText = ($frameReject -join "`n")
            if ($frameRejectText -notmatch 'rc=1' -or
                    $frameRejectText -notmatch 'sum_calls no longer has the verified private frame' -or
                    (Test-Path -LiteralPath (Join-Path $work 'bad-runtime.tg'))) {
                throw 'sum runtime adapter did not report the expected frame rejection'
            }
            & daomai build --strict --release cli/main.tg --path . -o out/tigrrev.exe
            if ($LASTEXITCODE -ne 0) { throw 'could not build the native packaging CLI' }
            & .\tools\package-tigr-candidate.ps1 -CandidatePath "$work/sum-runtime.tg" `
                -FunctionName sum_calls -Arity 2 -ProjectDir "$workRelative/sum-project" -OutputPath "$workRelative/sum-runtime.so"
            if ($LASTEXITCODE -ne 0) { throw 'could not package the bound sum fixture' }
            $rv64Verify = Resolve-TgOracle $wslRepo 'tests/fixtures/verify-rv64-memory.tg' 'tigrrev-verify-rv64-memory'
            & wsl.exe -- $rv64Verify verify "$wslWork/sum-results.bin" "$wslWork/sum-runtime.so" --function sum_calls
            if ($LASTEXITCODE -ne 0) { throw 'RV64 sum behavioral comparison failed' }
        }
    }
    if ($WslAapt -or $WslFramework) {
        if (-not $WslAapt -or -not $WslFramework) {
            throw "pass both -WslAapt and -WslFramework for the aapt fixture"
        }
        $apkFile = "$wslWork/aapt-manifest.apk"
        & wsl.exe -- $WslAapt package -M "$wslRepo/tests/fixtures/AndroidManifest.xml" `
            -I $WslFramework -F $apkFile
        if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
        $reference = & wsl.exe -- $WslAapt dump xmltree $apkFile AndroidManifest.xml
        if ($LASTEXITCODE -ne 0 -or -not ($reference -match 'versionCodeMajor.*0x1$') -or
                -not ($reference -match 'package="org\.example\.fixture"') -or
                -not ($reference -match 'versionName.*="1\.2 qa"') -or
                -not ($reference -match 'versionCode\(.*0x2a$') -or
                -not ($reference -match 'minSdkVersion.*0x17$') -or
                -not ($reference -match 'targetSdkVersion.*0x23$')) {
            throw "aapt reference metadata did not match the manifest fixture"
        }
        $compileSdk = "absent"
        foreach ($line in $reference) {
            if ($line -match 'android:compileSdkVersion\([^)]*\)=\(type 0x10\)0x([0-9a-f]+)$') {
                $compileSdk = [Convert]::ToInt64($Matches[1], 16)
            }
        }
        $aaptGraph = @(& $cli analyze (Join-Path $work "aapt-manifest.apk"))
        $expected = 'manifest package=org.example.fixture version_name="1.2 qa" ' +
            "version_code=42 version_code_major=1 compile_sdk=$compileSdk min_sdk=23 target_sdk=35 max_sdk=absent"
        if ($LASTEXITCODE -ne 0 -or $aaptGraph -cnotcontains $expected) {
            throw "aapt-generated APK metadata did not match: $expected"
        }
        Write-Host "APK binary manifest: ok (independently packaged with aapt)"
    }
    if ($RunArm64DirectCalls) {
        Test-Arm64DirectCalls $cli $work $workRelative $wslWork $wslRepo
    }
    if ($IncludeElfFixture) {
        & daomai build --strict --release cli/main.tg --path . -o out/tigrrev.exe
        if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
        $wideDex = Join-Path $work "wide-calls.dex"
        & $dexWriter --wide-calls $wideDex
        if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
        $wideApk = Join-Path $work "wide-calls.apk"
        Write-ApkEntries $wideApk @('AndroidManifest.xml', 'classes.dex') $wideDex $manifestPath
        $divisionDex = Join-Path $work "division-calls.dex"
        & $dexWriter --division-calls $divisionDex
        if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
        $divisionApk = Join-Path $work "division-calls.apk"
        Write-ApkEntries $divisionApk @('AndroidManifest.xml', 'classes.dex') $divisionDex $manifestPath
        $caughtDivisionDex = Join-Path $work "caught-division.dex"
        & $dexWriter --caught-division $caughtDivisionDex
        if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
        $caughtDivisionApk = Join-Path $work "caught-division.apk"
        Write-ApkEntries $caughtDivisionApk @('AndroidManifest.xml', 'classes.dex') $caughtDivisionDex $manifestPath
        $rethrownDivisionDex = Join-Path $work "rethrown-division.dex"
        & $dexWriter --rethrown-division $rethrownDivisionDex
        if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
        $rethrownDivisionApk = Join-Path $work "rethrown-division.apk"
        Write-ApkEntries $rethrownDivisionApk @('AndroidManifest.xml', 'classes.dex') $rethrownDivisionDex $manifestPath
        $nestedDivisionDex = Join-Path $work "locally-rethrown-division.dex"
        & $dexWriter --locally-rethrown-division $nestedDivisionDex
        if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
        $nestedDivisionApk = Join-Path $work "locally-rethrown-division.apk"
        Write-ApkEntries $nestedDivisionApk @('AndroidManifest.xml', 'classes.dex') $nestedDivisionDex $manifestPath
        $caughtCallDex = Join-Path $work "caught-call.dex"
        & $dexWriter --caught-call $caughtCallDex
        if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
        $caughtCallApk = Join-Path $work "caught-call.apk"
        Write-ApkEntries $caughtCallApk @('AndroidManifest.xml', 'classes.dex') $caughtCallDex $manifestPath
        $libraries = @(
            @{ Name = "dex-package"; Apk = $bundleApk; Dex = $bundleDex; Prototype = "(I)I"
               Rows = @("37,7", "-2147483648,7", "2147483647,7") },
            @{ Name = "dex-wide-package"; Apk = $wideApk; Dex = $wideDex; Prototype = "(J)J"
               Rows = @("4294967296,4294967296", "-9223372036854775808,-9223372036854775808",
                        "9223372036854775807,9223372036854775807") },
            @{ Name = "dex-division-package"; Apk = $divisionApk; Dex = $divisionDex; Prototype = "(J)J"
               Rows = @("7,585", "-7,-585", "0,ArithmeticException", "1,4096") },
            @{ Name = "dex-caught-division-package"; Apk = $caughtDivisionApk; Dex = $caughtDivisionDex; Prototype = "(I)I"
               Rows = @("7,14", "-7,-14", "0,100", "-1,-100") },
            @{ Name = "dex-rethrown-division-package"; Apk = $rethrownDivisionApk; Dex = $rethrownDivisionDex; Prototype = "(I)I"
               Rows = @("7,14", "0,ArithmeticException", "-1,-100") },
            @{ Name = "dex-locally-rethrown-division-package"; Apk = $nestedDivisionApk; Dex = $nestedDivisionDex; Prototype = "(I)I"
               Rows = @("7,14", "0,117", "-1,-100") },
            @{ Name = "dex-caught-call-package"; Apk = $caughtCallApk; Dex = $caughtCallDex; Prototype = "(I)I"
               Rows = @("7,14", "-7,-14", "0,0", "-1,-100") }
        )
        foreach ($library in $libraries) {
            $name = $library.Name
            $libraryOutput = "$workRelative/$name.so"
            $dexPackage = @{
                InputPath = $library.Apk
                DexMember = "classes.dex"
                CodeOffset = 436
                ProjectDir = "$workRelative/$name"
                OutputPath = $libraryOutput
            }
            & .\tools\package-dex-scalar.ps1 @dexPackage
            if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
            $manifest = Get-Content -LiteralPath "$libraryOutput.dex-origin.txt"
            $originDigest = (Get-FileHash -LiteralPath $library.Dex).Hash.ToLowerInvariant()
            if ($manifest -cnotcontains "dex_sha256=$originDigest" -or
                    $manifest -cnotcontains "dex_prototype=$($library.Prototype)" -or
                    $manifest -cnotcontains "contract=tigrrev-i64/1:LExample___work_436:1") {
                throw "packaged library lost its DEX member or signature identity"
            }
            $library.Rows | Set-Content -LiteralPath (Join-Path $work "$name.csv") -Encoding ascii
            $harness = Resolve-TgOracle $wslRepo 'tools/candidate_abi_harness.tg' 'tigrrev-candidate-abi-harness'
            $harnessArgs = @("--cases", "$wslWork/$name.so",
                "LExample___work_436", "tigrrev-i64/1:LExample___work_436:1", "1", "$wslWork/$name.csv")
            & wsl.exe -- $harness @harnessArgs
            if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
        }
        Write-Host "APK DEX shared library: ok (origin digest, direct export and checked callback)"
        foreach ($kind in @("main", "support")) {
            & wsl.exe -- aarch64-linux-gnu-as -o "$wslWork/$kind.o" `
                "$wslRepo/tests/fixtures/apk-native-$kind.s"
            if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
        }
        foreach ($library in @("libsupport.so", "liboutside.so")) {
            & wsl.exe -- aarch64-linux-gnu-ld -shared --hash-style=sysv -soname $library `
                -o "$wslWork/$library" "$wslWork/support.o"
            if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
        }
        & wsl.exe -- aarch64-linux-gnu-ld -shared --hash-style=gnu -soname libdeclared.so -o "$wslWork/libmain.so" `
            "$wslWork/main.o" --no-as-needed "$wslWork/libsupport.so" "$wslWork/liboutside.so"
        if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
        $nativeApk = Join-Path $work "native-deps.apk"
        $zip = [System.IO.Compression.ZipFile]::Open(
            $nativeApk, [System.IO.Compression.ZipArchiveMode]::Create)
        try {
            $null = $zip.CreateEntry("AndroidManifest.xml")
            $null = [System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile(
                $zip, $dexPath, "classes.dex")
            $null = [System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile(
                $zip, (Join-Path $work "libmain.so"), "lib/arm64-v8a/libmain.so")
            $null = [System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile(
                $zip, (Join-Path $work "libsupport.so"), "lib/arm64-v8a/libsupport.so")
            $null = [System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile(
                $zip, (Join-Path $work "libsupport.so"), "lib/x86_64/libsupport.so")
        } finally {
            $zip.Dispose()
        }
        $nativeBefore = (Get-FileHash -LiteralPath $nativeApk).Hash
        $graph = @(& $cli analyze $nativeApk)
        if ($LASTEXITCODE -ne 0) { throw "native APK graph failed" }
        foreach ($expected in @(
                "content=dex path=classes.dex status=header_ok",
                "content=elf path=lib/arm64-v8a/libmain.so bits=64 machine_id=183 abi=match dynamic=ok",
                "content=elf path=lib/x86_64/libsupport.so bits=64 machine_id=183 abi=mismatch dynamic=ok",
                "elf_soname path=lib/arm64-v8a/libmain.so name=libdeclared.so",
                "edge=DT_NEEDED from=lib/arm64-v8a/libmain.so name=libsupport.so status=package_candidate to=lib/arm64-v8a/libsupport.so",
                "edge=DT_NEEDED from=lib/arm64-v8a/libmain.so name=liboutside.so status=not_packaged",
                "export=jni_symbol path=lib/arm64-v8a/libsupport.so name=JNI_OnLoad",
                "edge=JNI_SYMBOL from=classes.dex owner=LExample; name=call signature=(I)I abi=arm64-v8a status=package_candidate symbol=Java_Example_call__I to=lib/arm64-v8a/libmain.so",
                "edge=JNI_SYMBOL from=classes.dex owner=LExample; name=call signature=(J)I abi=arm64-v8a status=package_candidate symbol=Java_Example_call__J to=lib/arm64-v8a/libsupport.so")) {
            if ($graph -cnotcontains $expected) { throw "missing graph line: $expected" }
        }
        if ((Get-FileHash -LiteralPath $nativeApk).Hash -ne $nativeBefore) {
            throw "analysis modified the native APK"
        }
        if ($graph -ccontains "export=jni_symbol path=lib/arm64-v8a/libmain.so name=Java_Example_call__J" -or
                $graph -match '^edge=JNI_SYMBOL .* abi=x86_64') {
            throw "hidden or ABI-mismatched JNI symbol escaped filtering"
        }

        $candidate = Join-Path $work 'apk-candidate.tg'
        $expectedDigest = (Get-FileHash -LiteralPath (Join-Path $work 'libmain.so')).Hash.ToLowerInvariant()
        $export = @(& $cli decompile-native $nativeApk 'lib/arm64-v8a/libmain.so' Java_Example_call__I $candidate)
        if ($LASTEXITCODE -ne 0 -or
                $export -cnotcontains "apk_member=lib/arm64-v8a/libmain.so abi=arm64-v8a member_sha256=$expectedDigest" -or
                $export -cnotcontains "exported=$candidate complete=True warnings=0") {
            throw 'APK member export failed or did not record its input digest'
        }
        Add-Content -LiteralPath $candidate -Value "`nassert Java_Example_call__I() == 1" -Encoding ASCII
        $candidateExe = Join-Path $work 'apk-candidate.exe'
        & daomai build --strict --release $candidate -o $candidateExe
        if ($LASTEXITCODE -ne 0) { throw 'APK candidate failed native build' }
        & $candidateExe
        if ($LASTEXITCODE -ne 0) { throw 'APK candidate returned an unexpected value' }

        $duplicateApk = Join-Path $work 'native-duplicate.apk'
        [IO.File]::Copy($nativeApk, $duplicateApk)
        $zip = [IO.Compression.ZipFile]::Open($duplicateApk, 'Update')
        try {
            $null = [IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip,
                (Join-Path $work 'libmain.so'), 'lib/arm64-v8a/libmain.so')
        } finally {
            $zip.Dispose()
        }
        $refused = Join-Path $work 'refused-candidate.tg'
        $null = & $cli decompile-native $duplicateApk 'lib/arm64-v8a/libmain.so' Java_Example_call__I $refused
        if ($LASTEXITCODE -ne 1 -or (Test-Path -LiteralPath $refused)) {
            throw 'duplicate APK member was accepted for reconstruction'
        }
        $null = & $cli decompile-native $nativeApk 'lib/x86_64/libsupport.so' Java_Example_call__J $refused
        if ($LASTEXITCODE -ne 1 -or (Test-Path -LiteralPath $refused)) {
            throw 'ABI-mismatched APK member was accepted for reconstruction'
        }
        $null = & $cli decompile-native $nativeApk 'lib/arm64-v8a/libmain.so' undefined_function $refused
        if ($LASTEXITCODE -ne 1 -or (Test-Path -LiteralPath $refused)) {
            throw 'missing APK member symbol was accepted for reconstruction'
        }
        Write-Host 'APK native reconstruction: ok (digest, ARM64 export, native build and member validation)'

        $target = & wsl.exe -- aarch64-linux-gnu-nm -D --defined-only "$wslWork/libmain.so" |
            Where-Object { $_ -cmatch '^([0-9a-f]+) T Java_Example_call__I$' }
        if ($LASTEXITCODE -ne 0 -or $target -cnotmatch '^([0-9a-f]+) T Java_Example_call__I$') {
            throw "could not locate the executable RVA for the trace reader test"
        }
        $rva = [Convert]::ToInt64($Matches[1], 16)
        $tracePath = Join-Path $work "native-jni.trace"
        [IO.File]::WriteAllLines($tracePath, [string[]]@(
            'TIGRSTUDIO_APK_JNI_TRACE/1', $nativeBefore.ToLowerInvariant(),
            "LExample;|call|(I)I|lib/arm64-v8a/libmain.so|$rva",
            'LExample;|call|(J)I|lib/arm64-v8a/libsupport.so|999999999999',
            "LExample;|call|()I|lib/arm64-v8a/libmain.so|$rva",
            "LExample;|call|(J)I|lib/arm64-v8a/libmain.so|$($rva + 1)",
            "LExample;|call|(I)I|lib/x86_64/libsupport.so|$rva"
        ))
        $runtimeGraph = @(& $cli analyze-runtime $nativeApk $tracePath)
        if ($LASTEXITCODE -ne 0 -or @($runtimeGraph -cmatch '^edge=JNI_REGISTER .* status=trace_matched ').Count -ne 1) {
            throw "trace join did not identify exactly one matching declaration and executable target"
        }
        foreach ($expected in @(
                "edge=JNI_REGISTER owner=LExample; name=call signature=(I)I to=lib/arm64-v8a/libmain.so rva=$rva status=trace_matched from=classes.dex",
                'edge=JNI_REGISTER owner=LExample; name=call signature=(J)I to=lib/arm64-v8a/libsupport.so rva=999999999999 status=target_unverified',
                "edge=JNI_REGISTER owner=LExample; name=call signature=()I to=lib/arm64-v8a/libmain.so rva=$rva status=declaration_missing",
                "edge=JNI_REGISTER owner=LExample; name=call signature=(J)I to=lib/arm64-v8a/libmain.so rva=$($rva + 1) status=target_unverified",
                "edge=JNI_REGISTER owner=LExample; name=call signature=(I)I to=lib/x86_64/libsupport.so rva=$rva status=target_unverified")) {
            if ($runtimeGraph -cnotcontains $expected) { throw "missing trace graph line: $expected" }
        }
        $wrongApk = @(& $cli analyze-runtime $apk $tracePath)
        if ($LASTEXITCODE -ne 1 -or $wrongApk -cnotcontains 'apk JNI trace error: invalid trace or APK SHA-256 mismatch') {
            throw "a trace from a different APK was accepted"
        }
        Write-Host "APK JNI trace join: ok (digest binding, DEX signatures, executable RVA and ABI)"

        $methodDot = @(& $cli dex-call-dot $nativeApk classes.dex 400 $tracePath)
        if ($LASTEXITCODE -ne 0 -or $methodDot[0] -cne 'digraph apk {' -or $methodDot[-1] -cne '}' -or
                !($methodDot -cmatch 'invoke-static\\nDEX byte 424\\nnative_declaration') -or
                !($methodDot -cmatch 'DEX native\\nowner=LExample;\\ncall \(I\)I\\nclasses.dex') -or
                @($methodDot -cmatch 'label="JNI_REGISTER\\ntrace_matched"').Count -ne 1 -or
                !($methodDot -cmatch "Native callback\\nlib/arm64-v8a/libmain.so\\nRVA $rva") -or
                $methodDot -match 'call \(J\)I|lib/x86_64') {
            throw "method DOT did not preserve the exact call-to-registration path: $methodDot"
        }
        $untrustedDot = @(& $cli dex-call-dot $dexApk classes2.dex 400 $tracePath)
        if ($LASTEXITCODE -ne 1 -or $untrustedDot -cmatch '^digraph ' -or
                $untrustedDot -cnotcontains 'apk JNI trace error: invalid trace or APK SHA-256 mismatch') {
            throw 'method DOT accepted a registration trace from another APK'
        }
        $conflictCallTrace = Join-Path $work 'call-conflict.trace'
        [IO.File]::WriteAllLines($conflictCallTrace, [string[]]@(
            'TIGRSTUDIO_APK_JNI_TRACE/1', $nativeBefore.ToLowerInvariant(),
            "LExample;|call|(I)I|lib/arm64-v8a/libmain.so|$rva",
            "LExample;|call|(I)I|lib/arm64-v8a/libmain.so|$($rva + 4)"
        ))
        $ambiguousCallDot = @(& $cli dex-call-dot $nativeApk classes.dex 400 $conflictCallTrace)
        if ($LASTEXITCODE -ne 0 -or !($ambiguousCallDot -cmatch 'conflicting_registrations') -or
                $ambiguousCallDot -match 'trace_matched') {
            throw 'method DOT selected a callback from conflicting executable registrations'
        }
        Write-Host 'APK method DOT: ok (call-site provenance, exact JNI path and conflict checks)'

        $dot = @(& $cli graph-dot $nativeApk $tracePath)
        if ($LASTEXITCODE -ne 0 -or $dot[0] -cne 'digraph apk {' -or $dot[-1] -cne '}' -or
                $dot -match '^TIGRSTUDIO_APK_GRAPH/1$') {
            throw 'APK DOT output did not produce a standalone graph'
        }
        $nodes = @{}
        $nodeLabels = @{
            dex = 'classes.dex'
            method = 'DEX native\nowner=LExample;\ncall (I)I\nclasses.dex'
            callback = "Native callback\nlib/arm64-v8a/libmain.so\nRVA $rva"
            main = 'lib/arm64-v8a/libmain.so'
            support = 'lib/arm64-v8a/libsupport.so'
        }
        foreach ($node in $nodeLabels.Keys) {
            $label = [Regex]::Escape($nodeLabels[$node])
            $rows = @($dot -cmatch "^  n[0-9]+ \[shape=box, label=""$label""\];$")
            if ($rows.Count -ne 1 -or $rows[0] -cnotmatch '^  (n[0-9]+) ') {
                throw "DOT must contain one node for $node"
            }
            $nodes[$node] = $Matches[1]
        }
        foreach ($edge in @(
                "  $($nodes.dex) -> $($nodes.method) [label=""declares""];",
                "  $($nodes.method) -> $($nodes.callback) [label=""JNI_REGISTER\ntrace_matched""];",
                "  $($nodes.callback) -> $($nodes.main) [label=""in library""];",
                "  $($nodes.main) -> $($nodes.support) [label=""DT_NEEDED\npackage_candidate"", style=dashed];")) {
            if ($dot -cnotcontains $edge) { throw "missing DOT graph edge: $edge" }
        }
        $staticDot = @(& $cli graph-dot $nativeApk)
        if ($LASTEXITCODE -ne 0 -or $staticDot -match 'JNI_REGISTER' -or
                @($staticDot -cmatch 'label="JNI_SYMBOL\\npackage_candidate"').Count -ne 2) {
            throw 'APK DOT static export did not preserve the two JNI name candidates'
        }
        $wrongDot = @(& $cli graph-dot $apk $tracePath)
        if ($LASTEXITCODE -ne 1 -or $wrongDot -cmatch '^digraph ') {
            throw 'APK DOT output accepted a trace from another APK'
        }
        Write-Host 'APK DOT graph: ok (DEX declaration, JNI callback, ELF ownership and dependency)'

        $sectionlessApk = Join-Path $work "native-sectionless.apk"
        $zip = [System.IO.Compression.ZipFile]::Open(
            $sectionlessApk, [System.IO.Compression.ZipArchiveMode]::Create)
        try {
            $null = $zip.CreateEntry("AndroidManifest.xml")
            $null = [System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile(
                $zip, $dexPath, "classes.dex")
            foreach ($library in @("libmain.so", "libsupport.so")) {
                & wsl.exe -- aarch64-linux-gnu-objcopy --strip-section-headers `
                    "$wslWork/$library" "$wslWork/sectionless-$library"
                if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
                $null = [System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile(
                    $zip, (Join-Path $work "sectionless-$library"), "lib/arm64-v8a/$library")
            }
        } finally {
            $zip.Dispose()
        }
        $stripped = @(& $cli analyze $sectionlessApk)
        if ($LASTEXITCODE -ne 0 -or
                $stripped -cnotcontains "jni_exports path=lib/arm64-v8a/libmain.so status=ok source=pt_dynamic_gnu_hash names=1" -or
                $stripped -cnotcontains "jni_exports path=lib/arm64-v8a/libsupport.so status=ok source=pt_dynamic_sysv_hash names=2") {
            throw "sectionless JNI evidence did not use both dynamic hash formats"
        }
        $expectedEdges = @($graph -match '^edge=JNI_SYMBOL ' | Sort-Object)
        $actualEdges = @($stripped -match '^edge=JNI_SYMBOL ' | Sort-Object)
        if (Compare-Object $expectedEdges $actualEdges) {
            throw "stripping section headers changed the JNI candidates"
        }

        $hidden = & wsl.exe -- aarch64-linux-gnu-nm --defined-only "$wslWork/libmain.so" |
            Where-Object { $_ -cmatch '^([0-9a-f]+) t Java_Example_call__J$' }
        if ($LASTEXITCODE -ne 0 -or $hidden -cnotmatch '^([0-9a-f]+) t Java_Example_call__J$') {
            throw 'could not locate the fixture callback before stripping'
        }
        $hiddenRva = [Convert]::ToInt64($Matches[1], 16)
        $local = & wsl.exe -- aarch64-linux-gnu-nm --defined-only "$wslWork/libmain.so" |
            Where-Object { $_ -cmatch '^([0-9a-f]+) t fixture_local_callback$' }
        if ($LASTEXITCODE -ne 0 -or $local -cnotmatch '^([0-9a-f]+) t fixture_local_callback$') {
            throw 'could not locate the first local fixture callback before stripping'
        }
        $localRva = [Convert]::ToInt64($Matches[1], 16)
        $sectionlessHash = (Get-FileHash -LiteralPath $sectionlessApk).Hash.ToLowerInvariant()
        $sectionlessTrace = Join-Path $work 'sectionless-callback.trace'
        $sectionlessRows = @('TIGRSTUDIO_APK_JNI_TRACE/1', $sectionlessHash,
            "LExample;|call|(I)I|lib/arm64-v8a/libmain.so|$localRva",
            "LExample;|call|(J)I|lib/arm64-v8a/libmain.so|$hiddenRva")
        [IO.File]::WriteAllLines($sectionlessTrace, [string[]]$sectionlessRows)
        $callbackCandidate = Join-Path $work 'sectionless-callback.tg'
        $export = @(& $cli decompile-jni $sectionlessApk $sectionlessTrace 'LExample;' call '(J)I' $callbackCandidate)
        if ($LASTEXITCODE -ne 0 -or $export -cnotcontains
                "jni_callback owner=LExample; name=call signature=(J)I from=classes.dex rva=$hiddenRva apk_sha256=$sectionlessHash" -or
                -not ($export -cmatch '^exported=.* complete=False warnings=[1-9][0-9]*$') -or
                -not ($export -cmatch '^warning=JNI trace identifies the entry address;')) {
            throw "sectionless callback reconstruction did not record the inferred boundary: $export"
        }
        Add-Content -LiteralPath $callbackCandidate -Value "`nassert jni_callback_$hiddenRva() == 2" -Encoding ASCII
        $callbackExe = Join-Path $work 'sectionless-callback.exe'
        & daomai build --strict --release $callbackCandidate -o $callbackExe
        if ($LASTEXITCODE -ne 0) { throw 'sectionless callback candidate failed native build' }
        & $callbackExe
        if ($LASTEXITCODE -ne 0) { throw 'sectionless callback did not preserve the selected function result' }

        $neighbor = Join-Path $work 'sectionless-neighbor.tg'
        $neighbors = @(& $cli decompile-jni $sectionlessApk $sectionlessTrace 'LExample;' call '(I)I' $neighbor)
        if ($LASTEXITCODE -ne 0 -or -not ($neighbors -cmatch "^function=.* start=$localRva end=$hiddenRva ") -or
                -not ($neighbors -cmatch 'function end is inferred from the next observed JNI callback$')) {
            throw 'a preceding sectionless callback export overlapped the next observed callback'
        }

        $conflictingTrace = Join-Path $work 'conflicting-callback.trace'
        [IO.File]::WriteAllLines($conflictingTrace, [string[]]($sectionlessRows +
            "LExample;|call|(J)I|lib/arm64-v8a/libmain.so|$rva"))
        $conflict = @(& $cli decompile-jni $sectionlessApk $conflictingTrace 'LExample;' call '(J)I' $refused)
        if ($LASTEXITCODE -ne 1 -or (Test-Path -LiteralPath $refused) -or
                -not ($conflict -cmatch '^JNI trace records conflicting callbacks')) {
            throw 'conflicting JNI callbacks were accepted for reconstruction'
        }
        $badTargetTrace = Join-Path $work 'unaligned-callback.trace'
        [IO.File]::WriteAllLines($badTargetTrace, [string[]]@('TIGRSTUDIO_APK_JNI_TRACE/1',
            $nativeBefore.ToLowerInvariant(), "LExample;|call|(J)I|lib/arm64-v8a/libmain.so|$($rva + 1)"))
        $badTarget = @(& $cli decompile-jni $nativeApk $badTargetTrace 'LExample;' call '(J)I' $refused)
        if ($LASTEXITCODE -ne 1 -or (Test-Path -LiteralPath $refused) -or
                -not ($badTarget -cmatch '^JNI export blocked status=target_unverified')) {
            throw 'a misaligned callback was accepted for reconstruction'
        }
        $null = & $cli decompile-jni $nativeApk $sectionlessTrace 'LExample;' call '(J)I' $refused
        if ($LASTEXITCODE -ne 1 -or (Test-Path -LiteralPath $refused)) {
            throw 'a different APK accepted the sectionless callback trace'
        }
        Write-Host 'APK JNI callback reconstruction: ok (sectionless export, inferred boundary and rejection checks)'

        $ambiguousApk = Join-Path $work "native-ambiguous.apk"
        [IO.File]::Copy($nativeApk, $ambiguousApk)
        $zip = [System.IO.Compression.ZipFile]::Open(
            $ambiguousApk, [System.IO.Compression.ZipArchiveMode]::Update)
        try {
            $null = [System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile(
                $zip, (Join-Path $work "libsupport.so"), "lib/arm64-v8a/libother.so")
        } finally {
            $zip.Dispose()
        }
        $ambiguousGraph = @(& $cli analyze $ambiguousApk)
        if ($LASTEXITCODE -ne 0 -or $ambiguousGraph -cnotcontains
                "edge=JNI_SYMBOL from=classes.dex owner=LExample; name=call signature=(J)I abi=arm64-v8a status=ambiguous_libraries symbol=Java_Example_call__J" -or
                $ambiguousGraph -match 'edge=JNI_SYMBOL .*signature=\(J\)I .*status=package_candidate') {
            throw "same-ABI JNI provider ambiguity was lost"
        }
        & wsl.exe -- aarch64-linux-gnu-as --defsym short_only=1 -o "$wslWork/short.o" `
            "$wslRepo/tests/fixtures/apk-native-support.s"
        if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
        & wsl.exe -- aarch64-linux-gnu-ld -shared -o "$wslWork/libshort.so" "$wslWork/short.o"
        if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
        $shortApk = Join-Path $work "native-short.apk"
        $zip = [System.IO.Compression.ZipFile]::Open(
            $shortApk, [System.IO.Compression.ZipArchiveMode]::Create)
        try {
            $null = $zip.CreateEntry("AndroidManifest.xml")
            $null = [System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile(
                $zip, $dexPath, "classes.dex")
            $null = [System.IO.Compression.ZipFileExtensions]::CreateEntryFromFile(
                $zip, (Join-Path $work "libshort.so"), "lib/arm64-v8a/libshort.so")
        } finally {
            $zip.Dispose()
        }
        $shortGraph = @(& $cli analyze $shortApk)
        if ($LASTEXITCODE -ne 0 -or
                @($shortGraph -match 'status=ambiguous_short_name symbol=Java_Example_call$').Count -ne 2) {
            throw "overloaded declarations were paired to an ambiguous short JNI name"
        }
        Write-Host "APK dependency graph: ok (native edges, JNI overloads, hidden symbols and ABI ambiguity)"
    }
    Write-Host "APK inventory: ok (multi-DEX, ABI metadata, ambiguous and malformed input)"
} finally {
    Pop-Location
}
