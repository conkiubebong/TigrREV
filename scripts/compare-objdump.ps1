param(
    [Parameter(Mandatory = $true)]
    [string]$InputPath,
    [Parameter(Mandatory = $true)]
    [int64]$FileOffset,
    [Parameter(Mandatory = $true)]
    [int64]$Address,
    [int]$InstructionCount = 128
)

if ($InstructionCount -lt 1 -or $InstructionCount -gt 65536) {
    throw "InstructionCount must be between 1 and 65536"
}
if (-not (Get-Command wsl.exe -ErrorAction SilentlyContinue)) {
    throw "wsl.exe is required for the independent objdump comparison"
}

$repoRoot = Split-Path -Parent $PSScriptRoot
$resolvedInput = (Resolve-Path -LiteralPath $InputPath -ErrorAction Stop).Path
$workRoot = Join-Path $repoRoot "work\external"
New-Item -ItemType Directory -Force -Path $workRoot | Out-Null
$stopAddress = $Address + ($InstructionCount * 4)
$stamp = $Address.ToString("X")
$tigrOutput = Join-Path $workRoot ("tigr-" + $stamp + ".txt")
$objdumpOutput = Join-Path $workRoot ("objdump-" + $stamp + ".txt")

if ($resolvedInput.Length -ge 3 -and $resolvedInput[1] -eq ':') {
    $drive = $resolvedInput.Substring(0, 1).ToLowerInvariant()
    $tail = $resolvedInput.Substring(2).Replace('\', '/')
    $wslInput = "/mnt/" + $drive + $tail
} else {
    $wslInput = (& wsl.exe wslpath -a -- "$resolvedInput").Trim()
    if ($LASTEXITCODE -ne 0 -or $wslInput -eq "") {
        throw "Could not convert input path for WSL"
    }
}
$objdumpTool = (& wsl.exe bash -lc `
    "if command -v aarch64-linux-gnu-objdump >/dev/null; then command -v aarch64-linux-gnu-objdump; else command -v objdump; fi").Trim()
if ($LASTEXITCODE -ne 0 -or $objdumpTool -eq "") {
    throw "No GNU objdump was found in WSL"
}

Push-Location $repoRoot
try {
    & (Join-Path $repoRoot "out\tigrrev.exe") disasm $resolvedInput `
        $FileOffset $InstructionCount $Address | Out-File `
        -LiteralPath $tigrOutput -Encoding utf8
    if ($LASTEXITCODE -ne 0) {
        exit $LASTEXITCODE
    }

    & wsl.exe $objdumpTool -d --section=.text `
        ("--start-address=" + $Address) `
        ("--stop-address=" + $stopAddress) -- $wslInput | Out-File `
        -LiteralPath $objdumpOutput -Encoding utf8
    if ($LASTEXITCODE -ne 0) {
        exit $LASTEXITCODE
    }
    Write-Host ("tigrrev=" + $tigrOutput)
    Write-Host ("objdump=" + $objdumpOutput)
    Write-Host "comparison artifacts are local under work\external"
}
finally {
    Pop-Location
}
