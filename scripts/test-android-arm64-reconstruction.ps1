[CmdletBinding(DefaultParameterSetName = "Device")]
param(
    [Parameter(Mandatory = $true, ParameterSetName = "Device")]
    [ValidatePattern('^[a-zA-Z0-9._:-]+$')][string]$DeviceSerial,
    [Parameter(ParameterSetName = "Device")]
    [string]$Adb = "$env:LOCALAPPDATA/Android/Sdk/platform-tools/adb.exe",
    [Parameter(Mandatory = $true, ParameterSetName = "Host")]
    [switch]$HostOnly
)

$ErrorActionPreference = "Stop"
$repoRoot = Split-Path -Parent $PSScriptRoot
$adbExecutable = ""

function Invoke-Checked {
    param([string]$Command, [string[]]$Arguments)
    & $Command @Arguments
    if ($LASTEXITCODE -ne 0) {
        throw "$Command exited with code $LASTEXITCODE ($($Arguments -join ' '))"
    }
}

if (-not $HostOnly) {
    $adbExecutable = (Get-Command $Adb -CommandType Application).Source
    $abis = Invoke-Checked $adbExecutable @('-s', $DeviceSerial, 'shell', 'getprop', 'ro.product.cpu.abilist')
    if ('arm64-v8a' -cnotin ($abis -split ',')) {
        throw "The selected device does not support arm64-v8a"
    }
}

$id = [Guid]::NewGuid().ToString("N")
$work = "work/android-arm64-reconstruction-$id"
$remote = "/data/local/tmp/tigrrev-reconstruction-$id"
$symbols = @('pair_load_x_first', 'pair_load_x_second', 'pair_load_x_cross',
    'pair_load_w_low', 'pair_load_w_high')
