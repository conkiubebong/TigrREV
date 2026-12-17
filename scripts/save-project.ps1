param(
    [Parameter(Mandatory = $true)]
    [string]$InputPath,
    [Parameter(Mandatory = $true)]
    [string]$ProjectPath,
    [Parameter(Mandatory = $true)]
    [int64]$Address,
    [Parameter(Mandatory = $true)]
    [string]$Name,
    [string]$Section = "",
    [int]$MaxBytes = 0
)

$ErrorActionPreference = "Stop"
$repoRoot = Split-Path -Parent $PSScriptRoot
$resolvedInput = (Resolve-Path -LiteralPath $InputPath -ErrorAction Stop).Path
$hash = (Get-FileHash -LiteralPath $resolvedInput -Algorithm SHA256).Hash
$arguments = @(
    "project-save", $resolvedInput, $ProjectPath, $Address, $Name,
    $Section, $MaxBytes, $hash)

Push-Location $repoRoot
try {
    & (Join-Path $repoRoot "out\tigrrev.exe") @arguments
    if ($LASTEXITCODE -ne 0) {
        exit $LASTEXITCODE
    }
    Write-Host ("sha256=" + $hash)
    Write-Host "project manifest contains metadata only"
}
finally {
    Pop-Location
}
