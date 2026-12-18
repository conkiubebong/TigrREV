param(
    [Parameter(Mandatory = $true)] [string]$DeviceSerial,
    [Parameter(Mandatory = $true)] [string]$ArtifactDirectory,
    [string]$Adb = "adb"
)

$ErrorActionPreference = "Stop"
$adbExecutable = (Get-Command $Adb -CommandType Application).Source
$root = (Resolve-Path -LiteralPath $ArtifactDirectory).Path
$state = & $adbExecutable -s $DeviceSerial get-state
if ($LASTEXITCODE -ne 0 -or $state -cne "device") {
    throw "The selected ADB target is not a running Android device"
}
$abis = & $adbExecutable -s $DeviceSerial shell getprop ro.product.cpu.abilist
if ($LASTEXITCODE -ne 0) { throw "Could not read Android ABIs" }
$api = & $adbExecutable -s $DeviceSerial shell getprop ro.build.version.sdk
if ($LASTEXITCODE -ne 0 -or $api -notmatch '^\d+$') { throw "Could not read Android API level" }
$targets = @(
    @{ File = "tigrrev-android-arm64"; Target = "android-arm64"; Abi = "arm64-v8a"; Machine = "arm64" },
    @{ File = "tigrrev-android-armv7"; Target = "android-armv7"; Abi = "armeabi-v7a"; Machine = "arm" }
)
foreach ($target in $targets) {
    if ($target.Abi -cnotin ($abis -split ',')) {
        throw "The selected Android device does not support $($target.Abi)"
    }
}

$remote = "/data/local/tmp/tigrrev-release-" + [Guid]::NewGuid().ToString("N")
& $adbExecutable -s $DeviceSerial shell mkdir $remote
if ($LASTEXITCODE -ne 0) { throw "Could not create Android smoke-test directory" }
try {
    foreach ($target in $targets) {
        $local = Join-Path $root $target.File
        $executable = "$remote/$($target.File)"
        & $adbExecutable -s $DeviceSerial push $local $executable | Out-Host
        if ($LASTEXITCODE -ne 0) { throw "Could not stage $($target.File)" }
        & $adbExecutable -s $DeviceSerial shell chmod 700 $executable
        if ($LASTEXITCODE -ne 0) { throw "Could not make $($target.File) executable" }

        $hash = (Get-FileHash -LiteralPath $local -Algorithm SHA256).Hash.ToLowerInvariant()
        $remoteHash = & $adbExecutable -s $DeviceSerial shell sha256sum $executable
        if ($LASTEXITCODE -ne 0 -or $remoteHash -cnotmatch "^$hash\s") {
            throw "Android artifact digest mismatch for $($target.File)"
        }
        $version = @(& $adbExecutable -s $DeviceSerial shell $executable version)
        if ($LASTEXITCODE -ne 0 -or -not ($version -cmatch '^engine=')) {
            throw "Android version check failed for $($target.File)"
        }
        $report = @(& $adbExecutable -s $DeviceSerial shell $executable inspect $executable)
        if ($LASTEXITCODE -ne 0 -or $report -cnotcontains 'format=ELF' -or
                $report -cnotcontains "machine=$($target.Machine)") {
            throw "Android ELF smoke test failed for $($target.File)"
        }
        "$($target.Target) version and ELF inspection on Android API $api"
    }
} finally {
    $files = @($targets | ForEach-Object { "$remote/$($_.File)" })
    & $adbExecutable -s $DeviceSerial shell rm -f @files
    $removedFiles = $LASTEXITCODE -eq 0
    & $adbExecutable -s $DeviceSerial shell rmdir $remote
    if (-not $removedFiles -or $LASTEXITCODE -ne 0) {
        throw "Could not clean Android smoke-test directory $remote"
    }
}