$staged = $false
Push-Location $repoRoot
try {
    New-Item -ItemType Directory -Path $work | Out-Null
    $wslRepo = (Invoke-Checked wsl.exe @('wslpath', '-a', $repoRoot.Replace('\', '/'))).Trim()
    $wslWork = "$wslRepo/$work"
    $assembly = "$wslRepo/tests/fixtures/arm64-stack-pair-load.s"
    $library = 'libtigrrev_fixture.so'

    Invoke-Checked wsl.exe @('aarch64-linux-gnu-as', '--defsym', 'leaves_only=1',
        $assembly, '-o', "$wslWork/leaf.o")
    Invoke-Checked wsl.exe @('aarch64-linux-gnu-as', '--defsym', 'replay_only=1',
        $assembly, '-o', "$wslWork/replay.o")
    Invoke-Checked wsl.exe @('aarch64-linux-gnu-ld', '-shared', '--hash-style=both',
        '-z', 'max-page-size=16384', '-soname', $library, '-o', "$wslWork/$library", "$wslWork/leaf.o")
    Invoke-Checked wsl.exe @('aarch64-linux-gnu-ld', '-pie', '--dynamic-linker', '/system/bin/linker64',
        '--hash-style=both', '-z', 'max-page-size=16384', '-o', "$wslWork/reference",
        "$wslWork/replay.o", "$wslWork/$library")
    & .\scripts\verify-shared-library-abi.ps1 -ArtifactPath "$work/$library" `
        -Target android-arm64 -ExpectedExport $symbols
    try {
        & .\scripts\verify-shared-library-abi.ps1 -ArtifactPath "$work/reference" -Target android-arm64
        throw "Expected the shared-library verifier to reject the Android PIE fixture"
    } catch {
        if ($_.Exception.Message -notlike '*DF_1_PIE*') { throw }
    }
    try {
        & .\scripts\verify-shared-library-abi.ps1 -ArtifactPath "$work/$library" `
            -Target android-arm64 -ExpectedExport "PAIR_LOAD_X_FIRST"
        throw "Expected the shared-library verifier to reject an incorrectly cased export"
    } catch {
        if ($_.Exception.Message -notlike 'required export is missing:*') { throw }
    }

    Invoke-Checked daomai @('build', '--strict', '--release', '--path', '.',
        'apps/cli/main.tg', '-o', "$work/tigrrev.exe")
    foreach ($symbol in $symbols) {
        $report = @(Invoke-Checked "$work/tigrrev.exe" @('decompile-name', "$work/$library",
            $symbol, "$work/$symbol.tg"))
        $report | Write-Host
        if (@($report -cmatch '^exported=.* complete=True warnings=0$').Count -ne 1) {
            throw "Expected a locally complete Tigr export for $symbol"
        }
    }
    Copy-Item -LiteralPath 'tests/fixtures/arm64-stack-pair-load-android.tg' -Destination "$work/replay.tg"
    Invoke-Checked daomai @('build', '--strict', '--release', '--target=android-arm64', '--path', '.',
        "$work/replay.tg", '-o', "$work/candidate")
    if ($HostOnly) {
        Write-Host "Android ARM64 host build and static ABI checks: ok"
        Write-Host "work=$work"
        return
    }

    $edges = [long[]]@(0, 1, -1, 2147483647, 2147483648, 4294967295, 4294967296,
        [long]::MinValue, [long]::MaxValue)
    $randomCases = 256
    $cases = $edges.Count * $edges.Count + $randomCases
    $input = [byte[]]::new($cases * 16)
    [Random]::new(19536).NextBytes($input)
    $offset = 0
    foreach ($left in $edges) {
        foreach ($right in $edges) {
            [BitConverter]::GetBytes($left).CopyTo($input, $offset)
            [BitConverter]::GetBytes($right).CopyTo($input, $offset + 8)
            $offset += 16
        }
    }
    [IO.File]::WriteAllBytes((Join-Path $repoRoot "$work/inputs.bin"), $input)

    Invoke-Checked $adbExecutable @('-s', $DeviceSerial, 'shell', 'mkdir', '-m', '700', $remote)
    $staged = $true
    foreach ($file in @($library, 'reference', 'candidate', 'inputs.bin')) {
        Invoke-Checked $adbExecutable @('-s', $DeviceSerial, 'push', "$work/$file", "$remote/$file")
        $digest = (Get-FileHash -LiteralPath "$work/$file").Hash.ToLowerInvariant()
        $deviceDigest = Invoke-Checked $adbExecutable @('-s', $DeviceSerial, 'shell', 'sha256sum', "$remote/$file")
        if ($deviceDigest -cnotmatch "^$digest\s") {
            throw "Android digest mismatch for $file"
        }
    }
    $run = "cd $remote && chmod 700 reference candidate && " +
        'LD_LIBRARY_PATH=. ./reference < inputs.bin > reference.bin && ./candidate'
    Invoke-Checked $adbExecutable @('-s', $DeviceSerial, 'shell', '-T', $run)
    foreach ($file in @('reference.bin', 'candidate.bin')) {
        Invoke-Checked $adbExecutable @('-s', $DeviceSerial, 'pull', "$remote/$file", "$work/$file")
        if ((Get-Item -LiteralPath "$work/$file").Length -ne $cases * $symbols.Count * 8) {
            throw "Unexpected result length for $file"
        }
    }
    $reference = (Get-FileHash -LiteralPath "$work/reference.bin").Hash
    $candidate = (Get-FileHash -LiteralPath "$work/candidate.bin").Hash
    if ($reference -cne $candidate) {
        $referenceBytes = [IO.File]::ReadAllBytes((Join-Path $repoRoot "$work/reference.bin"))
        $candidateBytes = [IO.File]::ReadAllBytes((Join-Path $repoRoot "$work/candidate.bin"))
        $resultOffset = 0
        for ($case = 0; $case -lt $cases; $case++) {
            foreach ($symbol in $symbols) {
                $expected = [BitConverter]::ToInt64($referenceBytes, $resultOffset)
                $actual = [BitConverter]::ToInt64($candidateBytes, $resultOffset)
                if ($expected -ne $actual) {
                    $left = [BitConverter]::ToInt64($input, $case * 16)
                    $right = [BitConverter]::ToInt64($input, $case * 16 + 8)
                    throw "Case ${case}, $symbol inputs [$left, $right], reference=$expected candidate=$actual ($work)"
                }
                $resultOffset += 8
            }
        }
        throw "Result files changed during comparison ($work)"
    }
    Write-Host "Android ARM64 differential replay: $cases cases, $($cases * $symbols.Count) matching results"
    Write-Host "results_sha256=$candidate"
    Write-Host "work=$work"
} finally {
    if ($staged) {
        & $adbExecutable -s $DeviceSerial shell rm -r $remote
        if ($LASTEXITCODE -ne 0) { Write-Warning "Could not remove $remote" }
    }
    Pop-Location
}
