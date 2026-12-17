param(
    [Parameter(Mandatory = $true)][string]$SourcePath,
    [Parameter(Mandatory = $true)][string]$OutputPath,
    [ValidateSet("arm64-v8a", "armeabi-v7a")]
    [string]$Abi = "arm64-v8a",
    [ValidateRange(21, 35)][int]$Api = 21,
    [string]$NdkRoot = "",
    [string]$ClangPath = "",
    [string]$NdkHostTag = "",
    [string[]]$IncludePath = @(),
    [string[]]$LibraryPath = @(),
    [string[]]$Libraries = @(),
    [string[]]$ExpectedExport = @(),
    [switch]$DryRun
)

$ErrorActionPreference = "Stop"
$repoRoot = Split-Path -Parent $PSScriptRoot
$resolvedSource = (Resolve-Path -LiteralPath $SourcePath -ErrorAction Stop).Path

if ($OutputPath -notmatch '^(.?[\\/])?(work|analysis|artifacts|fixtures-local)([\\/]|$)') {
    throw "OutputPath must be under an ignored local work path"
}
if ($NdkRoot -eq "") { $NdkRoot = $env:ANDROID_NDK_HOME }
if ($NdkRoot -eq "") { $NdkRoot = $env:ANDROID_NDK_ROOT }
if ($ClangPath -ne "") {
    $clang = [System.IO.Path]::GetFullPath($ClangPath)
} else {
    if ($NdkRoot -eq "") {
        throw "NdkRoot is required unless ClangPath is supplied (or set ANDROID_NDK_HOME/ANDROID_NDK_ROOT)"
    }
    $resolvedNdk = [System.IO.Path]::GetFullPath($NdkRoot)
    if ($NdkHostTag -eq "") {
        $NdkHostTag = if ($IsLinux) { "linux-x86_64" } else { "windows-x86_64" }
    }
    $clangName = if ($IsLinux) { "clang" } else { "clang.exe" }
    $llvmBin = Join-Path $resolvedNdk "toolchains"
    $llvmBin = Join-Path $llvmBin "llvm"
    $llvmBin = Join-Path $llvmBin "prebuilt"
    $llvmBin = Join-Path $llvmBin $NdkHostTag
    $llvmBin = Join-Path $llvmBin "bin"
    $clang = Join-Path $llvmBin $clangName
}
if (-not $DryRun -and -not (Test-Path -LiteralPath $clang -PathType Leaf)) {
    throw "Android NDK clang not found: $clang (set -ClangPath or -NdkRoot/-NdkHostTag)"
}

if ($Abi -eq "arm64-v8a") {
    $target = "aarch64-linux-android" + $Api
} else {
    $target = "armv7a-linux-androideabi" + $Api
}
$resolvedOutput = [System.IO.Path]::GetFullPath((Join-Path $repoRoot $OutputPath))
New-Item -ItemType Directory -Force -Path (Split-Path -Parent $resolvedOutput) | Out-Null
$soname = [System.IO.Path]::GetFileName($resolvedOutput)
$arguments = @(
    "--target=$target", "-fPIC", "-shared", "-O2",
    "-Wl,--soname=$soname", "-o", $resolvedOutput, $resolvedSource
)
foreach ($path in $IncludePath) { $arguments += "-I" + $path }
foreach ($path in $LibraryPath) { $arguments += "-L" + $path }
foreach ($library in $Libraries) { $arguments += "-l" + $library }

Write-Host ("source=" + $resolvedSource)
Write-Host ("target=" + $target)
Write-Host ("output=" + $resolvedOutput)
Write-Host ("clang=" + $clang)
if ($NdkHostTag -ne "") { Write-Host ("ndk-host-tag=" + $NdkHostTag) }
if ($DryRun) {
    Write-Host ("command=" + $clang + " " + ($arguments -join " "))
    exit 0
}
& $clang @arguments
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
if ($ExpectedExport.Count -gt 0) {
    & (Join-Path $repoRoot "scripts\verify-shared-library-abi.ps1") `
        -ArtifactPath $OutputPath `
        -Target $(if ($Abi -eq "arm64-v8a") { "android-arm64" } else { "android-armv7" }) `
        -ExpectedExport $ExpectedExport
} else {
    & (Join-Path $repoRoot "scripts\verify-shared-library-abi.ps1") `
        -ArtifactPath $OutputPath `
        -Target $(if ($Abi -eq "arm64-v8a") { "android-arm64" } else { "android-armv7" }) `
        -ExpectedExport @()
}
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
Write-Host "android shim packaging: ok"
