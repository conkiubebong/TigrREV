param(
    [switch]$SkipTests
)

$ErrorActionPreference = "Stop"
$repoRoot = Split-Path -Parent $PSScriptRoot
Push-Location $repoRoot
try {
    if (-not $SkipTests) {
        & (Join-Path $repoRoot "scripts\test.ps1") `
            -IncludeTargetSpecific -RunLinuxTarget
        if ($LASTEXITCODE -ne 0) {
            exit $LASTEXITCODE
        }
    }

    & daomai build --release apps\desktop\main.tg --path . `
        -o out\tigrrev-desktop.exe
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

    $desktopBytes = [System.IO.File]::ReadAllBytes((Join-Path $repoRoot "out\tigrrev-desktop.exe"))
    $desktopAscii = [System.Text.Encoding]::ASCII.GetString($desktopBytes)
    $debugMarkers = @(
        "daomaiui.debug",
        "daomaiui-mcp",
        "ui.inspect_tree",
        "ui.accessibility_tree",
        "/accessibility-tree"
    )
    foreach ($marker in $debugMarkers) {
        if ($desktopAscii.Contains($marker)) {
            throw ("production desktop contains debug marker: " + $marker)
        }
    }
    Write-Host "production DaoMaiUI debug-marker scan: ok"
    & (Join-Path $repoRoot "scripts\test-production-desktop.ps1")
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

    $expected = @(
        "out\tigrrev.exe",
        "out\tigrrev-desktop.exe",
        "out\tigrrev-linux",
        "out\tigrrev-android-arm64",
        "out\tigrrev-android-armv7",
        "out\tigrrev-macos-x64",
        "out\tigrrev-macos-arm64",
        "out\wasm_test",
        "out\wasm_decompile_test"
    )
    $missing = @()
    foreach ($path in $expected) {
        if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
            $missing += $path
        }
    }
    if ($missing.Count -gt 0) {
        throw ("missing release artifacts: " + ($missing -join ", "))
    }
    Write-Host "release target matrix: ok"
    foreach ($path in $expected) {
        $size = (Get-Item -LiteralPath $path).Length
        Write-Host ($path + " bytes=" + $size)
    }
    Write-Host "release outputs are local under out/ and ignored by Git"
}
finally {
    Pop-Location
}
