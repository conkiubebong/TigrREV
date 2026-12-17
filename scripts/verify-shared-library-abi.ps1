param(
    [Parameter(Mandatory = $true)][string]$ArtifactPath,
    [ValidateSet("linux-x64", "android-arm64", "android-armv7")]
    [string]$Target = "linux-x64",
    [string[]]$ExpectedExport = @(),
    [string]$ManifestPath = ""
)

$ErrorActionPreference = "Stop"
$repoRoot = Split-Path -Parent $PSScriptRoot

function Test-LocalArtifactPath([string]$Path) {
    return $Path -match '^(.?[\\/])?(work|analysis|artifacts|fixtures-local)([\\/]|$)'
}

if (-not (Test-LocalArtifactPath $ArtifactPath)) {
    throw "ArtifactPath must be under ignored local work paths"
}
if (-not (Test-Path -LiteralPath $ArtifactPath -PathType Leaf)) {
    throw "shared-library artifact does not exist: $ArtifactPath"
}
$resolvedArtifact = (Resolve-Path -LiteralPath $ArtifactPath).Path
$artifactInfo = Get-Item -LiteralPath $resolvedArtifact
if ($artifactInfo.Length -le 0) {
    throw "shared-library artifact is empty: $resolvedArtifact"
}

$wslArtifact = (& wsl.exe wslpath -a $resolvedArtifact.Replace('\', '/')).Trim()
if ($LASTEXITCODE -ne 0 -or $wslArtifact -eq "") {
    throw "cannot convert artifact path for WSL: $resolvedArtifact"
}

$header = @(& wsl.exe readelf -h $wslArtifact 2>&1)
if ($LASTEXITCODE -ne 0) { throw "readelf -h failed for $resolvedArtifact`n$($header -join "`n")" }
$headerText = $header -join "`n"
if ($headerText -notmatch 'Type:\s+DYN') {
    throw "artifact is not ET_DYN: $resolvedArtifact"
}

$expectedMachine = switch ($Target) {
    "linux-x64" { "Advanced Micro Devices X86-64" }
    "android-arm64" { "AArch64" }
    "android-armv7" { "ARM" }
}
if ($headerText -notmatch [regex]::Escape($expectedMachine)) {
    throw "machine mismatch for $Target; expected $expectedMachine"
}

$dynamic = @(& wsl.exe readelf -d $wslArtifact 2>&1)
if ($LASTEXITCODE -ne 0) { throw "readelf -d failed for $resolvedArtifact`n$($dynamic -join "`n")" }
$exports = @(& wsl.exe nm -D --defined-only $wslArtifact 2>&1)
if ($LASTEXITCODE -ne 0) { throw "nm -D failed for $resolvedArtifact`n$($exports -join "`n")" }
$exportText = $exports -join "`n"
$normalizedExports = @()
foreach ($rawName in $ExpectedExport) {
    foreach ($splitName in ($rawName -split ',')) {
        if ($splitName.Trim() -ne "") { $normalizedExports += $splitName.Trim() }
    }
}
foreach ($name in $normalizedExports) {
    $escaped = [regex]::Escape($name)
    if ($exportText -notmatch "(?m)\b$escaped$") {
        throw "required export is missing: $name"
    }
}

$hash = (Get-FileHash -LiteralPath $resolvedArtifact -Algorithm SHA256).Hash
$manifest = if ($ManifestPath -eq "") {
    $resolvedArtifact + ".abi-manifest.txt"
} else {
    if (-not (Test-LocalArtifactPath $ManifestPath)) {
        throw "ManifestPath must be under ignored local work paths"
    }
    [System.IO.Path]::GetFullPath((Join-Path $repoRoot $ManifestPath))
}
New-Item -ItemType Directory -Force -Path (Split-Path -Parent $manifest) | Out-Null
@(
    "schema=tigrrev-shared-library-abi/1",
    "artifact=$resolvedArtifact",
    "sha256=$hash",
    "target=$Target",
    "elf_type=ET_DYN",
    "machine=$expectedMachine",
    "expected_exports=$($normalizedExports -join ',')",
    "dynamic_entries=$($dynamic.Count)",
    "verification=static-host-only"
) | Set-Content -LiteralPath $manifest -Encoding utf8

Write-Host ("artifact=" + $resolvedArtifact)
Write-Host ("sha256=" + $hash)
Write-Host ("target=" + $Target)
Write-Host "elf_type=ET_DYN"
Write-Host ("machine=" + $expectedMachine)
Write-Host ("exports=" + ($normalizedExports -join ","))
Write-Host "shared-library ABI verification: ok"
Write-Host ("manifest=" + $manifest)
