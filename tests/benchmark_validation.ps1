$ErrorActionPreference = "Stop"
$benchmark = Join-Path $PSScriptRoot "..\scripts\benchmark.ps1"

function Assert-InvalidBenchmarkOption([string[]]$arguments, [string]$message) {
    $previousPreference = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    $output = & powershell -NoProfile -ExecutionPolicy Bypass -File $benchmark `
        -InputPath "work\benchmark-input-is-not-read.bin" `
        @arguments 2>&1 | Out-String
    $ErrorActionPreference = $previousPreference
    if ($LASTEXITCODE -eq 0) {
        throw "benchmark accepted invalid arguments $arguments"
    }
    if ($output -notmatch [regex]::Escape($message)) {
        throw "benchmark rejected arguments $arguments for an unexpected reason: $output"
    }
}

Assert-InvalidBenchmarkOption @("-AnalysisLimit", "-1") "AnalysisLimit must be between 0 and 67108864 bytes"
Assert-InvalidBenchmarkOption @("-AnalysisLimit", "67108865") "AnalysisLimit must be between 0 and 67108864 bytes"
Assert-InvalidBenchmarkOption @("-FunctionAddress", "-2") "FunctionAddress must be nonnegative"
Assert-InvalidBenchmarkOption @("-DisasmOffset", "0") "DisasmOffset and DisasmCount must be paired"
Assert-InvalidBenchmarkOption @("-DisasmOffset", "0", "-DisasmCount", "4097") "DisasmOffset and DisasmCount must be paired"
Assert-InvalidBenchmarkOption @("-EngineByteCount", "20") "EngineByteCount requires FunctionAddress"
Assert-InvalidBenchmarkOption @("-FunctionAddress", "0", "-EngineByteCount", "4097") "EngineByteCount requires FunctionAddress"
Write-Host "benchmark validation tests: ok"
