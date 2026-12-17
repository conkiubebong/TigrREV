param([string]$ModuleRoot)

$ErrorActionPreference = "Stop"
$repoRoot = Split-Path -Parent $PSScriptRoot
if (-not $ModuleRoot) { $ModuleRoot = Split-Path -Parent $repoRoot }

Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem

function Write-ApkEntries {
    param([string]$Path, [string[]]$Names)
    $archive = [System.IO.Compression.ZipFile]::Open(
        $Path, [System.IO.Compression.ZipArchiveMode]::Create)
    try {
        foreach ($name in $Names) { $null = $archive.CreateEntry($name) }
    } finally {
        $archive.Dispose()
    }
}

Push-Location $repoRoot
try {
    $modulePaths = @("--path", $repoRoot)
    foreach ($module in @("tigr_zip", "tigr_deflate", "tigr_checksums", "tigr_bytesutil")) {
        $modulePath = Join-Path $ModuleRoot $module
        if (-not (Test-Path -LiteralPath $modulePath -PathType Container)) {
            throw "missing dependency checkout: $modulePath"
        }
        $modulePaths += @("--path", $modulePath)
    }
    $work = Join-Path $repoRoot ("work/apk-inventory/" + [guid]::NewGuid().ToString("N"))
    New-Item -ItemType Directory -Force -Path $work, "out" | Out-Null
    $cli = Join-Path $repoRoot "out/tigrrev-apk.exe"
    & daomai build --release apps/cli/apk_inspect.tg @modulePaths -o $cli
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

    $apk = Join-Path $work "inventory.apk"
    Write-ApkEntries $apk @(
        "AndroidManifest.xml", "classes.dex", "classes2.dex", "classes10.dex",
        "classes1.dex", "classes02.dex", "other/classes.dex",
        "lib/arm64-v8a/libmain.so", "lib/arm64-v8a/libsupport.so",
        "lib/armeabi-v7a/libmain.so", "lib/../libbad.so",
        "lib/arm64-v8a/nested/libbad.so", "assets/table.bin",
        "res/raw/data.bin", "resources.arsc"
    )
    $before = (Get-FileHash -LiteralPath $apk).Hash
    $output = @(& $cli inspect $apk)
    if ($LASTEXITCODE -ne 0) { throw "APK inventory failed" }
    foreach ($expected in @(
            "TIGRSTUDIO_APK_INVENTORY/1",
            "members=15 manifest_members=1",
            "member=dex path=classes10.dex size=0",
            "member=native declared_abi=arm64-v8a path=lib/arm64-v8a/libsupport.so size=0",
            "member=native declared_abi=armeabi-v7a path=lib/armeabi-v7a/libmain.so size=0",
            "dex_members=3 native_members=3 asset_members=1 resource_members=2")) {
        if ($output -cnotcontains $expected) { throw "missing inventory line: $expected" }
    }
    if ($output -match "libbad\.so|classes1\.dex|classes02\.dex" -or
            (Get-FileHash -LiteralPath $apk).Hash -ne $before) {
        throw "invalid member was listed or the APK was modified"
    }
    $ambiguous = Join-Path $work "ambiguous.apk"
    Write-ApkEntries $ambiguous @("AndroidManifest.xml", "AndroidManifest.xml")
    $rejected = & $cli inspect $ambiguous
    if ($LASTEXITCODE -ne 1 -or $rejected -notmatch "expected one AndroidManifest") {
        throw "ambiguous manifest was not rejected"
    }
    $rejected = & $cli inspect README.md
    if ($LASTEXITCODE -ne 1 -or $rejected -notmatch "malformed or unreadable") {
        throw "non-archive input was not rejected"
    }
    Write-Host "APK inventory: ok (multi-DEX, ABI metadata, ambiguous and malformed input)"
} finally {
    Pop-Location
}
