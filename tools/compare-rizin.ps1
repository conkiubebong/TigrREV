param(
    [Parameter(Mandatory = $true)] [string]$InputPath,
    [Parameter(Mandatory = $true)] [long]$FileOffset,
    [Parameter(Mandatory = $true)] [long]$Address,
    [ValidateRange(1, 4096)] [int]$InstructionCount = 32,
    [ValidateRange(1, 100)] [int]$Iterations = 5,
    [string]$Rizin = "rizin"
)

$ErrorActionPreference = "Stop"
if ($FileOffset -lt 0 -or $Address -lt 0 -or $Address -gt ([long]::MaxValue - 65536)) {
    throw "FileOffset and Address must identify a nonnegative, bounded window"
}

$repoRoot = Split-Path -Parent $PSScriptRoot
$inputFile = Get-Item -LiteralPath $InputPath
if ($inputFile.PSIsContainer -or $FileOffset -ge $inputFile.Length) {
    throw "FileOffset must be inside the input binary"
}
$resolvedInput = $inputFile.FullName
$cli = Join-Path $repoRoot "out\tigrrev.exe"
$reference = (Get-Command $Rizin -CommandType Application).Source
$hash = (Get-FileHash -LiteralPath $resolvedInput -Algorithm SHA256).Hash
$cliHash = (Get-FileHash -LiteralPath $cli -Algorithm SHA256).Hash
$referenceHash = (Get-FileHash -LiteralPath $reference -Algorithm SHA256).Hash
$tigrVersion = @(& $cli version)
if ($LASTEXITCODE -ne 0) { throw "Could not query the native TigrRev CLI" }
$rizinVersion = @(& $reference -v)
if ($LASTEXITCODE -ne 0) { throw "Could not query the Rizin version" }
$tigrArgs = @("disasm", $resolvedInput, [string]$FileOffset, [string]$InstructionCount, [string]$Address)
$rizinArgs = @("-NN", "-q", "-e", "asm.pseudo=false", "-c", "pdj $InstructionCount @ $Address", $resolvedInput)

$decoded = @(& $cli @tigrArgs)
if ($LASTEXITCODE -ne 0) { throw "TigrRev disassembly failed" }
$referenceJson = @(& $reference @rizinArgs) -join "`n"
if ($LASTEXITCODE -ne 0) { throw "Rizin disassembly failed" }
$tigrRows = @(foreach ($line in $decoded) {
    if ($line -match '^\s*(\d+):\s+(\S+)') {
        [pscustomobject]@{ Address = [long]$Matches[1]; Mnemonic = $Matches[2].ToLowerInvariant() }
    }
})
$parsedReference = ConvertFrom-Json -InputObject $referenceJson
$rizinRows = @($parsedReference)

$runDirectory = Join-Path $repoRoot ("work\rizin-comparison\" + [Guid]::NewGuid().ToString("N"))
New-Item -ItemType Directory -Path $runDirectory | Out-Null
$decoded | Set-Content -LiteralPath (Join-Path $runDirectory "tigrrev.txt") -Encoding UTF8
$referenceJson | Set-Content -LiteralPath (Join-Path $runDirectory "rizin.json") -Encoding UTF8
Write-Host "comparison reports=$runDirectory"
if ($tigrRows.Count -ne $InstructionCount -or $rizinRows.Count -ne $InstructionCount) {
    throw "Expected $InstructionCount rows. TigrRev emitted $($tigrRows.Count), Rizin emitted $($rizinRows.Count)."
}

$expectedAddress = $Address
$reader = [IO.BinaryReader]::new([IO.File]::OpenRead($resolvedInput))
try {
    $reader.BaseStream.Position = $FileOffset
    for ($index = 0; $index -lt $InstructionCount; $index++) {
        $actual = $tigrRows[$index]
        $expected = $rizinRows[$index]
        $size = [int]$expected.size
        if ($size -lt 1 -or $size -gt 16 -or [long]$expected.offset -ne $expectedAddress -or
                $actual.Address -ne $expectedAddress) {
            throw "Instruction boundary mismatch at row $index (address $expectedAddress)"
        }
        $bytes = [BitConverter]::ToString($reader.ReadBytes($size)).Replace("-", "").ToLowerInvariant()
        if ($bytes.Length -ne 2 * $size -or $bytes -cne ([string]$expected.bytes).ToLowerInvariant()) {
            throw "Rizin bytes do not match the requested file window at address $expectedAddress"
        }
        $mnemonic = (([string]$expected.opcode).Trim() -split '\s+', 2)[0].ToLowerInvariant()
        if ($actual.Mnemonic -cne $mnemonic -or $mnemonic -match '^(invalid|illegal|udf|db|word|op_.*|\..*)$') {
            throw "Mnemonic mismatch or unknown instruction at address $expectedAddress (TigrRev=$($actual.Mnemonic), Rizin=$mnemonic)"
        }
        $expectedAddress += $size
    }
} finally {
    $reader.Dispose()
}

$tools = @(
    @{ Name = "TigrRev"; Executable = $cli; Arguments = $tigrArgs; Version = $tigrVersion -join " "; Hash = $cliHash; Samples = @() },
    @{ Name = "Rizin"; Executable = $reference; Arguments = $rizinArgs; Version = $rizinVersion -join " "; Hash = $referenceHash; Samples = @() }
)
$previousPreference = $ErrorActionPreference
try {
    # Windows PowerShell can turn redirected native stderr into an error record.
    $ErrorActionPreference = "Continue"
    for ($iteration = 0; $iteration -lt $Iterations; $iteration++) {
        for ($position = 0; $position -lt $tools.Count; $position++) {
            $tool = $tools[($iteration + $position) % $tools.Count]
            $program = $tool.Executable
            $arguments = $tool.Arguments
            $watch = [Diagnostics.Stopwatch]::StartNew()
            & $program @arguments *> $null
            $code = $LASTEXITCODE
            $watch.Stop()
            if ($code -ne 0) { throw "$($tool.Name) benchmark failed with exit code $code" }
            $tool.Samples += $watch.Elapsed.TotalMilliseconds
        }
    }
} finally {
    $ErrorActionPreference = $previousPreference
}
if ((Get-FileHash -LiteralPath $resolvedInput -Algorithm SHA256).Hash -cne $hash) {
    throw "The input changed during the comparison"
}
$summary = foreach ($tool in $tools) {
    if ((Get-FileHash -LiteralPath $tool.Executable -Algorithm SHA256).Hash -cne $tool.Hash) {
        throw "$($tool.Name) executable changed during the comparison"
    }
    $stats = $tool.Samples | Measure-Object -Minimum -Average -Maximum
    [pscustomobject]@{
        Tool = $tool.Name
        Version = $tool.Version
        ExecutableSha256 = $tool.Hash
        Target = "windows-x64"
        InputSha256 = $hash
        FileOffset = $FileOffset
        Address = $Address
        EndAddress = $expectedAddress
        Instructions = $InstructionCount
        Iterations = $Iterations
        MinMs = [math]::Round($stats.Minimum, 3)
        AvgMs = [math]::Round($stats.Average, 3)
        MaxMs = [math]::Round($stats.Maximum, 3)
    }
}
$summary | Export-Csv -NoTypeInformation -LiteralPath (Join-Path $runDirectory "summary.csv")
Write-Host "Instruction starts, reference bytes, and mnemonics match"
$summary | Format-Table Tool, Instructions, Iterations, MinMs, AvgMs, MaxMs
