param(
    [Parameter(Mandatory = $true)][string]$InputPath,
    [Parameter(Mandatory = $true)][ValidateRange(1, 4294967295)][int64]$CodeOffset,
    [Parameter(Mandatory = $true)][string]$ProjectDir,
    [Parameter(Mandatory = $true)][string]$OutputPath,
    [string]$DexMember = ""
)

$ErrorActionPreference = "Stop"
$repoRoot = Split-Path -Parent $PSScriptRoot
$resolvedInput = (Resolve-Path -LiteralPath $InputPath).Path
if ($DexMember -eq "") {
    $stream = [IO.File]::OpenRead($resolvedInput)
    try {
        if ($stream.ReadByte() -ne 0x64 -or $stream.ReadByte() -ne 0x65 -or
                $stream.ReadByte() -ne 0x78 -or $stream.ReadByte() -ne 0x0A) {
            throw "InputPath must be a DEX file when DexMember is omitted"
        }
    } finally {
        $stream.Dispose()
    }
}

function Resolve-PackageOutput([string]$Path) {
    $fullPath = [IO.Path]::GetFullPath((Join-Path $repoRoot $Path))
    $repoPrefix = $repoRoot.TrimEnd('\', '/') + [IO.Path]::DirectorySeparatorChar
    if (-not $fullPath.StartsWith($repoPrefix, [StringComparison]::OrdinalIgnoreCase) -or
            $fullPath.Substring($repoPrefix.Length) -notmatch '^(work|analysis|artifacts|fixtures-local)[\\/]') {
        throw "Output must be under an ignored local work directory: $Path"
    }
    return $fullPath.Substring($repoPrefix.Length)
}

$project = Resolve-PackageOutput $ProjectDir
$output = Resolve-PackageOutput $OutputPath
if (-not $output.EndsWith(".so", [StringComparison]::Ordinal)) {
    throw "OutputPath must name a Linux .so artifact"
}
foreach ($relativePath in @($output, "$output.abi-manifest.txt", "$output.dex-origin.txt",
        "$project/candidate.tg", "$project/port.tg", "$project/bridge.tg", "$project/tigr.toml")) {
    $destination = [IO.Path]::GetFullPath((Join-Path $repoRoot $relativePath))
    if ([string]::Equals($destination, $resolvedInput, [StringComparison]::OrdinalIgnoreCase)) {
        throw "The input must be separate from all packaging outputs"
    }
}

Push-Location $repoRoot
try {
    $inputDigest = (Get-FileHash -LiteralPath $resolvedInput -Algorithm SHA256).Hash.ToLowerInvariant()
    New-Item -ItemType Directory -Force -Path $project, (Split-Path -Parent $output) | Out-Null
    $candidate = Join-Path $project "candidate.tg"
    if ($DexMember -eq "") {
        $report = @(& .\out\tigrrev.exe export-tigr $resolvedInput $CodeOffset $candidate)
    } else {
        $report = @(& .\out\tigrrev-apk.exe export-dex-tigr $resolvedInput $DexMember $CodeOffset $candidate)
    }
    $exportExit = $LASTEXITCODE
    $report | Write-Host
    if ($exportExit -ne 0) { exit $exportExit }

    $entry = @($report -cmatch '^dex_export function=[A-Za-z_][A-Za-z0-9_]* arity=\d+ code_off=\d+$')
    if ($entry.Count -ne 1 -or
            $entry[0] -cnotmatch '^dex_export function=([A-Za-z_][A-Za-z0-9_]*) arity=(\d+) code_off=(\d+)$') {
        throw "Expected one validated Dalvik function export"
    }
    $functionName = $Matches[1]
    $arity = [int]$Matches[2]
    if ([int64]$Matches[3] -ne $CodeOffset -or $arity -gt 4) {
        throw "The Linux candidate ABI accepts zero to four arguments at the requested DEX code offset"
    }
    $prototypeRow = @($report -cmatch '^dex_prototype=\([BCSIJ]*\)[BCSIJ]$')
    if ($prototypeRow.Count -ne 1) {
        throw "Expected an exact Dalvik integral prototype"
    }
    $prototype = $prototypeRow[0].Substring("dex_prototype=".Length)
    if ($prototype.Length - 3 -ne $arity) {
        throw "The exported Dalvik prototype does not match the C ABI arity"
    }
    $memberDigest = $inputDigest
    if ($DexMember -ne "") {
        $header = @($report -cmatch '^apk_member=[^ ]+ member_sha256=[a-f0-9]{64}$')
        if ($header.Count -ne 1 -or
                $header[0] -cnotmatch '^apk_member=([^ ]+) member_sha256=([a-f0-9]{64})$' -or $Matches[1] -cne $DexMember) {
            throw "APK member provenance is missing or inconsistent"
        }
        $memberDigest = $Matches[2]
    }
    if ((Get-FileHash -LiteralPath $resolvedInput -Algorithm SHA256).Hash.ToLowerInvariant() -cne $inputDigest) {
        throw "Input changed during DEX export"
    }

    $packaging = @{
        CandidatePath = $candidate
        FunctionName = $functionName
        Arity = $arity
        ProjectDir = $project
        OutputPath = $output
        Target = "linux-x64"
    }
    & .\scripts\package-tigr-candidate.ps1 @packaging
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    $candidateDigest = (Get-FileHash -LiteralPath $candidate -Algorithm SHA256).Hash.ToLowerInvariant()
    $artifactDigest = (Get-FileHash -LiteralPath $output -Algorithm SHA256).Hash.ToLowerInvariant()
    @(
        "schema=tigrrev-dex-library/1",
        "input=$resolvedInput",
        "input_sha256=$inputDigest",
        "dex_member=$DexMember",
        "dex_sha256=$memberDigest",
        "code_off=$CodeOffset",
        "function=$functionName",
        "arity=$arity",
        "dex_prototype=$prototype",
        "contract=tigrrev-i64/1:$($functionName):$arity",
        "target=linux-x64",
        "candidate_sha256=$candidateDigest",
        "artifact_sha256=$artifactDigest"
    ) | Set-Content -LiteralPath "$output.dex-origin.txt" -Encoding utf8
    Write-Host "dex_origin=$output.dex-origin.txt"
    Write-Host "verification=static-elf-and-symbols"
}
finally {
    Pop-Location
}
