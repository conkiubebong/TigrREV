param(
    [switch]$SkipTests,
    [switch]$RunWasmTarget,
    [string]$AndroidDeviceSerial,
    [string]$Adb = "adb"
)

$ErrorActionPreference = "Stop"
$repoRoot = Split-Path -Parent $PSScriptRoot
Push-Location $repoRoot
try {
    $commit = & git rev-parse HEAD
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    $sourceStatus = @(& git status --porcelain)
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    $toolchain = & daomai --version
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    if ($RunWasmTarget) {
        $node = Get-Command node -CommandType Application
    }

    & (Join-Path $repoRoot "scripts\test.ps1") `
        -IncludeTargetSpecific -RunLinuxTarget -BuildOnly:$SkipTests
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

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

    $artifacts = @(& (Join-Path $PSScriptRoot "verify-release-artifacts.ps1") -ArtifactDirectory out)
    $runtimeSmoke = @("windows-x64 cli version", "windows-x64 desktop startup", "linux-x64 cli version via WSL")
    if ($RunWasmTarget) {
        & $node.Source (Join-Path $PSScriptRoot "test-release-wasm.mjs") out
        if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
        $nodeVersion = & $node.Source --version
        if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
        $runtimeSmoke += "wasm32 decoder and decompiler tests via Node.js $nodeVersion"
    }
    if ($AndroidDeviceSerial) {
        $androidSmoke = @(& (Join-Path $PSScriptRoot "test-release-android.ps1") `
            -DeviceSerial $AndroidDeviceSerial -ArtifactDirectory out -Adb $Adb)
        $androidSmoke | ForEach-Object { Write-Host $_ }
        $runtimeSmoke += $androidSmoke
    }
    $builtCommit = & git rev-parse HEAD
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    $builtStatus = @(& git status --porcelain)
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    if ($commit -cne $builtCommit -or ($sourceStatus -join "`n") -cne ($builtStatus -join "`n")) {
        throw "Source checkout changed during the release gate"
    }

    $manifest = [ordered]@{
        schema = 1
        source_commit = $commit
        source_tree_clean = $sourceStatus.Count -eq 0
        toolchain = $toolchain
        checked_at_utc = [DateTime]::UtcNow.ToString("o")
        full_test_suite = -not $SkipTests
        runtime_smoke = $runtimeSmoke
        artifacts = $artifacts
    }
    $manifest | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath out\release-manifest.json -Encoding UTF8
    Write-Host "release target matrix: ok"
    foreach ($artifact in $artifacts) {
        Write-Host "$($artifact.file) target=$($artifact.target) sha256=$($artifact.sha256)"
    }
    Write-Host "release outputs are local under out/ and ignored by Git"
}
finally {
    Pop-Location
}
