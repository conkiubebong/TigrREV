$ErrorActionPreference = "Stop"
$benchmark = Join-Path $PSScriptRoot "..\scripts\benchmark.ps1"

function Assert-InvalidAnalysisLimit([string]$value) {
    $previousPreference = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    $output = & powershell -NoProfile -ExecutionPolicy Bypass -File $benchmark `
        -InputPath "work\benchmark-input-is-not-read.bin" `
        -AnalysisLimit $value 2>&1 | Out-String
    $ErrorActionPreference = $previousPreference
    if ($LASTEXITCODE -eq 0) {
        throw "benchmark accepted invalid AnalysisLimit=$value"
    }
    if ($output -notmatch "AnalysisLimit must be between 0 and 67108864 bytes") {
        throw "benchmark rejected AnalysisLimit=$value for an unexpected reason: $output"
    }
}

Assert-InvalidAnalysisLimit "-1"
Assert-InvalidAnalysisLimit "67108865"
Write-Host "benchmark validation tests: ok"
