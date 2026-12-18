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

$header = @(& wsl.exe env LC_ALL=C readelf -W -h $wslArtifact 2>&1)
if ($LASTEXITCODE -ne 0) { throw "readelf -h failed for $resolvedArtifact`n$($header -join "`n")" }
$headerText = $header -join "`n"
if ($headerText -cnotmatch '(?m)^\s*Type:[ \t]+DYN\b') {
    throw "artifact is not ET_DYN: $resolvedArtifact"
}

$expectedMachine = switch ($Target) {
    "linux-x64" { "Advanced Micro Devices X86-64" }
    "android-arm64" { "AArch64" }
    "android-armv7" { "ARM" }
}
$expectedClass = if ($Target -eq "android-armv7") { "ELF32" } else { "ELF64" }
if ($headerText -cnotmatch "(?m)^\s*Machine:[ \t]+$([regex]::Escape($expectedMachine))[ \t\r]*$" -or
        $headerText -cnotmatch "(?m)^\s*Class:[ \t]+$expectedClass[ \t\r]*$" -or
        $headerText -cnotmatch '(?m)^\s*Data:.*little endian') {
    throw "ELF ABI mismatch for $Target; expected little-endian $expectedClass $expectedMachine"
}

$segments = @(& wsl.exe env LC_ALL=C readelf -W -l $wslArtifact 2>&1)
if ($LASTEXITCODE -ne 0) { throw "readelf -l failed for $resolvedArtifact`n$($segments -join "`n")" }
$segmentText = $segments -join "`n"
if ($segmentText -cnotmatch '(?m)^[ \t]+LOAD[ \t]+0x' -or
        $segmentText -cnotmatch '(?m)^[ \t]+DYNAMIC[ \t]+0x') {
    throw "shared-library artifact requires PT_LOAD and PT_DYNAMIC: $resolvedArtifact"
}

$dynamic = @(& wsl.exe env LC_ALL=C readelf -W -d $wslArtifact 2>&1)
if ($LASTEXITCODE -ne 0) { throw "readelf -d failed for $resolvedArtifact`n$($dynamic -join "`n")" }
if (($dynamic -join "`n") -cmatch '(?m)^[ \t]*0x[0-9a-f]+[ \t]+\(FLAGS_1\)[ \t]+Flags:[^\r\n]*\bPIE\b') {
    throw "artifact is an ELF PIE executable (DF_1_PIE): $resolvedArtifact"
}
$exports = @(& wsl.exe env LC_ALL=C nm -D --defined-only --format=posix $wslArtifact 2>&1)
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
    if ($exportText -cnotmatch "(?m)^$escaped[ \t]") {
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
