param(
    [Parameter(Mandatory = $true)] [string]$DeviceSerial,
    [Parameter(Mandatory = $true)] [string]$ArtifactDirectory,
    [string]$Adb = "adb",
    [ValidateSet("android-arm64", "android-armv7")]
    [string[]]$Target = @("android-arm64", "android-armv7"),
    [switch]$PassThru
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
$hostMachine = & $adbExecutable -s $DeviceSerial shell uname -m
if ($LASTEXITCODE -ne 0 -or $hostMachine -cnotmatch '^[a-z0-9_]+$') {
    throw "Could not read Android host architecture"
}
$targets = @(
    @{ File = "tigrrev-android-arm64"; Target = "android-arm64"; Abi = "arm64-v8a"; Machine = "arm64"; Bits = 64 },
    @{ File = "tigrrev-android-armv7"; Target = "android-armv7"; Abi = "armeabi-v7a"; Machine = "arm"; Bits = 32 }
) | Where-Object { $_.Target -in $Target }
if (-not $targets) {
    throw "Select at least one Android CLI target"
}
foreach ($variant in $targets) {
    if ($variant.Abi -cnotin ($abis -split ',')) {
        throw "The selected Android device does not support $($variant.Abi)"
    }
}

$remote = "/data/local/tmp/tigrrev-release-" + [Guid]::NewGuid().ToString("N")
& $adbExecutable -s $DeviceSerial shell mkdir -m 700 $remote
if ($LASTEXITCODE -ne 0) { throw "Could not create Android smoke-test directory" }
$receipts = @()
try {
    & $adbExecutable -s $DeviceSerial shell -T "cd $remote && printf 'OUTSIDE\000TIGRREV_PORTABLE\000OTHER' > fixture.bin"
    if ($LASTEXITCODE -ne 0) { throw "Could not prepare the Android plugin fixture" }
    foreach ($variant in $targets) {
        $local = Join-Path $root $variant.File
        $bytes = (Get-Item -LiteralPath $local).Length
        if ($bytes -le 0) { throw "Empty Android artifact $($variant.File)" }
        $hash = (Get-FileHash -LiteralPath $local -Algorithm SHA256).Hash.ToLowerInvariant()
        $executable = "$remote/$($variant.File)"
        & $adbExecutable -s $DeviceSerial push $local $executable | Out-Host
        if ($LASTEXITCODE -ne 0) { throw "Could not stage $($variant.File)" }
        & $adbExecutable -s $DeviceSerial shell chmod 700 $executable
        if ($LASTEXITCODE -ne 0) { throw "Could not make $($variant.File) executable" }

        $remoteHash = & $adbExecutable -s $DeviceSerial shell sha256sum $executable
        if ($LASTEXITCODE -ne 0 -or $remoteHash -cnotmatch "^$hash\s") {
            throw "Android artifact digest mismatch for $($variant.File)"
        }
        $run = "cd $remote && ./$($variant.File)"
        $version = @(& $adbExecutable -s $DeviceSerial shell -T "$run version")
        if ($LASTEXITCODE -ne 0 -or -not ($version -cmatch '^engine=[0-9]+\.[0-9]+$') -or
                -not ($version -cmatch '^plugin_sdk=[0-9]+\.[0-9]+$')) {
            throw "Android version check failed for $($variant.File)"
        }
        $report = @(& $adbExecutable -s $DeviceSerial shell -T "$run inspect $($variant.File)")
        if ($LASTEXITCODE -ne 0 -or $report -cnotcontains 'format=ELF' -or
                $report -cnotcontains "machine=$($variant.Machine)" -or $report -cnotcontains "bits=$($variant.Bits)") {
            throw "Android ELF smoke test failed for $($variant.File)"
        }
        $result = @(& $adbExecutable -s $DeviceSerial shell -T "$run plugin fixture.bin strings --range 8 16")
        if ($LASTEXITCODE -ne 0 -or $result.Count -ne 2 -or
                $result[0] -cne 'plugin=strings lines=1 file_offset=8 byte_count=16' -or
                $result[1] -cne 'TIGRREV_PORTABLE') {
            throw "Android plugin output did not match for $($variant.File)"
        }
        $failure = @(& $adbExecutable -s $DeviceSerial shell -T "$run plugin fixture.bin strings --range 8 999")
        if ($LASTEXITCODE -ne 1 -or $failure.Count -ne 1 -or
                $failure[0] -cne 'error=plugin byte range is outside the input: strings') {
            throw "Android CLI did not reject the invalid byte range for $($variant.File)"
        }
        if ((Get-FileHash -LiteralPath $local -Algorithm SHA256).Hash.ToLowerInvariant() -cne $hash) {
            throw "Android artifact changed during the smoke test: $($variant.File)"
        }
        $receipts += [pscustomobject][ordered]@{
            schema = 1
            profile = "tigrrev-android-portable/1"
            target = $variant.Target
            role = "cli"
            file = $variant.File
            sha256 = $hash
            bytes = $bytes
            host_os = "Android"
            host_machine = $hostMachine
            android_api = [int]$api
            android_abi = $variant.Abi
        }
    }
} finally {
    $files = @($targets | ForEach-Object { "$remote/$($_.File)" })
    $files += "$remote/fixture.bin"
    & $adbExecutable -s $DeviceSerial shell rm -f @files
    $removedFiles = $LASTEXITCODE -eq 0
    & $adbExecutable -s $DeviceSerial shell rmdir $remote
    if (-not $removedFiles -or $LASTEXITCODE -ne 0) {
        throw "Could not clean Android smoke-test directory $remote"
    }
}

if ($PassThru) {
    $receipts
} else {
    $receipts | ForEach-Object { "$($_.target) version, ELF inspection and plugin checks on Android API $($_.android_api)" }
}
