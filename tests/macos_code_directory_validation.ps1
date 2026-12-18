param([string]$ArtifactDirectory = "out")

$ErrorActionPreference = "Stop"
$repoRoot = Split-Path -Parent $PSScriptRoot
$verifier = Join-Path $repoRoot "scripts\verify-macos-code-directory.ps1"
$root = (Resolve-Path -LiteralPath $ArtifactDirectory).Path

function Read-BigEndianU32([byte[]]$Bytes, [int]$Offset) {
    return ([int]$Bytes[$Offset] -shl 24) -bor ([int]$Bytes[$Offset + 1] -shl 16) -bor
        ([int]$Bytes[$Offset + 2] -shl 8) -bor $Bytes[$Offset + 3]
}

function Assert-Rejected([string]$Path, [string]$Expected) {
    try {
        $null = & $verifier -ArtifactPath $Path
    } catch {
        if ($_.Exception.Message -match $Expected) { return }
        throw
    }
    throw "Verifier accepted a Mach-O mutation expected to fail with $Expected"
}

$work = Join-Path $repoRoot ("work\macos-code-directory-" + [Guid]::NewGuid().ToString("N"))
New-Item -ItemType Directory -Path $work -Force | Out-Null
$clonePath = Join-Path $work "clone.macho"
try {
    foreach ($architecture in "x64", "arm64") {
        $artifact = Join-Path $root "tigrrev-macos-$architecture"
        $report = & $verifier -ArtifactPath $artifact
        if ($report.scheme -cne "adhoc-sha256" -or $report.page_size -ne 4096 -or
                $report.code_slots -le 1 -or $report.signed_bytes -le $report.page_size) {
            throw "Unexpected CodeDirectory report for $artifact"
        }
        $bytes = [IO.File]::ReadAllBytes($artifact)
        $signature = [int]$report.signed_bytes
        $directory = $signature + (Read-BigEndianU32 $bytes ($signature + 16))
        $hashOffset = Read-BigEndianU32 $bytes ($directory + 16)
        $lastHash = $directory + $hashOffset + ([int]$report.code_slots - 1) * 32
        $mutations = @(
            @{ Offset = $signature - 1; Mask = 1; Error = "code page .* hash mismatch" }
            @{ Offset = $lastHash; Mask = 1; Error = "code page .* hash mismatch" }
            @{ Offset = $directory + 4; Mask = 128; Error = "unsupported .* CodeDirectory" }
        )
        foreach ($mutation in $mutations) {
            $clone = [byte[]]$bytes.Clone()
            $clone[$mutation.Offset] = $clone[$mutation.Offset] -bxor $mutation.Mask
            [IO.File]::WriteAllBytes($clonePath, $clone)
            Assert-Rejected $clonePath $mutation.Error
        }
    }
}
finally {
    if (Test-Path -LiteralPath $clonePath) { Remove-Item -LiteralPath $clonePath }
    Remove-Item -LiteralPath $work
}

Write-Host "macOS CodeDirectory validation: two release artifacts accepted, six corrupt clones rejected"
