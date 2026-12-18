param(
    [Parameter(Mandatory = $true)]
    [ValidatePattern('^[a-zA-Z0-9._:-]+$')][string]$DeviceSerial,
    [string]$Adb = "$env:LOCALAPPDATA/Android/Sdk/platform-tools/adb.exe"
)

$ErrorActionPreference = "Stop"
$repoRoot = Split-Path -Parent $PSScriptRoot
$adbExecutable = (Get-Command $Adb -CommandType Application).Source

function Invoke-Checked {
    param([string]$Command, [string[]]$Arguments)
    & $Command @Arguments
    if ($LASTEXITCODE) {
        throw "$Command exited with code $LASTEXITCODE ($($Arguments -join ' '))"
    }
}

$abis = Invoke-Checked $adbExecutable @('-s', $DeviceSerial, 'shell', 'getprop', 'ro.product.cpu.abilist')
if ('arm64-v8a' -cnotin ($abis -split ',')) {
    throw "The selected device does not support arm64-v8a"
}
$id = [Guid]::NewGuid().ToString("N")
$work = "work/android-tpidr-replay-$id"
$remote = "/data/local/tmp/tigrrev-tpidr-replay-$id"
$staged = $false
Push-Location $repoRoot
try {
    New-Item -ItemType Directory -Path $work | Out-Null
    $wslRepo = (Invoke-Checked wsl.exe @('wslpath', '-a', $repoRoot.Replace('\', '/'))).Trim()
    $wslWork = "$wslRepo/$work"
    $asm = "$wslRepo/tests/fixtures/arm64-tpidr-replay.s"
    $library = "libtls_fixture.so"
    Invoke-Checked wsl.exe @('aarch64-linux-gnu-as', $asm, '-o', "$wslWork/leaf.o")
    Invoke-Checked wsl.exe @('aarch64-linux-gnu-as', '--defsym', 'replay_runner=1', $asm, '-o', "$wslWork/runner.o")
    Invoke-Checked wsl.exe @('aarch64-linux-gnu-ld', '-shared', '--hash-style=both', '-z', 'max-page-size=16384',
        '-soname', $library, '-o', "$wslWork/$library", "$wslWork/leaf.o")
    Invoke-Checked wsl.exe @('aarch64-linux-gnu-ld', '-pie', '--dynamic-linker', '/system/bin/linker64',
        '--hash-style=both', '-z', 'max-page-size=16384', '-o', "$wslWork/reference",
        "$wslWork/runner.o", "$wslWork/$library")
    Invoke-Checked daomai @('build', '--strict', '--release', '--path', '.',
        'apps/cli/main.tg', '-o', "$work/tigrrev.exe")
    $report = @(Invoke-Checked "$work/tigrrev.exe" @('decompile-name', "$work/$library", 'tls_replay',
        "$work/tls_candidate.tg", '--replay-tpidr-el0'))
    $report | Write-Host
    if (@($report -cmatch '^exported=.* complete=True warnings=0$').Count -ne 1) {
        throw "Expected a complete export under the TPIDR_EL0 replay contract"
    }
    Copy-Item -LiteralPath 'tests/fixtures/arm64-tpidr-replay-android.tg' -Destination "$work/replay.tg"
    Invoke-Checked daomai @('build', '--strict', '--release', '--target=android-arm64', '--path', '.',
        "$work/replay.tg", '-o', "$work/replay")

    Invoke-Checked $adbExecutable @('-s', $DeviceSerial, 'shell', 'mkdir', '-m', '700', $remote)
    $staged = $true
    foreach ($file in @($library, 'reference', 'replay')) {
        Invoke-Checked $adbExecutable @('-s', $DeviceSerial, 'push', "$work/$file", "$remote/$file")
        $digest = (Get-FileHash -LiteralPath "$work/$file").Hash.ToLowerInvariant()
        $deviceDigest = Invoke-Checked $adbExecutable @('-s', $DeviceSerial, 'shell', 'sha256sum', "$remote/$file")
        if ($deviceDigest -cnotmatch "^$digest\s") {
            throw "Android digest mismatch for $file"
        }
    }
    $run = "cd $remote && chmod 700 reference replay && " +
        'LD_LIBRARY_PATH=. ./reference > records.bin && ./replay'
    Invoke-Checked $adbExecutable @('-s', $DeviceSerial, 'shell', '-T', $run)
    Write-Host "work=$work"
} finally {
    if ($staged) {
        & $adbExecutable -s $DeviceSerial shell rm -r $remote
        if ($LASTEXITCODE) { Write-Warning "Could not remove $remote" }
    }
    Pop-Location
}
