param(
    [Parameter(Mandatory = $true)]
    [string]$InputPath,
    [Parameter(Mandatory = $true)]
    [int]$StartOffset,
    [Parameter(Mandatory = $true)]
    [int]$EndOffset,
    [int]$Step = 50000,
    [int]$InstructionCount = 8,
    [int64]$AddressBias = 0,
    [ValidateSet("arm32", "arm32-thumb", "arm64", "riscv", "x86-64")]
    [string]$Architecture = "arm64",
    [switch]$StopOnMismatch
)

$ErrorActionPreference = "Stop"

if (-not (Test-Path -LiteralPath $InputPath -PathType Leaf)) {
    throw "input fixture does not exist: $InputPath"
}
if ($StartOffset -lt 0 -or $EndOffset -lt $StartOffset) {
    throw "invalid offset range"
}
if ($Step -le 0 -or $InstructionCount -le 0) {
    throw "step and instruction count must be positive"
}

$compareScript = Join-Path $PSScriptRoot "compare-objdump.ps1"
$sampleCount = 0
$failureCount = 0

for ($offset = $StartOffset; $offset -lt $EndOffset; $offset += $Step) {
    $sampleCount += 1
    try {
        & $compareScript -InputPath $InputPath -FileOffset $offset `
            -Address ($offset + $AddressBias) -InstructionCount $InstructionCount `
            -Architecture $Architecture *> $null
        if ($LASTEXITCODE -ne 0) {
            throw "comparison exited with code $LASTEXITCODE"
        }
    } catch {
        $failureCount += 1
        Write-Host ("offset=" + $offset + " mismatch: " `
            + $_.Exception.Message)
        if ($StopOnMismatch) {
            break
        }
    }
}

Write-Host ("sampled=" + $sampleCount + " mismatches=" + $failureCount)
if ($failureCount -gt 0) {
    exit 1
}
Write-Host "objdump sampling: all matched"
