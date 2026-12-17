param(
    [ValidatePattern('^[a-zA-Z0-9._:-]+$')][string]$AndroidSerial,
    [string]$AdbPath = "$env:LOCALAPPDATA/Android/Sdk/platform-tools/adb.exe",
    [string]$WslNdkRoot,
    [string]$WslD8,
    [string]$WslAndroidJar,
    [string]$ModuleRoot
)

$ErrorActionPreference = "Stop"
$repoRoot = Split-Path -Parent $PSScriptRoot
if (-not $ModuleRoot) { $ModuleRoot = Split-Path -Parent $repoRoot }

function Invoke-ReplayCommand {
    param([string]$Command, [string[]]$Arguments)
    & $Command @Arguments
    if ($LASTEXITCODE -ne 0) {
        throw ("exit " + $LASTEXITCODE + " from " + $Command +
            " " + ($Arguments -join " "))
    }
}

function New-FixtureApk {
    param([string]$Variant, [string]$Package)

    $variantWork = "$work/$Variant"
    $variantWsl = "$wslWork/$Variant"
    $manifest = (Get-Content -LiteralPath 'tests/fixtures/jni-runtime/AndroidManifest.xml' -Raw).
        Replace('="org.tigrrev.jnifixture"', ('="' + $Package + '"'))
    [IO.File]::WriteAllText((Join-Path $repoRoot "$variantWork/AndroidManifest.xml"), $manifest)
    Invoke-ReplayCommand wsl.exe @('--', "$tools/aapt2", 'link', '-I', $WslAndroidJar,
        '--manifest', "$variantWsl/AndroidManifest.xml", '-o', "$variantWsl/unsigned.apk") | Write-Host
    $zip = [IO.Compression.ZipFile]::Open((Join-Path $repoRoot "$variantWork/unsigned.apk"), 'Update')
    try {
        $libraries = @('libjni-logic.so', 'libjni-bridge.so')
        if ($Variant -ceq 'callback') { $libraries += 'libjni-callback-int.so', 'libjni-callback-long.so' }
        foreach ($library in $libraries) {
            $null = [IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip,
                (Join-Path $repoRoot "$variantWork/$library"), "lib/x86_64/$library")
        }
        $null = [IO.Compression.ZipFileExtensions]::CreateEntryFromFile($zip,
            (Join-Path $repoRoot "$work/classes.dex"), 'classes.dex')
    } finally {
        $zip.Dispose()
    }
    Invoke-ReplayCommand wsl.exe @('--', "$tools/zipalign", '-f', '4',
        "$variantWsl/unsigned.apk", "$variantWsl/aligned.apk") | Write-Host
    Invoke-ReplayCommand wsl.exe @('--', "$tools/apksigner", 'sign', '--ks', "$wslWork/fixture.p12",
        '--ks-pass', 'pass:fixture-only', '--out', "$variantWsl/fixture.apk", "$variantWsl/aligned.apk") | Write-Host
    Invoke-ReplayCommand wsl.exe @('--', "$tools/apksigner", 'verify', "$variantWsl/fixture.apk") | Write-Host
}

