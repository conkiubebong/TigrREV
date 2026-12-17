param(
    [Parameter(Mandatory = $true)][string]$CandidatePath,
    [Parameter(Mandatory = $true)][string]$FunctionName,
    [Parameter(Mandatory = $true)][int]$Arity,
    [Parameter(Mandatory = $true)][string]$ProjectDir,
    [Parameter(Mandatory = $true)][string]$OutputPath,
    [int64]$ExpectedValue = 7
)

$ErrorActionPreference = "Stop"
if ($Arity -ne 0) {
    throw "the runtime ABI smoke currently exercises arity 0; use trace validation for other arities"
}
if ($FunctionName -notmatch '^[A-Za-z_][A-Za-z0-9_]*$') {
    throw "FunctionName must be a C/Tigr identifier"
}
$repoRoot = Split-Path -Parent $PSScriptRoot
Push-Location $repoRoot
try {
    & .\scripts\package-tigr-candidate.ps1 `
        -CandidatePath $CandidatePath `
        -FunctionName $FunctionName `
        -Arity $Arity `
        -ProjectDir $ProjectDir `
        -OutputPath $OutputPath
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    $resolvedOutput = (Resolve-Path -LiteralPath $OutputPath -ErrorAction Stop).Path
    $linuxOutput = (& wsl wslpath -a $resolvedOutput.Replace('\', '/')).Trim()
    if ($LASTEXITCODE -ne 0 -or $linuxOutput -eq "") {
        throw "WSL path conversion failed for $resolvedOutput"
    }
    $harnessFile = Join-Path $repoRoot "scripts\candidate_abi_harness.py"
    $harnessPath = (Resolve-Path -LiteralPath $harnessFile -ErrorAction Stop).Path
    $linuxHarness = (& wsl wslpath -a $harnessPath.Replace('\', '/')).Trim()
    $contract = "tigrrev-i64/1:" + $FunctionName + ":0"
    & wsl python3 $linuxHarness $linuxOutput $FunctionName `
        ([string]$ExpectedValue) $contract
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
} finally {
    Pop-Location
}
