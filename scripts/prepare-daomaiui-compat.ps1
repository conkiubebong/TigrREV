$ErrorActionPreference = "Stop"
$repoRoot = Split-Path -Parent $PSScriptRoot
$serverPath = Join-Path $repoRoot "modules\tigr_daomaiui\daomaiui\debug\server.tg"
$patchPath = Join-Path $repoRoot "patches\daomaiui-v0.3.13-compiler-compat.patch"
if (-not (Test-Path -LiteralPath $serverPath -PathType Leaf)) {
    throw "DaoMaiUI module is not installed: $serverPath"
}
$server = Get-Content -LiteralPath $serverPath -Raw
if ($server -notmatch "while len\(self\.clients\) > 0") {
    & git apply --unsafe-paths --directory=modules\tigr_daomaiui $patchPath
    if ($LASTEXITCODE -ne 0) { throw "failed to apply DaoMaiUI compiler compatibility patch" }
}
Write-Host "DaoMaiUI compiler compatibility: ready"
exit 0
