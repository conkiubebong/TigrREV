$ErrorActionPreference = "Stop"
$repoRoot = Split-Path -Parent $PSScriptRoot
Push-Location $repoRoot
try {
    if (-not (Test-Path -LiteralPath "out\tigrrev-desktop.exe" -PathType Leaf)) {
        & daomai build --release apps\desktop\main.tg --path . -o out\tigrrev-desktop.exe
        if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    }
    $process = Start-Process -FilePath (Join-Path $repoRoot "out\tigrrev-desktop.exe") -PassThru -WindowStyle Hidden
    try {
        Start-Sleep -Milliseconds 1000
        if ($process.HasExited) {
            throw "production desktop exited during startup with code $($process.ExitCode)"
        }
        Write-Host "production desktop startup smoke: ok"
    } finally {
        if (-not $process.HasExited) { Stop-Process -Id $process.Id -Force }
    }
} finally {
    Pop-Location
}
