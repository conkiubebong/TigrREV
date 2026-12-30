param(
    [Parameter(Mandatory = $true)][string]$CandidatePath,
    [Parameter(Mandatory = $true)][string]$FunctionName,
    [Parameter(Mandatory = $true)][int]$Arity,
    [Parameter(Mandatory = $true)][string]$ProjectDir,
    [Parameter(Mandatory = $true)][string]$OutputPath,
    [string]$Arguments = "",
    [int64]$ExpectedValue = 7
)

$ErrorActionPreference = "Stop"
if ($FunctionName -notmatch '^[A-Za-z_][A-Za-z0-9_]*$') {
    throw "FunctionName must be a C/Tigr identifier"
}
$argumentValues = @()
if ($Arguments -ne "") { $argumentValues = @($Arguments -split ",") }
if ($argumentValues.Count -ne $Arity) {
    throw "Arguments must contain exactly $Arity comma-separated integer values"
}
$repoRoot = Split-Path -Parent $PSScriptRoot
Push-Location $repoRoot
try {
    & .\tools\package-tigr-candidate.ps1 `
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
    $linuxRoot = (& wsl wslpath -a $repoRoot.Replace('\', '/')).Trim()
    if ($LASTEXITCODE -ne 0 -or $linuxRoot -eq "") {
        throw "WSL path conversion failed for $repoRoot"
    }
    # Build the pure-Tigr ABI harness (native, FFI) once for this gate run.
    $harnessBin = "/tmp/tigrrev-abi-" + [guid]::NewGuid().ToString("N").Substring(0, 12)
    & wsl bash -lc "cd '$linuxRoot' && daomai build tools/candidate_abi_harness.tg --path modules/tigr_process --path modules/tigr_posix -o '$harnessBin'"
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    $contract = "tigrrev-i64/1:" + $FunctionName + ":" + $Arity
    $harnessArguments = if ($Arguments -eq "") { "-" } else { $Arguments }
    & wsl $harnessBin $linuxOutput $FunctionName `
        ([string]$ExpectedValue) $contract ([string]$Arity) $harnessArguments
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
} finally {
    Pop-Location
}