function Invoke-InstalledReplay {
    param([string]$Variant, [string]$Package)

    $variantWork = "$work/$Variant"
    Invoke-ReplayCommand $AdbPath ($adb + @('install', '--no-incremental', '--user', '0',
        "$variantWork/fixture.apk")) | Write-Host
    try {
        $installed = (Invoke-ReplayCommand $AdbPath ($adb + @('shell', 'pm', 'path', '--user', '0', $Package)))
        $raw = @(Invoke-ReplayCommand $AdbPath ($adb + @('shell', 'timeout', '60', 'am', 'instrument', '-w', '-r',
            '--user', '0', "$Package/org.tigrrev.jnifixture.ReplayInstrumentation")))
        [IO.File]::WriteAllLines((Join-Path $repoRoot "$variantWork/instrumentation.txt"), [string[]]$raw)
        if ($raw -cnotcontains 'INSTRUMENTATION_CODE: -1' -or
                $raw -cnotcontains "INSTRUMENTATION_RESULT: fixture_package=$Package" -or
                -not ($raw -match '^INSTRUMENTATION_RESULT: fixture_uid=[1-9][0-9]{4,}$')) {
            throw "$Variant did not complete instrumentation in its app sandbox: $($raw -join ' ')"
        }
        $traceLine = @($raw -cmatch '^INSTRUMENTATION_RESULT: fixture_trace=[A-Za-z0-9+/=]+$')
        $pathLine = @($raw -cmatch '^INSTRUMENTATION_RESULT: fixture_library_dir=/data/app/.+/lib/x86_64$')
        if ($traceLine.Count -ne 1 -or $pathLine.Count -ne 1 -or
                $installed -cnotmatch '^package:/data/app/.+/base.apk$') {
            throw "$Variant did not report one trace and extracted native library directory"
        }
        $libraryDir = $pathLine[0] -creplace '^INSTRUMENTATION_RESULT: fixture_library_dir=', ''
        if ($installed -cne ('package:' + ($libraryDir -creplace '/lib/x86_64$', '/base.apk'))) {
            throw "$Variant loaded outside its installed APK directory"
        }
        $traceBytes = [Convert]::FromBase64String(($traceLine[0] -creplace '^INSTRUMENTATION_RESULT: fixture_trace=', ''))
        $trace = [Text.Encoding]::UTF8.GetString($traceBytes).TrimEnd() -split '\r?\n'
        $apkHash = (Get-FileHash -Algorithm SHA256 -LiteralPath "$variantWork/fixture.apk").Hash.ToLowerInvariant()
        if ($raw -cnotcontains "INSTRUMENTATION_RESULT: fixture_apk_sha256=$apkHash") {
            throw "$Variant reported an unexpected installed APK digest"
        }
        if ($Variant -ceq 'callback') {
            foreach ($width in 'int', 'long') {
                $library = "libjni-callback-$width.so"
                $callbackHash = (Get-FileHash -Algorithm SHA256 -LiteralPath "$variantWork/$library").Hash.ToLowerInvariant()
                if ($trace -cnotcontains "callback_${width}_implementation_path=$libraryDir/$library" -or
                        $trace -cnotcontains "callback_${width}_implementation_sha256=$callbackHash") {
                    throw "Android did not load the expected $width callback library"
                }
            }
        }
        $registrationRows = @('TIGRSTUDIO_APK_JNI_TRACE/1', $apkHash)
        foreach ($observation in @($trace -cmatch '^registration_target ')) {
            if ($observation -cnotmatch '^registration_target owner=(\S+) name=(\S+) signature=(\S+) path=(\S+) rva=([0-9]+)$' -or
                    $Matches[4] -cne "$libraryDir/libjni-bridge.so") {
                throw "$Variant registered a callback outside the expected JNI bridge"
            }
            $registrationRows += "$($Matches[1])|$($Matches[2])|$($Matches[3])|lib/x86_64/libjni-bridge.so|$($Matches[5])"
        }
        if ($registrationRows.Count -ne 4) { throw "$Variant did not report two registration targets" }
        [IO.File]::WriteAllLines((Join-Path $repoRoot "$variantWork/apk-jni.trace"), [string[]]$registrationRows)
        return @{ trace = $trace; helper = "$libraryDir/libjni-logic.so" }
    } finally {
        Invoke-ReplayCommand $AdbPath ($adb + @('uninstall', $Package)) | Write-Host
    }
}

function Publish-ArtFixture {
    param([string]$NativePath, [string]$AndroidPath)
    Invoke-ReplayCommand $sectionTool @($NativePath, $AndroidPath)
    $before = [IO.File]::ReadAllBytes((Join-Path $repoRoot $NativePath))
    $after = [IO.File]::ReadAllBytes((Join-Path $repoRoot $AndroidPath))
    if ($after.Length -le $before.Length) { throw 'expected appended ELF section metadata' }
    for ($i = 0; $i -lt $before.Length; $i++) {
        if (($i -lt 40 -or ($i -ge 48 -and $i -lt 58) -or $i -ge 64) -and $after[$i] -ne $before[$i]) {
            throw "Android fixture packaging changed existing ELF payload at offset $i"
        }
    }
}

