param(
    [Parameter(Mandatory = $true)]
    [string]$InputPath,
    [Parameter(Mandatory = $true)]
    [int64]$FileOffset,
    [Parameter(Mandatory = $true)]
    [int64]$Address,
    [int]$InstructionCount = 128,
    [ValidateSet("arm32", "arm32-thumb", "arm64", "riscv", "x86-64")]
    [string]$Architecture = "arm64",
    [switch]$StrictCount,
    [string]$WslObjdump,
    [ValidatePattern('^[A-Za-z0-9_-]+$')]
    [string]$ArtifactLabel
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
# Size the byte window for the widest instruction encoding. The row comparison
# below accounts for shorter encodings on x86-64, Thumb and RISC-V.
$addressWidth = if ($Architecture -eq "x86-64") { 16 } else { 4 }
$stopAddress = $Address + ($InstructionCount * $addressWidth)
$stamp = $Address.ToString("X")
if ($ArtifactLabel) {
    $stamp = $ArtifactLabel + "-" + $stamp
}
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
$objdumpTool = $WslObjdump
if (-not $objdumpTool) {
    $toolNames = switch ($Architecture) {
        "arm64" { "aarch64-linux-gnu-objdump" }
        { $_ -in @("arm32", "arm32-thumb") } {
            "arm-linux-gnueabihf-objdump"
            "arm-none-eabi-objdump"
        }
        "riscv" {
            "riscv64-linux-gnu-objdump"
            "riscv64-unknown-elf-objdump"
        }
    }
    foreach ($name in (@($toolNames | Where-Object { $_ }) + @("objdump"))) {
        $resolvedTool = & wsl.exe -- which $name
        if ($LASTEXITCODE -eq 0 -and $resolvedTool) {
            $objdumpTool = $resolvedTool.Trim()
            break
        }
    }
}
if ([string]::IsNullOrWhiteSpace($objdumpTool)) {
    throw "No GNU objdump was found in WSL"
}

Push-Location $repoRoot
try {
    $tigrCommand = if ($Architecture -eq "arm32-thumb") { "disasm-thumb" } else { "disasm" }
    & (Join-Path $repoRoot "out\tigrrev.exe") $tigrCommand $resolvedInput `
        $FileOffset $InstructionCount $Address | Out-File `
        -LiteralPath $tigrOutput -Encoding utf8
    if ($LASTEXITCODE -ne 0) {
        exit $LASTEXITCODE
    }

    $objdumpArgs = @("-d", "--section=.text")
    if ($Architecture -eq "arm32-thumb") {
        $objdumpArgs += @("-M", "force-thumb")
    }
    $objdumpArgs += @(("--start-address=" + $Address),
                      ("--stop-address=" + $stopAddress), "--", $wslInput)
    & wsl.exe -- $objdumpTool @objdumpArgs | Out-File `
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
        if (($Architecture -eq "arm32" -or $Architecture -eq "arm32-thumb" -or $Architecture -eq "arm64" -or $Architecture -eq "riscv") -and $line -match '^\s*([0-9a-fA-F]+):\s+(?:(?=[0-9a-fA-F]*[0-9])[0-9a-fA-F]{2,8}\s+)+(\S+)(?:\s+(.*))?$') {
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
            $objdumpMnemonic = $matches[2].ToLowerInvariant()
            $operandIndex = 3
            $objdumpOperands = if ($null -eq $matches[$operandIndex]) { "" } else { $matches[$operandIndex].Trim() }
            if ($Architecture -eq "x86-64" -and $objdumpMnemonic -match '^rex(?:\.[a-z]+)?$' -and $objdumpOperands -ne "") {
                $prefixParts = $objdumpOperands -split '\s+', 2
                $objdumpMnemonic = $prefixParts[0].ToLowerInvariant()
                $objdumpOperands = if ($prefixParts.Count -gt 1) { $prefixParts[1] } else { "" }
            }
            $objdumpRows += [pscustomobject]@{
                Address = $objdumpAddress
                Mnemonic = $objdumpMnemonic
                Operands = $objdumpOperands
            }
        }
    }
    if ($StrictCount -and $tigrRows.Count -ne $InstructionCount) {
        throw ("strict instruction count mismatch: requested=" + $InstructionCount + " tigrrev=" + $tigrRows.Count)
    }
    $variableWidth = $Architecture -in @("x86-64", "arm32-thumb", "riscv")
    if ($StrictCount -and $variableWidth) {
        # Retain every reference row through the requested window's final
        # instruction address so insertions and gaps still cause a mismatch.
        $lastTigrAddress = $tigrRows[$tigrRows.Count - 1].Address
        $objdumpRows = @($objdumpRows | Where-Object {
            $_.Address -le $lastTigrAddress
        })
    } elseif (-not $StrictCount -and $variableWidth -and
            $objdumpRows.Count -gt $tigrRows.Count) {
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
        if ($Architecture -eq "arm32" -or $Architecture -eq "arm32-thumb") {
            # GNU objdump decorates conditional ARM mnemonics (beq, blxne),
            # while the baseline decoder keeps the condition in operands.
            $arm32TigrMnemonic = $tigrRows[$index].Mnemonic
            $arm32ObjdumpMnemonic = $objdumpRows[$index].Mnemonic
            if ($Architecture -eq "arm32-thumb") {
                $arm32ObjdumpMnemonic = $arm32ObjdumpMnemonic -replace '^(b(?:[a-z]{2})?)\.n$', '$1'
                $aliasMatch = $aliasMatch -or ($arm32TigrMnemonic -eq $arm32ObjdumpMnemonic)
                $aliasMatch = $aliasMatch -or ($arm32TigrMnemonic -in @("mov", "add", "sub") -and
                    $arm32ObjdumpMnemonic -eq ($arm32TigrMnemonic + "s"))
            }
            if ($arm32TigrMnemonic -match '^([a-z]+)\.(eq|ne|cs|cc|mi|pl|vs|vc|hi|ls|ge|lt|gt|le)$' -and
                    $arm32ObjdumpMnemonic -eq ($Matches[1] + $Matches[2])) {
                $aliasMatch = $true
            }
        }
        if ($Architecture -eq "x86-64") {
            $aliasMatch = $aliasMatch -or (($tigrRows[$index].Mnemonic -eq "call_indirect" -or $tigrRows[$index].Mnemonic -eq "jmp_indirect") -and ($objdumpRows[$index].Mnemonic -eq "call" -or $objdumpRows[$index].Mnemonic -eq "jmp")) -or ($tigrRows[$index].Mnemonic -eq "cmp" -and ($objdumpRows[$index].Mnemonic -eq "cmpl" -or $objdumpRows[$index].Mnemonic -eq "cmpq" -or $objdumpRows[$index].Mnemonic -eq "cmpw" -or $objdumpRows[$index].Mnemonic -eq "cmpb"))
            $aliasMatch = $aliasMatch -or ($tigrRows[$index].Mnemonic -eq "movsxd" -and $objdumpRows[$index].Mnemonic -eq "movslq")
            $x86BaseMnemonics = @("mov", "add", "sub", "lea", "cmp", "test", "and", "or", "xor", "push", "pop", "imul", "shl", "shr", "sar", "nop")
            foreach ($x86BaseMnemonic in $x86BaseMnemonics) {
                if ($tigrRows[$index].Mnemonic -eq $x86BaseMnemonic -and $objdumpRows[$index].Mnemonic -match ("^" + $x86BaseMnemonic + "[bwlq]$")) {
                    $aliasMatch = $true
                }
            }
        }
        if ($Architecture -eq "riscv") {
            $riscvMnemonic = $tigrRows[$index].Mnemonic
            $referenceMnemonic = $objdumpRows[$index].Mnemonic
            if ($riscvMnemonic -match '^c\.(nop|addi|li|lui|mv|add|addiw|subw|addw|sub|xor|or|and|slli|srli|srai|j|jal|beqz|bnez|lw|ld|sw|sd)(?:sp)?$') {
                $aliasMatch = $aliasMatch -or ($Matches[1] -eq $referenceMnemonic)
            }
            $aliasMatch = $aliasMatch -or ($riscvMnemonic -eq 'call' -and $referenceMnemonic -eq 'jal')
            $aliasMatch = $aliasMatch -or ($riscvMnemonic -eq 'c.addi16sp' -and $referenceMnemonic -eq 'addi')
            $aliasMatch = $aliasMatch -or ($riscvMnemonic -in @('addiw', 'c.addiw') -and
                $referenceMnemonic -eq 'sext.w' -and $tigrRows[$index].Operands -match ', #0$')
            if ($riscvMnemonic -eq 'addi') {
                $aliasMatch = $aliasMatch -or ($referenceMnemonic -eq 'mv' -and
                    $tigrRows[$index].Operands -match ', #0$')
                $aliasMatch = $aliasMatch -or ($referenceMnemonic -eq 'li' -and
                    $tigrRows[$index].Operands -match '^x[0-9]+, x0, #-?[0-9]+$')
            }
            if ($riscvMnemonic -in @('beq', 'bne') -and
                    $tigrRows[$index].Operands -match '^x[0-9]+, x0, ') {
                $aliasMatch = $aliasMatch -or ($referenceMnemonic -eq ($riscvMnemonic + 'z'))
            }
        }
        if ($tigrRows[$index].Mnemonic -ne $objdumpRows[$index].Mnemonic -and -not $aliasMatch) {
            throw ("mnemonic mismatch at address " + $tigrRows[$index].Address + ": tigrrev=" + $tigrRows[$index].Mnemonic + " objdump=" + $objdumpRows[$index].Mnemonic)
        }
        if ($Architecture -eq "arm64" -and ($tigrRows[$index].Mnemonic -eq "mrs" -or $tigrRows[$index].Mnemonic -eq "msr") -and $tigrRows[$index].Operands -ne $objdumpRows[$index].Operands) {
            throw ("system-register operand mismatch at address " + $tigrRows[$index].Address + ": tigrrev=" + $tigrRows[$index].Operands + " objdump=" + $objdumpRows[$index].Operands)
        }
    }
    Write-Host ("instructions=" + $tigrRows.Count)
    Write-Host ("architecture=" + $Architecture + " strict_count=" + [string]$StrictCount)
    Write-Host "boundaries and mnemonics: match"
    if ($Architecture -eq "arm64") {
        Write-Host "system-register operands: match"
    }
    Write-Host ("tigrrev=" + $tigrOutput)
    Write-Host ("objdump=" + $objdumpOutput)
    Write-Host "comparison artifacts are local under work\external"
}
finally {
    Pop-Location
}
