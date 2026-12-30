param(
    [Parameter(Mandatory = $true)]
    [string]$ManifestPath,
    [switch]$RequireAllArchitectures
)

$ErrorActionPreference = "Stop"
$allowed = @("arm32", "arm32-thumb", "arm64", "riscv", "x86-64")
$compareScript = Join-Path $PSScriptRoot "compare-objdump.ps1"
$manifest = (Resolve-Path -LiteralPath $ManifestPath -ErrorAction Stop).Path
$rows = @(Import-Csv -LiteralPath $manifest)
if ($rows.Count -eq 0) {
    throw "acceptance manifest is empty"
}

$seen = @{}
$checked = 0
foreach ($row in $rows) {
    foreach ($column in @("architecture", "input", "sha256",
                          "file_offset", "address", "instruction_count")) {
        if ([string]::IsNullOrWhiteSpace([string]$row.$column)) {
            throw "manifest row is missing $column"
        }
    }
    if ($allowed -notcontains $row.architecture) {
        throw "unsupported manifest architecture: $($row.architecture)"
    }
    $input = (Resolve-Path -LiteralPath $row.input -ErrorAction Stop).Path
    $actualHash = (Get-FileHash -LiteralPath $input -Algorithm SHA256).Hash
    if ($actualHash.ToUpperInvariant() -ne $row.sha256.ToUpperInvariant()) {
        throw "SHA-256 mismatch for $input"
    }
    $fileOffset = [int64]$row.file_offset
    $address = [int64]$row.address
    $count = [int]$row.instruction_count
    if ($fileOffset -lt 0 -or $address -lt 0 -or $count -lt 1 -or $count -gt 65536) {
        throw "invalid bounds for $($row.architecture)"
    }
    $acceptanceLabel = "[acceptance] " + $row.architecture + " " + $input `
        + " offset=" + $fileOffset + " address=" + $address `
        + " count=" + $count
    Write-Host $acceptanceLabel
    & $compareScript -InputPath $input -FileOffset $fileOffset `
        -Address $address -InstructionCount $count `
        -Architecture $row.architecture -StrictCount
    if ($LASTEXITCODE -ne 0) {
        throw "objdump acceptance failed for $($row.architecture)"
    }
    $seen[$row.architecture] = $true
    $checked++
}

if ($RequireAllArchitectures) {
    $missing = @($allowed | Where-Object { -not $seen.ContainsKey($_) })
    if ($missing.Count -gt 0) {
        throw "manifest omitted architectures: " + ($missing -join ", ")
    }
}
Write-Host ("architecture acceptance: ok samples=" + $checked)
