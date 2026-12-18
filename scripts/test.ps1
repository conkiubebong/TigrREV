param(
    [switch]$IncludeTargetSpecific,
    [switch]$RunLinuxTarget,
    [switch]$BuildOnly
)

$repoRoot = Split-Path -Parent $PSScriptRoot
Push-Location $repoRoot
try {
    & (Join-Path $PSScriptRoot "verify-repository-hygiene.ps1") -Quiet
    if ($LASTEXITCODE -ne 0) {
        exit 1
    }
    $failed = $false
    if (-not $BuildOnly) {
        & powershell -NoProfile -ExecutionPolicy Bypass -File tests\benchmark_validation.ps1
        if ($LASTEXITCODE -ne 0) {
            exit 1
        }
        $skipped = @(
            "linux_memory_test.tg",
            "linux_register_compile_test.tg",
            "linux_register_runtime_test.tg",
            "linux_trace_compile_test.tg",
            "linux_trace_runtime_test.tg",
            "android_memory_compile_test.tg",
            "android_register_compile_test.tg",
            "android_trace_compile_test.tg"
        )
        $crossTargets = @{
            "linux_memory_test.tg" = "linux"
            "linux_register_compile_test.tg" = "linux"
            "linux_register_runtime_test.tg" = "linux"
            "linux_trace_compile_test.tg" = "linux"
            "linux_trace_runtime_test.tg" = "linux"
            "android_memory_compile_test.tg" = "android-arm64"
            "android_register_compile_test.tg" = "android-arm64"
            "android_trace_compile_test.tg" = "android-arm64"
        }
        $testFiles = Get-ChildItem tests\*.tg | Sort-Object Name
        foreach ($testFile in $testFiles) {
            if (-not $IncludeTargetSpecific -and $skipped -contains $testFile.Name) {
                continue
            }
            Write-Host ("[test] " + $testFile.Name)
            if ($IncludeTargetSpecific -and $crossTargets.ContainsKey($testFile.Name)) {
                $target = $crossTargets[$testFile.Name]
                $output = "out\target-" + $testFile.BaseName
                Write-Host ("[target=" + $target + "] " + $testFile.Name)
                & daomai build --strict --target=$target $testFile.FullName --path . -o $output
            } else {
                & daomai run --strict --path . $testFile.FullName
            }
            if ($LASTEXITCODE -ne 0) {
                $failed = $true
            }
        }
        & daomai run --strict --path . apps\desktop\model_smoke.tg
        if ($LASTEXITCODE -ne 0) { $failed = $true }
        & daomai run --strict --path . apps\desktop\ui_smoke.tg
        if ($LASTEXITCODE -ne 0) { $failed = $true }
    }
    & daomai build --strict --release apps\cli\main.tg --path . -o out\tigrrev.exe
    if ($LASTEXITCODE -ne 0) {
        $failed = $true
    } else {
        $windowsVersion = & .\out\tigrrev.exe version
        if ($LASTEXITCODE -ne 0 -or -not ($windowsVersion -match '^engine=')) {
            $failed = $true
        }
    }
    if ($IncludeTargetSpecific -and $RunLinuxTarget) {
        $drive = $repoRoot.Substring(0, 1).ToLower()
        $wslRoot = "/mnt/" + $drive + $repoRoot.Substring(2).Replace("\", "/")
    }
    if (-not $BuildOnly) {
        & powershell -NoProfile -ExecutionPolicy Bypass -File tests\export_index_validation.ps1
        if ($LASTEXITCODE -ne 0) { $failed = $true }
    }
    if ($IncludeTargetSpecific -and $RunLinuxTarget -and -not $BuildOnly) {
        & wsl bash -lc ($wslRoot + "/out/target-linux_memory_test")
        if ($LASTEXITCODE -ne 0) { $failed = $true }
        & wsl bash -lc ($wslRoot + "/out/target-linux_register_compile_test")
        if ($LASTEXITCODE -ne 0) { $failed = $true }
        & wsl bash -lc ($wslRoot + "/out/target-linux_register_runtime_test")
        if ($LASTEXITCODE -ne 0) { $failed = $true }
        & wsl bash -lc ($wslRoot + "/out/target-linux_trace_runtime_test")
        if ($LASTEXITCODE -ne 0) { $failed = $true }
    }
    if ($IncludeTargetSpecific) {
        & daomai build --strict --release apps\cli\main.tg --path . --target=linux -o out\tigrrev-linux
        if ($LASTEXITCODE -ne 0) {
            $failed = $true
        } elseif ($RunLinuxTarget) {
            $linuxVersion = & wsl.exe -- ($wslRoot + "/out/tigrrev-linux") version
            if ($LASTEXITCODE -ne 0 -or -not ($linuxVersion -match '^engine=')) {
                $failed = $true
            }
        }
        & daomai build --release apps\cli\main.tg --path . --target=android-arm64 -o out\tigrrev-android-arm64
        if ($LASTEXITCODE -ne 0) { $failed = $true }
        & daomai build --release apps\cli\linux_memory.tg --path . --target=linux -o out\tigrrev-memory-linux
        if ($LASTEXITCODE -ne 0) { $failed = $true }
        & daomai build --release apps\cli\android_memory.tg --path . --target=android-arm64 -o out\tigrrev-memory-android-arm64
        if ($LASTEXITCODE -ne 0) { $failed = $true }
        & daomai build --release apps\cli\main.tg --path . --target=android-armv7 -o out\tigrrev-android-armv7
        if ($LASTEXITCODE -ne 0) { $failed = $true }
        & daomai build --release apps\cli\main.tg --path . --target=macos-x64 -o out\tigrrev-macos-x64
        if ($LASTEXITCODE -ne 0) { $failed = $true }
        & daomai build --release apps\cli\main.tg --path . --target=macos-arm64 -o out\tigrrev-macos-arm64
        if ($LASTEXITCODE -ne 0) { $failed = $true }
        & daomai build --strict --target=wasm32 tests\wasm_test.tg --path . -o out\wasm_test
        if ($LASTEXITCODE -ne 0) { $failed = $true }
        & daomai build --strict --target=wasm32 tests\wasm_decompile_test.tg --path . -o out\wasm_decompile_test
        if ($LASTEXITCODE -ne 0) { $failed = $true }
        if (-not $BuildOnly) {
            foreach ($androidTestName in @("android_memory_compile_test.tg", "android_register_compile_test.tg")) {
                $androidTestPath = "tests\" + $androidTestName
                $androidTestOutput = "out\target-armv7-" + [System.IO.Path]::GetFileNameWithoutExtension($androidTestName)
                & daomai build --strict --target=android-armv7 $androidTestPath --path . -o $androidTestOutput
                if ($LASTEXITCODE -ne 0) { $failed = $true }
            }
        }
    }
    if ($failed) {
        exit 1
    }
    if ($BuildOnly) {
        Write-Host "TigrRev build matrix: ok"
    } else {
        Write-Host "TigrRev portable suite: ok"
    }
}
finally {
    Pop-Location
}