Push-Location $repoRoot
try {
    $wslRoot = (Invoke-ReplayCommand wsl.exe @("--", "wslpath", "-a",
        $repoRoot.Replace("\", "/"))).Trim()
    $javac = (Invoke-ReplayCommand wsl.exe @("--", "which", "javac")).Trim()
    $javacPath = (Invoke-ReplayCommand wsl.exe @("--", "readlink", "-f", $javac)).Trim()
    if ($javacPath -notmatch '/bin/javac$') { throw "could not locate the JDK" }
    $jdk = $javacPath -replace '/bin/javac$', ''
    Invoke-ReplayCommand wsl.exe @("--", "uname", "-m") |
        ForEach-Object { if ($_ -ne "x86_64") { throw "replay requires Linux x86-64" } }
    $runId = [guid]::NewGuid().ToString("N").Substring(0, 12)
    $work = "work/jni-runtime-replay/$runId"
    $wslWork = "$wslRoot/$work"
    $fixtures = "$wslRoot/tests/fixtures/jni-runtime"
    $fixtureClass = 'org.tigrrev.jnifixture.Example'
    New-Item -ItemType Directory -Force -Path "$work/original", "$work/rebuilt",
        "$work/classes", "out" | Out-Null

    if ($WslAndroidJar -and -not $AndroidSerial) { throw '-WslAndroidJar requires -AndroidSerial' }
    if ($AndroidSerial) {
        if (-not $WslNdkRoot -or -not $WslD8) {
            throw "Android replay requires -WslNdkRoot and -WslD8"
        }
        $abi = (Invoke-ReplayCommand $AdbPath @('-s', $AndroidSerial, 'shell',
            'getprop', 'ro.product.cpu.abi')).Trim()
        if ($abi -ne 'x86_64') { throw "Android replay requires Android x86_64; found $abi" }
        $api = (Invoke-ReplayCommand $AdbPath @('-s', $AndroidSerial, 'shell',
            'getprop', 'ro.build.version.sdk')).Trim()
        if ([int]$api -lt 26) { throw "Android replay requires API 26 or newer; found $api" }
        if ($WslAndroidJar) {
            $userState = (Invoke-ReplayCommand $AdbPath @('-s', $AndroidSerial, 'shell',
                'am', 'get-started-user-state', '0')).Trim()
            if ($userState -ne 'RUNNING_UNLOCKED') {
                throw "Installed APK replay requires Android user 0 to be unlocked; found $userState"
            }
        }
        $fingerprint = (Invoke-ReplayCommand $AdbPath @('-s', $AndroidSerial, 'shell',
            'getprop', 'ro.build.fingerprint')).Trim()
        $art = (Invoke-ReplayCommand $AdbPath @('-s', $AndroidSerial, 'shell',
            'command -v dalvikvm64')).Trim()
        if ($art -notmatch '^/(apex|system)/[a-zA-Z0-9./_-]+/dalvikvm64$') {
            throw "could not locate dalvikvm64 on the selected device"
        }
        $artVersion = Invoke-ReplayCommand $AdbPath @('-s', $AndroidSerial, 'shell', $art, '-showversion')
        $clang = "$WslNdkRoot/toolchains/llvm/prebuilt/linux-x86_64/bin/clang"
        Invoke-ReplayCommand wsl.exe @('--', $clang, '--target=x86_64-linux-android26',
            '-shared', '-nostdlib', '-Wl,-soname,libjni-logic.so',
            '-o', "$wslWork/original/libjni-logic.so", "$fixtures/jni-logic.s")
        Invoke-ReplayCommand wsl.exe @('--', $clang, '--target=x86_64-linux-android26',
            '-shared', '-fPIC', '-Wall', '-Wextra', '-Werror',
            '-o', "$wslWork/original/libjni-bridge.so", "$fixtures/jni-bridge.c",
            "-L$wslWork/original", '-Wl,-z,defs', '-ljni-logic', '-ldl')
        if ($WslAndroidJar) {
            $strip = "$WslNdkRoot/toolchains/llvm/prebuilt/linux-x86_64/bin/llvm-strip"
            Invoke-ReplayCommand wsl.exe @('--', $strip, '--strip-unneeded', "$wslWork/original/libjni-bridge.so")
        }
    } else {
        Invoke-ReplayCommand wsl.exe @("--", "gcc", "-shared", "-nostdlib",
            "-Wl,-soname,libjni-logic.so", "-o", "$wslWork/original/libjni-logic.so",
            "$fixtures/jni-logic.s")
        Invoke-ReplayCommand wsl.exe @("--", "gcc", "-shared", "-fPIC",
            "-Wall", "-Wextra", "-Werror", "-I$jdk/include", "-I$jdk/include/linux",
            "-o", "$wslWork/original/libjni-bridge.so", "$fixtures/jni-bridge.c",
            "-L$wslWork/original", "-Wl,-z,defs", "-ljni-logic", "-ldl")
    }

    $cli = ".\out\tigrrev.exe"
    Invoke-ReplayCommand daomai @("build", "--strict", "--release",
        "apps/cli/main.tg", "--path", ".", "-o", $cli)
    Invoke-ReplayCommand wsl.exe @("--", $javacPath, '--release', '8', '-Xlint:-options', "-d", "$wslWork/classes",
        "$fixtures/Example.java")
    if ($AndroidSerial) {
        $classDir = "$wslWork/classes/org/tigrrev/jnifixture"
        $dexArgs = @('--', $WslD8, '--min-api', '26', '--output', $wslWork, "$classDir/Example.class")
        if ($WslAndroidJar) {
            Invoke-ReplayCommand wsl.exe @('--', $javacPath, '--release', '8', '-Xlint:-options',
                '-classpath', "$WslAndroidJar`:$wslWork/classes", '-d', "$wslWork/classes",
                "$fixtures/ReplayInstrumentation.java")
            $dexArgs += @('--lib', $WslAndroidJar, "$classDir/ReplayInstrumentation.class")
        }
        Invoke-ReplayCommand wsl.exe $dexArgs
    }

    $candidate = "$work/jni-subtract.tg"
    if ($WslAndroidJar) {
        Add-Type -AssemblyName System.IO.Compression
        Add-Type -AssemblyName System.IO.Compression.FileSystem
        $tools = $WslD8 -creplace '/d8$', ''
        Invoke-ReplayCommand wsl.exe @('--', "$jdk/bin/keytool", '-genkeypair', '-alias', 'fixture',
            '-keystore', "$wslWork/fixture.p12", '-storepass', 'fixture-only', '-keyalg', 'RSA',
            '-keysize', '2048', '-validity', '30', '-dname', 'CN=TigrRev fixture') | Write-Host
        New-FixtureApk 'original' "org.tigrrev.jnifixture.r$runId.original"
        $modulePaths = @('--path', '.')
        foreach ($module in @('tigr_zip', 'tigr_deflate', 'tigr_checksums', 'tigr_bytesutil', 'tigr_sha256')) {
            $modulePath = Join-Path $ModuleRoot $module
            if (-not (Test-Path -LiteralPath $modulePath -PathType Container)) {
                throw "missing dependency checkout: $modulePath (set -ModuleRoot)"
            }
            $modulePaths += @('--path', $modulePath)
        }
        $apkCli = "$work/tigrrev-apk.exe"
        Invoke-ReplayCommand daomai (@('build', '--release', 'apps/cli/apk_inspect.tg',
            '-o', $apkCli) + $modulePaths)
        $member = 'lib/x86_64/libjni-logic.so'
        $export = @(Invoke-ReplayCommand $apkCli @('decompile-native', "$work/original/fixture.apk",
            $member, 'jni_subtract', $candidate))
        $referenceDigest = (Get-FileHash -Algorithm SHA256 -LiteralPath "$work/original/libjni-logic.so").Hash.ToLowerInvariant()
        if ($export -cnotcontains "apk_member=$member abi=x86_64 member_sha256=$referenceDigest") {
            throw 'reconstruction input did not match the native member of the reference APK'
        }
    } else {
        $export = @(Invoke-ReplayCommand $cli @('decompile-name', "$work/original/libjni-logic.so",
            'jni_subtract', $candidate))
    }
    $export | Write-Host
    [IO.File]::WriteAllLines((Join-Path $repoRoot "$work/candidate-export.txt"), [string[]]$export)
    if (-not ($export -match '^exported=.* complete=True warnings=0$')) {
        throw "scalar JNI helper reconstruction is incomplete"
    }
    $nativeHelper = "$work/rebuilt/libjni-logic.so"
    if ($AndroidSerial) {
        New-Item -ItemType Directory -Path "$work/tigr" | Out-Null
        $nativeHelper = "$work/tigr/libjni-logic.so"
    }
    & .\scripts\package-tigr-candidate.ps1 -CandidatePath $candidate `
        -FunctionName jni_subtract -Arity 2 -ProjectDir "$work/candidate-project" `
        -OutputPath $nativeHelper
    if ($LASTEXITCODE -ne 0) { throw "could not package the rebuilt JNI helper" }
    Copy-Item -LiteralPath "$work/original/libjni-bridge.so" `
        -Destination "$work/rebuilt/libjni-bridge.so"

    $traces = @{}
    $loaderPaths = @{}
    $variants = @('original', 'rebuilt')
    if ($AndroidSerial) {
        $sectionTool = "$work/package-art-fixture.exe"
        $rebuiltHelper = "$work/rebuilt/libjni-logic.so"
        Invoke-ReplayCommand daomai @('build', '--strict', '--release', '--path', '.',
            'tests/fixtures/jni-runtime/package_art_fixture.tg', '-o', $sectionTool)
        Publish-ArtFixture $nativeHelper $rebuiltHelper
        $adb = @('-s', $AndroidSerial)
        if ($WslAndroidJar) {
            New-FixtureApk 'rebuilt' "org.tigrrev.jnifixture.r$runId.rebuilt"
            foreach ($variant in @('original', 'rebuilt')) {
                $installedReplay = Invoke-InstalledReplay $variant "org.tigrrev.jnifixture.r$runId.$variant"
                $traces[$variant] = $installedReplay.trace
                $loaderPaths[$variant] = $installedReplay.helper
            }
            $linked = @(Invoke-ReplayCommand $cli @('symbols', "$work/rebuilt/libjni-bridge.so") |
                Where-Object { $_ -cmatch '^symbol=jni_subtract .* kind=import .* link_slot=[0-9]+$' })
            if ($linked.Count -ne 1 -or $linked[0] -cnotmatch ' link_slot=([0-9]+)$') {
                throw 'fixture helper did not resolve to one verified import thunk'
            }
            $helperSlot = $Matches[1]
            $rebuiltHash = (Get-FileHash -Algorithm SHA256 -LiteralPath "$work/rebuilt/fixture.apk").Hash.ToLowerInvariant()
            $contract = "$work/rebuilt/jni-call-abi.txt"
            [IO.File]::WriteAllLines((Join-Path $repoRoot $contract), [string[]]@(
                'TIGRSTUDIO_APK_CALL_ABI/1', $rebuiltHash, 'lib/x86_64/libjni-bridge.so',
                "$helperSlot|jni_subtract|i64|i64,i64"))
            $callbackRanges = @()
            foreach ($signature in @('(II)I', '(JJ)J')) {
                $suffix = if ($signature -ceq '(II)I') { 'int' } else { 'long' }
                $callback = "$work/rebuilt/jni-callback-$suffix.tg"
                $callbackExport = @(Invoke-ReplayCommand $apkCli @('decompile-jni', "$work/rebuilt/fixture.apk",
                    "$work/rebuilt/apk-jni.trace", 'Lorg/tigrrev/jnifixture/Example;', 'subtract', $signature,
                    $callback, '--abi', $contract))
                if (-not ($callbackExport -cmatch '^exported=.* complete=False warnings=[1-9][0-9]*$') -or
                        -not ($callbackExport -cmatch '^warning=JNI trace identifies the entry address;')) {
                    throw "stripped JNI callback $signature did not preserve its boundary uncertainty"
                }
                $range = @($callbackExport -cmatch '^function=\S+ start=[0-9]+ end=[0-9]+ confidence=')
                if ($range.Count -ne 1 -or $range[0] -cnotmatch ' start=([0-9]+) end=([0-9]+) ') {
                    throw "stripped JNI callback $signature did not report one range"
                }
                $callbackRanges += [pscustomobject]@{ Start = [int64]$Matches[1]; End = [int64]$Matches[2] }
                [IO.File]::WriteAllLines((Join-Path $repoRoot "$work/rebuilt/jni-callback-$suffix.txt"),
                    [string[]]$callbackExport)
            }
            $ordered = @($callbackRanges | Sort-Object Start)
            if ($ordered[0].End -gt $ordered[1].Start) {
                throw 'stripped APK reconstruction exceeded the next observed callback address'
            }
            $smokeSource = "$work/rebuilt/jni-callback-int-smoke.tg"
            $smokeExe = "$work/rebuilt/jni-callback-int-smoke.exe"
            Invoke-ReplayCommand wsl.exe @('--', 'python3', "$fixtures/write_callback_smoke.py",
                "$wslWork/rebuilt/jni-callback-int.tg", "$wslWork/rebuilt/jni-callback-int-smoke.tg")
            Invoke-ReplayCommand daomai @('build', '--strict', '--release', $smokeSource, '-o', $smokeExe)
            Invoke-ReplayCommand $smokeExe @() | Write-Host

            New-Item -ItemType Directory -Path "$work/callback" | Out-Null
            foreach ($width in 'int', 'long') {
                $callbackRuntime = "$work/callback-$width-runtime.tg"
                $library = "libjni-callback-$width.so"
                Invoke-ReplayCommand wsl.exe @('--', 'python3', "$fixtures/bind_callback_fixture.py", $width,
                    "$wslWork/rebuilt/jni-callback-$width.tg", "$wslWork/jni-subtract.tg",
                    "$wslWork/callback-$width-runtime.tg")
                & .\scripts\package-tigr-candidate.ps1 -CandidatePath $callbackRuntime -FunctionName "tigr_jni_callback_$width" `
                    -Arity 4 -ProjectDir "$work/callback-$width-project" -OutputPath "$work/tigr/$library"
                if ($LASTEXITCODE -ne 0) { throw "could not package the reconstructed $width callback" }
                Publish-ArtFixture "$work/tigr/$library" "$work/callback/$library"
            }
            Copy-Item -LiteralPath $rebuiltHelper -Destination "$work/callback/libjni-logic.so"
            Invoke-ReplayCommand wsl.exe @('--', $clang, '--target=x86_64-linux-android26',
                '-DTIGR_CALLBACK', '-shared', '-fPIC', '-Wall', '-Wextra', '-Werror',
                '-o', "$wslWork/callback/libjni-bridge.so", "$fixtures/jni-bridge.c",
                "-L$wslWork/original", '-Wl,-z,defs', '-ljni-logic', '-ldl')
            New-FixtureApk 'callback' "org.tigrrev.jnifixture.r$runId.callback"
            $callbackReplay = Invoke-InstalledReplay 'callback' "org.tigrrev.jnifixture.r$runId.callback"
            $traces.callback = $callbackReplay.trace
            $loaderPaths.callback = $callbackReplay.helper
            $variants += 'callback'
        } else {
            $remote = "/data/local/tmp/tigr-jni-replay-$runId"
            Invoke-ReplayCommand $AdbPath ($adb + @('shell', 'mkdir', $remote))
            $remoteFiles = @("$remote/classes.dex")
            $remoteDirs = @()
            try {
                Invoke-ReplayCommand $AdbPath ($adb + @('push', "$work/classes.dex", "$remote/classes.dex")) | Write-Host
                foreach ($variant in @('original', 'rebuilt')) {
                    $directory = "$remote/$variant"
                    Invoke-ReplayCommand $AdbPath ($adb + @('shell', 'mkdir', $directory))
                    $remoteDirs += $directory
                    foreach ($library in @('libjni-logic.so', 'libjni-bridge.so')) {
                        $remoteFiles += "$directory/$library"
                        Invoke-ReplayCommand $AdbPath ($adb + @('push', "$work/$variant/$library", "$directory/$library")) | Write-Host
                    }
                    $loaderPaths[$variant] = "$directory/libjni-logic.so"
                    $traces[$variant] = @(Invoke-ReplayCommand $AdbPath ($adb + @('shell',
                        "LD_LIBRARY_PATH=$directory $art -cp $remote/classes.dex $fixtureClass $directory/libjni-bridge.so")))
                }
            } finally {
                Invoke-ReplayCommand $AdbPath ($adb + @('shell', 'rm', '-f') + $remoteFiles)
                Invoke-ReplayCommand $AdbPath ($adb + @('shell', 'rmdir') + $remoteDirs + @($remote))
            }
        }
        [IO.File]::WriteAllLines((Join-Path $repoRoot "$work/android-runtime.txt"),
            [string[]]@("abi=$abi", "api=$api", "fingerprint=$fingerprint", "vm=$artVersion"))
    } else {
        foreach ($variant in @('original', 'rebuilt')) {
            $directory = "$wslWork/$variant"
            $loaderPaths[$variant] = "$directory/libjni-logic.so"
            $traces[$variant] = @(Invoke-ReplayCommand wsl.exe @('--', 'env',
                '-u', 'LD_PRELOAD', '-u', 'LD_AUDIT', "LD_LIBRARY_PATH=$directory",
                "$jdk/bin/java", '-cp', "$wslWork/classes", $fixtureClass,
                "$directory/libjni-bridge.so"))
        }
    }
    $hashes = @{}
    foreach ($variant in $variants) {
        $hash = (Get-FileHash -Algorithm SHA256 -LiteralPath "$work/$variant/libjni-logic.so").Hash
        $hashes[$variant] = $hash
        $lines = $traces[$variant]
        if ($AndroidSerial -and $lines -cnotcontains 'fixture=TIGRSTUDIO_JNI_REPLAY/1 vm=Dalvik') {
            throw "$variant did not run on the Android VM"
        }
        if ($lines -notcontains "implementation_sha256=$hash" -or
                $lines -cnotcontains "implementation_path=$($loaderPaths[$variant])") {
            throw "$variant did not report the expected helper digest and loader path"
        }
        [IO.File]::WriteAllLines((Join-Path $repoRoot "$work/$variant.trace.txt"), [string[]]$lines)
    }
    if ($hashes.original -eq $hashes.rebuilt) {
        throw "expected distinct original and rebuilt helper binaries"
    }
    $expected = @(
        "registration owner=Lorg/tigrrev/jnifixture/Example; name=subtract signature=(II)I status=0"
        "registration owner=Lorg/tigrrev/jnifixture/Example; name=subtract signature=(JJ)J status=0"
        "call signature=(II)I left=27 right=-2 result=29"
        "call signature=(II)I left=-7 right=19 result=-26"
        "call signature=(JJ)J left=4294967296 right=1 result=4294967295"
        "call signature=(JJ)J left=-4294967296 right=7 result=-4294967303"
        "call signature=(JJ)J left=-9223372036854775808 right=1 result=9223372036854775807"
        "call signature=(JJ)J left=9223372036854775807 right=-1 result=-9223372036854775808"
        "corpus signature=(II)I seed=12345 edge_pairs=49 random_pairs=1024"
        "corpus signature=(JJ)J seed=12345 edge_pairs=49 random_pairs=1024"
    )
    foreach ($variant in $variants) {
        $observations = @($traces[$variant] -match '^(registration|call|corpus) ')
        if (($expected -join "`n") -cne ($observations -join "`n")) {
            throw "$variant JNI observations did not match the expected ordered trace"
        }
    }
    $expected | Write-Host
    $runtime = if ($AndroidSerial) { "android-art-x86_64 api=$api" } else { 'openjdk-linux-x64' }
    if ($WslAndroidJar) { $runtime += ' mode=installed-apk' }
    Write-Host "JNI runtime replay: ok runtime=$runtime variants=$($variants.Count) registrations=2 explicit_calls=6 corpus_pairs_per_overload=1073 artifacts=$work"
} finally {
    Pop-Location
}
