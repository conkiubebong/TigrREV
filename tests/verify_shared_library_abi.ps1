param(
    [Parameter(Mandatory = $true)][string]$ArtifactPath
)

$ErrorActionPreference = "Stop"
$repoRoot = Split-Path -Parent $PSScriptRoot
Push-Location $repoRoot
try {
    & .\scripts\verify-shared-library-abi.ps1 `
        -ArtifactPath $ArtifactPath `
        -Target linux-x64
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    Write-Host "shared-library ABI verifier test: ok"
} finally {
    Pop-Location
}
