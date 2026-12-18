param(
    [Parameter(Mandatory = $true)] [string]$ManifestPath,
    [Parameter(Mandatory = $true)] [string]$ReceiptPath
)

$ErrorActionPreference = "Stop"
$manifestFile = (Resolve-Path -LiteralPath $ManifestPath).Path
$manifest = Get-Content -LiteralPath $manifestFile -Raw | ConvertFrom-Json
$receipt = Get-Content -LiteralPath $ReceiptPath -Raw | ConvertFrom-Json
if ($manifest.schema -ne 1 -or $receipt.schema -ne 1) {
    throw "Unsupported release manifest or runtime receipt"
}

$platform = "$($receipt.profile):$($receipt.target):$($receipt.host_os):$($receipt.host_machine)"
$expectedFile = switch -CaseSensitive ($platform) {
    "tigrrev-posix-portable/1:linux-x64:Linux:x86_64" { "tigrrev-linux" }
    "tigrrev-posix-portable/1:macos-x64:Darwin:x86_64" { "tigrrev-macos-x64" }
    "tigrrev-posix-portable/1:macos-arm64:Darwin:arm64" { "tigrrev-macos-arm64" }
    "tigrrev-windows-portable/1:windows-x64:Windows:x86_64" {
        if ($receipt.role -cne "cli") { throw "Invalid Windows runtime receipt role" }
        "tigrrev.exe"
    }
    default { throw "Host and target do not match the runtime receipt profile" }
}
if ($receipt.file -cne $expectedFile -or $receipt.sha256 -cnotmatch '^[a-f0-9]{64}$' -or $receipt.bytes -le 0) {
    throw "Invalid artifact identity in runtime receipt"
}
$records = @($manifest.artifacts | Where-Object {
    $_.target -ceq $receipt.target -and ($receipt.target -cne "windows-x64" -or $_.role -ceq "cli")
})
if ($records.Count -ne 1 -or $records[0].file -cne $expectedFile -or
        $records[0].bytes -ne $receipt.bytes -or $records[0].sha256 -cne $receipt.sha256) {
    throw "Runtime receipt does not match the release manifest"
}
$artifact = Join-Path (Split-Path -Parent $manifestFile) $expectedFile
if ((Get-Item -LiteralPath $artifact).Length -ne $receipt.bytes -or
        (Get-FileHash -LiteralPath $artifact -Algorithm SHA256).Hash.ToLowerInvariant() -cne $receipt.sha256) {
    throw "Local release artifact does not match the runtime receipt"
}

Write-Host "runtime receipt matches release artifact target=$($receipt.target) sha256=$($receipt.sha256)"
