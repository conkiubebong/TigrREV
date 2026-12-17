param(
    [Parameter(Mandatory = $true)][string]$ManifestPath,
    [switch]$RequireObjdump,
    [switch]$RequireDispatch
)

$ErrorActionPreference = "Stop"
$manifest = (Resolve-Path -LiteralPath $ManifestPath -ErrorAction Stop).Path
$values = @{}
foreach ($line in (Get-Content -LiteralPath $manifest)) {
    if ($line -notmatch '^([^=]+)=(.*)$') { continue }
    $values[$matches[1]] = $matches[2]
}
foreach ($key in @("input", "sha256", "source", "candidate",
                   "decompile_exit", "build_exit",
                   "candidate_complete", "candidate_warning_count")) {
    if (-not $values.ContainsKey($key) -or [string]::IsNullOrWhiteSpace($values[$key])) {
        throw "manifest missing $key"
    }
}
$inputPath = (Resolve-Path -LiteralPath $values["input"] -ErrorAction Stop).Path
$expectedHash = ([string]($values["sha256"])).ToUpperInvariant()
$actualHash = (Get-FileHash -LiteralPath $inputPath -Algorithm SHA256).Hash
if ($actualHash.ToUpperInvariant() -ne $expectedHash) {
    throw "input SHA-256 mismatch"
}
$decompileExit = [string]($values["decompile_exit"])
$buildExit = [string]($values["build_exit"])
$complete = ([string]($values["candidate_complete"])).ToLowerInvariant()
$warningCount = [string]($values["candidate_warning_count"])
if ($decompileExit -ne "0" -or $buildExit -ne "0") {
    throw "decompile/build gate failed"
}
if ($complete -notmatch '^(true|false)$') {
    throw "candidate completeness is not explicit"
}
if ($warningCount -notmatch '^[0-9]+$') {
    throw "candidate warning count is invalid"
}
if (-not (Test-Path -LiteralPath $values["source"] -PathType Leaf)) {
    throw "candidate source is missing"
}
if (-not (Test-Path -LiteralPath $values["candidate"] -PathType Leaf)) {
    throw "candidate artifact is missing"
}
if ($RequireObjdump -and $values["objdump_exit"] -ne "0") {
    throw "objdump acceptance gate failed or is missing"
}
if ($RequireDispatch -and $values["dispatch_exit"] -ne "0") {
    throw "dispatch evidence gate failed or is missing"
}
$summary = "external fixture manifest: ok complete=" + $complete + " warnings=" + $warningCount
Write-Host $summary
