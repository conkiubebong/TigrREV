param(
    [Parameter(Mandatory = $true)]
    [string]$InputPath,
    [Parameter(Mandatory = $true)]
    [int64]$FileOffset,
    [Parameter(Mandatory = $true)]
    [int64]$Address,
    [int]$InstructionCount = 128,
    [ValidateSet("arm64", "x86-64")]
    [string]$Architecture = "arm64"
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
$addressWidth = if ($Architecture -eq "arm64") { 4 } else { 16 }
$stopAddress = $Address + ($InstructionCount * $addressWidth)
$stamp = $Address.ToString("X")
$tigrOutput = Join-Path $workRoot ("tigr-" + $Architecture + "-" + $stamp + ".txt")
$objdumpOutput = Join-Path $workRoot ("objdump-" + $Architecture + "-" + $stamp + ".txt")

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
$objdumpTool = if ($Architecture -eq "arm64") {
    (& wsl.exe bash -lc `
        "if command -v aarch64-linux-gnu-objdump >/dev/null; then command -v aarch64-linux-gnu-objdump; else command -v objdump; fi").Trim()
} else {
    (& wsl.exe bash -lc "command -v objdump").Trim()
}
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
    $tigrRows = @()
    foreach ($line in (Get-Content -LiteralPath $tigrOutput)) {
        if ($line -match '^\s*(\d+):\s+(\S+)(?:\s+(.*))?$') {
            $tigrAddress = [int64]$matches[1]
            $tigrMnemonic = $matches[2].ToLowerInvariant()
            $tigrOperands = if ($null -eq $matches[3]) { "" } else { $matches[3].Trim() }
            $tigrRows += [pscustomobject]@{
                Address = $tigrAddress
                Mnemonic = $tigrMnemonic
                Operands = $tigrOperands
            }
        }
    }
    $objdumpRows = @()
    foreach ($line in (Get-Content -LiteralPath $objdumpOutput)) {
        $objdumpMatch = $false
        if ($Architecture -eq "arm64" -and $line -match '^\s*([0-9a-fA-F]+):\s+[0-9a-fA-F]+\s+(\S+)(?:\s+(.*))?$') {
            $objdumpMatch = $true
        } elseif ($Architecture -eq "x86-64" -and $line -match '^\s*([0-9a-fA-F]+):\s+(?:(?:[0-9a-fA-F]{2})\s+)+(\S+)(?:\s+(.*))?$') {
            $candidateMnemonic = $matches[2]
            if (-not [regex]::IsMatch($candidateMnemonic, '^[0-9a-fA-F]{2}$')) {
                $objdumpMatch = $true
            }
        } elseif ($Architecture -eq "x86-64" -and $line -match '^\s*([0-9a-fA-F]+):\s+(\S+)(?:\s+(.*))?$') {
            $candidateMnemonic = $matches[2]
            if (-not [regex]::IsMatch($candidateMnemonic, '^[0-9a-fA-F]{2}$')) {
                $objdumpMatch = $true
            }
        }
        if ($objdumpMatch) {
            $objdumpAddress = [Convert]::ToInt64($matches[1], 16)
            $mnemonicIndex = if ($Architecture -eq "arm64") { 2 } else { 2 }
            $objdumpMnemonic = $matches[$mnemonicIndex].ToLowerInvariant()
            $operandIndex = $mnemonicIndex + 1
            $objdumpOperands = if ($null -eq $matches[$operandIndex]) { "" } else { $matches[$operandIndex].Trim() }
            $objdumpRows += [pscustomobject]@{
                Address = $objdumpAddress
                Mnemonic = $objdumpMnemonic
                Operands = $objdumpOperands
            }
        }
    }
    if ($Architecture -eq "x86-64" -and $objdumpRows.Count -gt $tigrRows.Count) {
        $objdumpRows = @($objdumpRows | Select-Object -First $tigrRows.Count)
    }
    if ($tigrRows.Count -ne $objdumpRows.Count) {
        throw ("instruction count mismatch: tigrrev=" + $tigrRows.Count + " objdump=" + $objdumpRows.Count)
    }
    for ($index = 0; $index -lt $tigrRows.Count; $index++) {
        if ($tigrRows[$index].Address -ne $objdumpRows[$index].Address) {
            throw ("address mismatch at index " + $index + ": tigrrev=" + $tigrRows[$index].Address + " objdump=" + $objdumpRows[$index].Address)
        }
        $aliasMatch = ($tigrRows[$index].Mnemonic -eq "movz" -and $objdumpRows[$index].Mnemonic -eq "mov") -or ($tigrRows[$index].Mnemonic -eq "mov" -and $objdumpRows[$index].Mnemonic -eq "movz") -or ($tigrRows[$index].Mnemonic -eq "movn" -and $objdumpRows[$index].Mnemonic -eq "mov") -or ($tigrRows[$index].Mnemonic -eq "mov" -and $objdumpRows[$index].Mnemonic -eq "movn") -or ($tigrRows[$index].Mnemonic -eq "word" -and $objdumpRows[$index].Mnemonic -eq ".inst")
        if ($Architecture -eq "x86-64") {
            $aliasMatch = $aliasMatch -or (($tigrRows[$index].Mnemonic -eq "call_indirect" -or $tigrRows[$index].Mnemonic -eq "jmp_indirect") -and ($objdumpRows[$index].Mnemonic -eq "call" -or $objdumpRows[$index].Mnemonic -eq "jmp")) -or ($tigrRows[$index].Mnemonic -eq "cmp" -and ($objdumpRows[$index].Mnemonic -eq "cmpl" -or $objdumpRows[$index].Mnemonic -eq "cmpq" -or $objdumpRows[$index].Mnemonic -eq "cmpw" -or $objdumpRows[$index].Mnemonic -eq "cmpb"))
        }
        if ($tigrRows[$index].Mnemonic -ne $objdumpRows[$index].Mnemonic -and -not $aliasMatch) {
            throw ("mnemonic mismatch at address " + $tigrRows[$index].Address + ": tigrrev=" + $tigrRows[$index].Mnemonic + " objdump=" + $objdumpRows[$index].Mnemonic)
        }
        if ($Architecture -eq "arm64" -and ($tigrRows[$index].Mnemonic -eq "mrs" -or $tigrRows[$index].Mnemonic -eq "msr") -and $tigrRows[$index].Operands -ne $objdumpRows[$index].Operands) {
            throw ("system-register operand mismatch at address " + $tigrRows[$index].Address + ": tigrrev=" + $tigrRows[$index].Operands + " objdump=" + $objdumpRows[$index].Operands)
        }
    }
    Write-Host ("instructions=" + $tigrRows.Count)
    Write-Host "boundaries and mnemonics: match"
    Write-Host "system-register operands: match"
    Write-Host ("tigrrev=" + $tigrOutput)
    Write-Host ("objdump=" + $objdumpOutput)
    Write-Host "comparison artifacts are local under work\external"
}
finally {
    Pop-Location
}
