param(
    [ValidatePattern('^[a-zA-Z0-9._:-]+$')][string]$AndroidSerial,
    [string]$AdbPath = "$env:LOCALAPPDATA/Android/Sdk/platform-tools/adb.exe",
    [string]$WslNdkRoot,
    [string]$WslD8
)

$ErrorActionPreference = "Stop"
$repoRoot = Split-Path -Parent $PSScriptRoot

function Invoke-ReplayCommand {
    param([string]$Command, [string[]]$Arguments)
    & $Command @Arguments
    if ($LASTEXITCODE -ne 0) {
        throw ("exit " + $LASTEXITCODE + " from " + $Command +
            " " + ($Arguments -join " "))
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
    New-Item -ItemType Directory -Force -Path "$work/original", "$work/rebuilt",
        "$work/classes", "out" | Out-Null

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

    $candidate = "$work/jni-subtract.tg"
    $export = @(Invoke-ReplayCommand $cli @("decompile-name",
        "$work/original/libjni-logic.so", "jni_subtract", $candidate))
    $export | Write-Host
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
    if ($AndroidSerial) {
        $sectionTool = "$work/package-art-fixture.exe"
        $rebuiltHelper = "$work/rebuilt/libjni-logic.so"
        Invoke-ReplayCommand daomai @('build', '--strict', '--release', '--path', '.',
            'tests/fixtures/jni-runtime/package_art_fixture.tg', '-o', $sectionTool)
        Invoke-ReplayCommand $sectionTool @($nativeHelper, $rebuiltHelper)
        $before = [IO.File]::ReadAllBytes((Join-Path $repoRoot $nativeHelper))
        $after = [IO.File]::ReadAllBytes((Join-Path $repoRoot $rebuiltHelper))
        if ($after.Length -le $before.Length) { throw "expected appended ELF section metadata" }
        for ($i = 0; $i -lt $before.Length; $i++) {
            if (($i -lt 40 -or ($i -ge 48 -and $i -lt 58) -or $i -ge 64) -and
                    $after[$i] -ne $before[$i]) {
                throw "Android fixture packaging changed existing ELF payload at offset $i"
            }
        }
        Invoke-ReplayCommand wsl.exe @('--', $WslD8, '--min-api', '26',
            '--output', $wslWork, "$wslWork/classes/Example.class")
        $remote = "/data/local/tmp/tigr-jni-replay-$runId"
        $adb = @('-s', $AndroidSerial)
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
                    "LD_LIBRARY_PATH=$directory $art -cp $remote/classes.dex Example $directory/libjni-bridge.so")))
                if ($traces[$variant] -cnotcontains 'fixture=TIGRSTUDIO_JNI_REPLAY/1 vm=Dalvik') {
                    throw "$variant did not run on the Android VM"
                }
            }
        } finally {
            Invoke-ReplayCommand $AdbPath ($adb + @('shell', 'rm', '-f') + $remoteFiles)
            Invoke-ReplayCommand $AdbPath ($adb + @('shell', 'rmdir') + $remoteDirs + @($remote))
        }
        [IO.File]::WriteAllLines((Join-Path $repoRoot "$work/android-runtime.txt"),
            [string[]]@("abi=$abi", "api=$api", "fingerprint=$fingerprint", "vm=$artVersion"))
    } else {
        foreach ($variant in @('original', 'rebuilt')) {
            $directory = "$wslWork/$variant"
            $loaderPaths[$variant] = "$directory/libjni-logic.so"
            $traces[$variant] = @(Invoke-ReplayCommand wsl.exe @('--', 'env',
                '-u', 'LD_PRELOAD', '-u', 'LD_AUDIT', "LD_LIBRARY_PATH=$directory",
                "$jdk/bin/java", '-cp', "$wslWork/classes", 'Example',
                "$directory/libjni-bridge.so"))
        }
    }
    $hashes = @{}
    foreach ($variant in @("original", "rebuilt")) {
        $hash = (Get-FileHash -Algorithm SHA256 -LiteralPath "$work/$variant/libjni-logic.so").Hash
        $hashes[$variant] = $hash
        $lines = $traces[$variant]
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
        "registration owner=LExample; name=subtract signature=(II)I status=0"
        "registration owner=LExample; name=subtract signature=(JJ)J status=0"
        "call signature=(II)I left=27 right=-2 result=29"
        "call signature=(II)I left=-7 right=19 result=-26"
        "call signature=(JJ)J left=4294967296 right=1 result=4294967295"
        "call signature=(JJ)J left=-4294967296 right=7 result=-4294967303"
        "call signature=(JJ)J left=-9223372036854775808 right=1 result=9223372036854775807"
        "call signature=(JJ)J left=9223372036854775807 right=-1 result=-9223372036854775808"
        "corpus signature=(JJ)J seed=12345 edge_pairs=49 random_pairs=1024"
    )
    foreach ($variant in @("original", "rebuilt")) {
        $observations = @($traces[$variant] -match '^(registration|call|corpus) ')
        if (($expected -join "`n") -cne ($observations -join "`n")) {
            throw "$variant JNI observations did not match the expected ordered trace"
        }
    }
    $expected | Write-Host
    $runtime = if ($AndroidSerial) { "android-art-x86_64 api=$api" } else { 'openjdk-linux-x64' }
    Write-Host "JNI runtime replay: ok runtime=$runtime registrations=2 explicit_calls=6 corpus_pairs=1073 artifacts=$work"
} finally {
    Pop-Location
}
