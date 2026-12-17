$ErrorActionPreference = "Stop"

$repoRoot = Split-Path -Parent $PSScriptRoot
$cli = Join-Path $repoRoot "out\tigrrev.exe"
$outputDir = Join-Path $repoRoot "work\export-index-validation"
New-Item -ItemType Directory -Force $outputDir | Out-Null

$invalidOutput = Join-Path $outputDir "invalid.txt"
$invalid = & $cli export-tigr-index "missing-input.bin" $invalidOutput 1 -1 2>&1 |
    Out-String
if ($LASTEXITCODE -eq 0 -or $invalid -notmatch "max bytes must be an integer") {
    throw "export-tigr-index accepted invalid MAX_BYTES"
}

$index = Join-Path $outputDir "index.txt"
$output = & $cli export-tigr-index $cli $index 2 4096 2>&1 | Out-String
if ($LASTEXITCODE -ne 0) {
    throw "bounded export failed: $output"
}
$manifest = Get-Content -LiteralPath $index -Raw
if ($manifest -notmatch "analysis_bytes=4096") {
    throw "manifest omitted analysis byte budget"
}
if ($manifest -notmatch "source=callgraph-seed") {
    throw "manifest omitted analysis seed provenance"
}
if ($manifest -notmatch "abi_address=.*status=ok") {
    throw "manifest omitted ABI evidence"
}
if (-not (Test-Path -LiteralPath ($index + ".0.tg"))) {
    throw "bounded candidate was not written"
}
Write-Host "export index validation tests: ok"
