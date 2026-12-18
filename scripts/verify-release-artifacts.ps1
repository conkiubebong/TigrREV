param(
    [Parameter(Mandatory = $true)] [string]$ArtifactDirectory
)

$ErrorActionPreference = "Stop"
$root = (Resolve-Path -LiteralPath $ArtifactDirectory).Path
$inspector = Join-Path (Split-Path -Parent $PSScriptRoot) "out\tigrrev.exe"
if (-not (Test-Path -LiteralPath $inspector -PathType Leaf)) {
    throw "Build the local TigrRev CLI before verifying artifacts"
}
$targets = @(
    @{ File = "tigrrev.exe"; Target = "windows-x64"; Role = "cli"; Format = "PE"; Machine = "x86-64"; Bits = 64 },
    @{ File = "tigrrev-desktop.exe"; Target = "windows-x64"; Role = "desktop"; Format = "PE"; Machine = "x86-64"; Bits = 64 },
    @{ File = "tigrrev-linux"; Target = "linux-x64"; Role = "cli"; Format = "ELF"; Machine = "x86-64"; Bits = 64 },
    @{ File = "tigrrev-android-arm64"; Target = "android-arm64"; Role = "cli"; Format = "ELF"; Machine = "arm64"; Bits = 64 },
    @{ File = "tigrrev-android-armv7"; Target = "android-armv7"; Role = "cli"; Format = "ELF"; Machine = "arm"; Bits = 32 },
    @{ File = "tigrrev-macos-x64"; Target = "macos-x64"; Role = "cli"; Format = "Mach-O"; Machine = "x86-64"; Bits = 64 },
    @{ File = "tigrrev-macos-arm64"; Target = "macos-arm64"; Role = "cli"; Format = "Mach-O"; Machine = "arm64"; Bits = 64 },
    @{ File = "wasm_test"; Target = "wasm32"; Role = "test"; Format = "WASM"; Machine = "wasm32"; Bits = 32 },
    @{ File = "wasm_decompile_test"; Target = "wasm32"; Role = "test"; Format = "WASM"; Machine = "wasm32"; Bits = 32 }
)

foreach ($target in $targets) {
    $path = Join-Path $root $target.File
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
        throw "Missing release artifact $($target.File)"
    }
    $size = (Get-Item -LiteralPath $path).Length
    if ($size -eq 0) {
        throw "Empty release artifact $($target.File)"
    }

    $report = @(& $inspector inspect $path)
    if ($LASTEXITCODE -ne 0 -or $report -cnotcontains "format=$($target.Format)" -or
            $report -cnotcontains "machine=$($target.Machine)" -or $report -cnotcontains "bits=$($target.Bits)") {
        throw "Invalid release artifact $($target.File). Expected $($target.Format) $($target.Machine) $($target.Bits)-bit."
    }
    if ($target.Format -ne "WASM" -and -not ($report -cmatch '^entry=[1-9][0-9]*$')) {
        throw "Missing executable entry point in $($target.File)"
    }

    $record = [ordered]@{
        file = $target.File
        target = $target.Target
        role = $target.Role
        format = $target.Format
        machine = $target.Machine
        bits = $target.Bits
        bytes = $size
        sha256 = (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash.ToLowerInvariant()
    }
    if ($target.Format -eq "Mach-O") {
        $record["macho_code_directory"] = & (Join-Path $PSScriptRoot "verify-macos-code-directory.ps1") -ArtifactPath $path
    }
    [pscustomobject]$record
}
