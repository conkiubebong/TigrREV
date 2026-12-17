param(
    [Parameter(Mandatory = $true)][string]$SourcePath,
    [Parameter(Mandatory = $true)][string]$OutputPath,
    [ValidateSet("arm64-v8a", "armeabi-v7a")]
    [string]$Abi = "arm64-v8a",
    [ValidateRange(21, 35)][int]$Api = 21,
    [string]$NdkRoot = "",
    [string[]]$IncludePath = @(),
    [string[]]$LibraryPath = @(),
    [string[]]$Libraries = @(),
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
if ($NdkRoot -eq "") {
    throw "NdkRoot is required (or set ANDROID_NDK_HOME/ANDROID_NDK_ROOT)"
}
$resolvedNdk = (Resolve-Path -LiteralPath $NdkRoot -ErrorAction Stop).Path
$llvmBin = Join-Path $resolvedNdk "toolchains\llvm\prebuilt\windows-x86_64\bin"
$clang = Join-Path $llvmBin "clang.exe"
if (-not (Test-Path -LiteralPath $clang -PathType Leaf)) {
    throw "Android NDK clang not found: $clang"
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
if ($DryRun) {
    Write-Host ("command=" + $clang + " " + ($arguments -join " "))
    exit 0
}
& $clang @arguments
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
Write-Host "android shim packaging: ok"
