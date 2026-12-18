param(
    [Parameter(Mandatory = $true)][string]$CandidatePath,
    [Parameter(Mandatory = $true)][string]$FunctionName,
    [Parameter(Mandatory = $true)][int]$Arity,
    [Parameter(Mandatory = $true)][string]$ProjectDir,
    [Parameter(Mandatory = $true)][string]$OutputPath,
    [string]$OriginalTrace = "",
    [string]$RebuiltTrace = "",
    [string]$OriginalBinary = "",
    [string]$Target = "linux-x64",
    [string]$AbiArguments = "",
    [int64]$ExpectedValue = 7,
    [switch]$RunAbiSmoke,
    [switch]$RequireTrace,
    [switch]$RequireElfLinkage
)

$ErrorActionPreference = "Stop"
if (($OriginalTrace -eq "") -ne ($RebuiltTrace -eq "")) {
    throw "OriginalTrace and RebuiltTrace must be supplied together"
}
if ($RequireTrace -and $OriginalTrace -eq "") {
    throw "RequireTrace needs both OriginalTrace and RebuiltTrace"
}
if ($OriginalBinary -ne "" -and $OriginalTrace -eq "") {
    throw "OriginalBinary needs both OriginalTrace and RebuiltTrace"
}
if ($RequireElfLinkage -and $OriginalBinary -eq "") {
    throw "RequireElfLinkage needs OriginalBinary and both traces"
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
    if (-not (Test-Path -LiteralPath $OutputPath -PathType Leaf)) {
        throw "candidate artifact was not produced: $OutputPath"
    }
    $artifactHash = (Get-FileHash -LiteralPath $OutputPath -Algorithm SHA256).Hash
    $inspectOutput = & .\out\tigrrev.exe inspect $OutputPath 2>&1
    $inspectExit = $LASTEXITCODE
    if ($inspectExit -ne 0) {
        throw "candidate artifact inspection failed: $OutputPath"
    }
    $inspectOutput | ForEach-Object { Write-Host $_ }
    if (-not ($inspectOutput -match '^format=ELF$')) {
        throw "candidate artifact is not an ELF shared-library image: $OutputPath"
    }
    $artifactManifest = $OutputPath + ".manifest.txt"
    @(
        "artifact=$OutputPath",
        "sha256=$artifactHash",
        "target=$Target",
        "inspect_exit=$inspectExit"
    ) | Set-Content -LiteralPath $artifactManifest -Encoding utf8
    Write-Host ("artifact_sha256=" + $artifactHash)
    Write-Host ("artifact_manifest=" + $artifactManifest)
    if ($RunAbiSmoke) {
        & .\scripts\test-tigr-candidate-abi.ps1 `
            -CandidatePath $CandidatePath `
            -FunctionName $FunctionName `
            -Arity $Arity `
            -ProjectDir $ProjectDir `
            -OutputPath $OutputPath `
            -Arguments $AbiArguments `
            -ExpectedValue $ExpectedValue
        if ($LASTEXITCODE -ne 0) {
            throw "candidate ABI smoke failed"
        }
        Write-Host "candidate ABI smoke: ok"
    }
    if ($OriginalBinary -ne "") {
        if (-not (Test-Path -LiteralPath $OriginalBinary -PathType Leaf)) {
            throw "original binary does not exist: $OriginalBinary"
        }
        $validationArgs = @($OriginalBinary, $OutputPath, $OriginalTrace, $RebuiltTrace)
        if ($RequireElfLinkage) { $validationArgs += "--require-elf-linkage" }
        & .\out\tigrrev.exe validate-reconstruction @validationArgs
        if ($LASTEXITCODE -ne 0) {
            throw "full reconstruction validation failed"
        }
        Write-Host "full reconstruction validation: exact metadata gate passed"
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
        if ($RequireTrace) {
            throw "trace comparison was required but no traces were supplied"
        }
        Write-Host "candidate packaged; trace comparison not requested"
    }
}
finally {
    Pop-Location
}
