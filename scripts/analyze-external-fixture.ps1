param(
    [Parameter(Mandatory = $true)]
    [string]$InputPath,
    [string]$Symbol = "JNI_OnLoad",
    [switch]$SkipBuild
)

$repoRoot = Split-Path -Parent $PSScriptRoot
$resolvedInput = (Resolve-Path -LiteralPath $InputPath -ErrorAction Stop).Path
$workRoot = Join-Path $repoRoot "work\external"
New-Item -ItemType Directory -Force -Path $workRoot | Out-Null

$safeSymbol = $Symbol -replace '[^A-Za-z0-9_.-]', '_'
$sourcePath = Join-Path $workRoot ($safeSymbol + ".tg")
$binaryPath = Join-Path $workRoot ($safeSymbol + ".exe")
$hash = (Get-FileHash -LiteralPath $resolvedInput -Algorithm SHA256).Hash

Push-Location $repoRoot
try {
    Write-Host ("input=" + $resolvedInput)
    Write-Host ("sha256=" + $hash)
    Write-Host ("symbol=" + $Symbol)
    & (Join-Path $repoRoot "out\tigrrev.exe") decompile-name `
        $resolvedInput $Symbol $sourcePath
    if ($LASTEXITCODE -ne 0) {
        exit $LASTEXITCODE
    }
    Write-Host ("source=" + $sourcePath)

    if (-not $SkipBuild) {
        & daomai build --strict $sourcePath --path $repoRoot -o $binaryPath
        if ($LASTEXITCODE -ne 0) {
            exit $LASTEXITCODE
        }
        Write-Host ("candidate=" + $binaryPath)
    }
    Write-Host "external fixture workflow: ok"
}
finally {
    Pop-Location
}
