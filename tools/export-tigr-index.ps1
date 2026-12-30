param(
    [Parameter(Mandatory = $true)]
    [string]$InputPath,
    [Parameter(Mandatory = $true)]
    [string]$OutputIndex,
    [int]$MaxFunctions = 256,
    [long]$MaxBytes = 0
)

$ErrorActionPreference = "Stop"
$repoRoot = Split-Path -Parent $PSScriptRoot
$cli = Join-Path $repoRoot "out\tigrrev.exe"
$resolvedInput = (Resolve-Path -LiteralPath $InputPath -ErrorAction Stop).Path
$hash = (Get-FileHash -LiteralPath $resolvedInput -Algorithm SHA256).Hash

$arguments = @("export-tigr-index", $resolvedInput, $OutputIndex,
               [string]$MaxFunctions)
if ($MaxBytes -gt 0) {
    $arguments += [string]$MaxBytes
}
$output = & $cli @arguments 2>&1
$exitCode = $LASTEXITCODE
$output | ForEach-Object { Write-Host $_ }
if ($exitCode -ne 0) {
    exit $exitCode
}

if (-not (Test-Path -LiteralPath $OutputIndex)) {
    throw "export completed without manifest: $OutputIndex"
}
$manifest = Get-Content -LiteralPath $OutputIndex -Raw
if ($manifest -notmatch "(?m)^input_sha256=") {
    Set-Content -LiteralPath $OutputIndex -Value (
        "input_sha256=" + $hash + "`r`n" + $manifest) -NoNewline
}
Write-Host ("input_sha256=" + $hash)
