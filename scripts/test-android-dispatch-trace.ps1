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
$work = "work/android-dispatch-trace-$id"
$remote = "/data/local/tmp/tigrrev-dispatch-trace-$id"
$staged = $false
Push-Location $repoRoot
try {
    New-Item -ItemType Directory -Path $work | Out-Null
    $wslRepo = (Invoke-Checked wsl.exe @('wslpath', '-a', $repoRoot.Replace('\', '/'))).Trim()
    $wslWork = "$wslRepo/$work"
    Invoke-Checked wsl.exe @('aarch64-linux-gnu-as', "$wslRepo/tests/fixtures/arm64-dispatch-trace.s",
        '-o', "$wslWork/fixture.o")
    Invoke-Checked wsl.exe @('aarch64-linux-gnu-ld', '-pie', '--dynamic-linker', '/system/bin/linker64',
        '-z', 'max-page-size=16384', '-o', "$wslWork/fixture", "$wslWork/fixture.o")
    $headers = @(Invoke-Checked wsl.exe @('aarch64-linux-gnu-readelf', '-W', '-S', "$wslWork/fixture"))
    $text = @($headers -cmatch '\] \.text\s')
    if ($text.Count -ne 1 -or $text[0] -cnotmatch '\.text\s+PROGBITS\s+([0-9a-f]+)\s+([0-9a-f]+)') {
        throw "Cannot locate the fixture executable section"
    }
    $textAddress = [Convert]::ToInt64($Matches[1], 16)
    $textOffset = [Convert]::ToInt64($Matches[2], 16)
    $symbols = @(Invoke-Checked wsl.exe @('aarch64-linux-gnu-nm', '-S', "$wslWork/fixture"))
    $entry = @($symbols -cmatch ' T trace_fixture$')
    if ($entry.Count -ne 1 -or $entry[0] -cnotmatch '^([0-9a-f]+)\s+([0-9a-f]+) T trace_fixture$') {
        throw "Cannot locate the fixture's named function range"
    }
    $address = [Convert]::ToInt64($Matches[1], 16)
    $count = [Convert]::ToInt64($Matches[2], 16) / 4
    $offset = $textOffset + $address - $textAddress
    Invoke-Checked daomai @('build', '--strict', '--release', '--path', '.',
        'apps/cli/main.tg', '-o', "$work/tigrrev.exe")

    Invoke-Checked $adbExecutable @('-s', $DeviceSerial, 'shell', 'mkdir', '-m', '700', $remote)
    $staged = $true
    Invoke-Checked $adbExecutable @('-s', $DeviceSerial, 'push', "$work/fixture", "$remote/fixture")
    $digest = (Get-FileHash -LiteralPath "$work/fixture").Hash.ToLowerInvariant()
    $remoteDigest = Invoke-Checked $adbExecutable @('-s', $DeviceSerial, 'shell', 'sha256sum', "$remote/fixture")
    if ($remoteDigest -cnotmatch "^$digest\s") { throw "Android fixture digest mismatch" }
    $run = "cd $remote && chmod 700 fixture && ./fixture > capture.bin"
    Invoke-Checked $adbExecutable @('-s', $DeviceSerial, 'shell', '-T', $run)
    Invoke-Checked $adbExecutable @('-s', $DeviceSerial, 'pull', "$remote/capture.bin", "$work/capture.bin")
    $capture = [IO.File]::ReadAllBytes((Join-Path $repoRoot "$work/capture.bin"))
    if ($capture.Length -le 16) { throw "Android call observation is incomplete" }
    $site = [BitConverter]::ToInt64($capture, 0)
    $target = [BitConverter]::ToInt64($capture, 8)
    if ($site -le 0 -or $target -le 0 -or $site -eq $address + 28) { throw "Expected relocated ARM64 call addresses" }
    [Text.Encoding]::UTF8.GetString($capture, 16, $capture.Length - 16) |
        Set-Content -LiteralPath "$work/maps.txt" -Encoding utf8
    "event=0 kind=call address=$site target=$target confidence=observed" |
        Set-Content -LiteralPath "$work/observed.trace" -Encoding ascii
    $matchArgs = @('dispatch-trace', "$work/fixture", [string]$offset, [string]$count,
        [string]$address, "$work/observed.trace", "$work/maps.txt", "$remote/fixture")
    $report = @(Invoke-Checked "$work/tigrrev.exe" $matchArgs)
    $report | Write-Host
    if (-not ($report -cmatch ' status=match matches=1 conflicts=0 unmapped_targets=0$')) {
        throw "The expected call was not correlated with the static target"
    }
    "event=0 kind=call address=$site target=$($target + 4) confidence=observed" |
        Set-Content -LiteralPath "$work/conflicting.trace" -Encoding ascii
    $matchArgs[5] = "$work/conflicting.trace"
    $report = @(& "$work/tigrrev.exe" @matchArgs)
    if ($LASTEXITCODE -ne 1 -or -not ($report -cmatch ' status=conflict matches=0 conflicts=1 unmapped_targets=0$')) {
        throw "A mismatched trace was not identified as a conflict"
    }
    $report | Write-Host
    "sha256=$digest" | Set-Content -LiteralPath "$work/fixture.sha256.txt" -Encoding ascii
    Write-Host "work=$work"
} finally {
    if ($staged) {
        & $adbExecutable -s $DeviceSerial shell rm -r $remote
        if ($LASTEXITCODE) { Write-Warning "Could not remove $remote" }
    }
    Pop-Location
}
