param(
    [Parameter(Mandatory = $true)][string]$CandidatePath,
    [Parameter(Mandatory = $true)][string]$FunctionName,
    [Parameter(Mandatory = $true)][int]$Arity,
    [Parameter(Mandatory = $true)][string]$ProjectDir,
    [Parameter(Mandatory = $true)][string]$OutputPath,
    [string]$Target = "linux-x64"
)

$repoRoot = Split-Path -Parent $PSScriptRoot
Push-Location $repoRoot
try {
    if (-not (Test-Path -LiteralPath $CandidatePath -PathType Leaf)) {
        throw "candidate source does not exist: $CandidatePath"
    }
    if ($ProjectDir -notmatch '^(\.?[\\/])?(work|analysis|artifacts|fixtures-local)([\\/]|$)') {
        throw "ProjectDir must be under ignored local work paths"
    }
    if (-not (Test-Path -LiteralPath $ProjectDir)) {
        New-Item -ItemType Directory -Force -Path $ProjectDir | Out-Null
    }
    & .\out\tigrrev.exe package-candidate $CandidatePath $FunctionName $Arity $ProjectDir
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    & daomai build --manifest-path (Join-Path $ProjectDir "tigr.toml") --lib=runtime_candidate --release --target=$Target -o $OutputPath
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    Write-Host ("packaged=" + $OutputPath + " target=" + $Target)
}
finally {
    Pop-Location
}
