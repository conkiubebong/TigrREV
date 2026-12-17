param(
    [Parameter(Mandatory = $true)][string]$CandidatePath,
    [Parameter(Mandatory = $true)][string]$FunctionName,
    [Parameter(Mandatory = $true)][int]$Arity,
    [Parameter(Mandatory = $true)][string]$ProjectDir,
    [Parameter(Mandatory = $true)][string]$OutputPath,
    [string]$OriginalTrace = "",
    [string]$RebuiltTrace = "",
    [string]$Target = "linux-x64"
)

$ErrorActionPreference = "Stop"
if (($OriginalTrace -eq "") -ne ($RebuiltTrace -eq "")) {
    throw "OriginalTrace and RebuiltTrace must be supplied together"
}

$repoRoot = Split-Path -Parent $PSScriptRoot
Push-Location $repoRoot
try {
    & .\scripts\package-tigr-candidate.ps1 `
        -CandidatePath $CandidatePath `
        -FunctionName $FunctionName `
        -Arity $Arity `
        -ProjectDir $ProjectDir `
        -OutputPath $OutputPath `
        -Target $Target
    if ($LASTEXITCODE -ne 0) {
        exit $LASTEXITCODE
    }
    if ($OriginalTrace -ne "") {
        if (-not (Test-Path -LiteralPath $OriginalTrace -PathType Leaf)) {
            throw "original trace does not exist: $OriginalTrace"
        }
        if (-not (Test-Path -LiteralPath $RebuiltTrace -PathType Leaf)) {
            throw "rebuilt trace does not exist: $RebuiltTrace"
        }
        & .\out\tigrrev.exe trace-compare $OriginalTrace $RebuiltTrace
        if ($LASTEXITCODE -ne 0) {
            throw "candidate trace comparison failed"
        }
        Write-Host "candidate trace comparison: exact metadata match"
    } else {
        Write-Host "candidate packaged; trace comparison not requested"
    }
}
finally {
    Pop-Location
}
