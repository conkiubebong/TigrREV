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

    $cli = ".\out\tigrrev.exe"
    Invoke-ReplayCommand daomai @("build", "--strict", "--release",
        "apps/cli/main.tg", "--path", ".", "-o", $cli)
    Invoke-ReplayCommand wsl.exe @("--", "gcc", "-shared", "-nostdlib",
        "-Wl,-soname,libjni-logic.so", "-o", "$wslWork/original/libjni-logic.so",
        "$fixtures/jni-logic.s")
    Invoke-ReplayCommand wsl.exe @("--", "gcc", "-shared", "-fPIC",
        "-Wall", "-Wextra", "-Werror", "-I$jdk/include", "-I$jdk/include/linux",
        "-o", "$wslWork/original/libjni-bridge.so", "$fixtures/jni-bridge.c",
        "-L$wslWork/original", "-Wl,-z,defs", "-ljni-logic", "-ldl")
    Invoke-ReplayCommand wsl.exe @("--", $javacPath, "-d", "$wslWork/classes",
        "$fixtures/Example.java")

    $candidate = "$work/jni-subtract.tg"
    $export = @(Invoke-ReplayCommand $cli @("decompile-name",
        "$work/original/libjni-logic.so", "jni_subtract", $candidate))
    $export | Write-Host
    if (-not ($export -match '^exported=.* complete=True warnings=0$')) {
        throw "scalar JNI helper reconstruction is incomplete"
    }
    & .\scripts\package-tigr-candidate.ps1 -CandidatePath $candidate `
        -FunctionName jni_subtract -Arity 2 -ProjectDir "$work/candidate-project" `
        -OutputPath "$work/rebuilt/libjni-logic.so"
    if ($LASTEXITCODE -ne 0) { throw "could not package the rebuilt JNI helper" }
    Copy-Item -LiteralPath "$work/original/libjni-bridge.so" `
        -Destination "$work/rebuilt/libjni-bridge.so"

    $original = @(Invoke-ReplayCommand wsl.exe @("--", "env",
        "-u", "LD_PRELOAD", "-u", "LD_AUDIT", "LD_LIBRARY_PATH=$wslWork/original",
        "$jdk/bin/java", "-cp", "$wslWork/classes", "Example",
        "$wslWork/original/libjni-bridge.so"))
    $rebuilt = @(Invoke-ReplayCommand wsl.exe @("--", "env",
        "-u", "LD_PRELOAD", "-u", "LD_AUDIT", "LD_LIBRARY_PATH=$wslWork/rebuilt",
        "$jdk/bin/java", "-cp", "$wslWork/classes", "Example",
        "$wslWork/rebuilt/libjni-bridge.so"))
    $traces = @{ original = $original; rebuilt = $rebuilt }
    $hashes = @{}
    foreach ($variant in @("original", "rebuilt")) {
        $hash = (Get-FileHash -Algorithm SHA256 -LiteralPath "$work/$variant/libjni-logic.so").Hash
        $hashes[$variant] = $hash
        $lines = $traces[$variant]
        if ($lines -notcontains "implementation_sha256=$hash" -or
                $lines -cnotcontains "implementation_path=$wslWork/$variant/libjni-logic.so") {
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
    Write-Host "JNI runtime replay: ok registrations=2 explicit_calls=6 corpus_pairs=1073 artifacts=$work"
} finally {
    Pop-Location
}
