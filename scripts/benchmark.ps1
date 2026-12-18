param(
    [Parameter(Mandatory = $true)]
    [string]$InputPath,
    [int]$Iterations = 3,
    [string]$Section = "",
    [long]$AnalysisLimit = 0,
    [switch]$IncludeCallgraph,
    [long]$FunctionAddress = -1,
    [long]$DisasmOffset = -1,
    [int]$DisasmCount = 0,
    [int]$EngineByteCount = 0,
    [string]$OutputPath = ""
)

$ErrorActionPreference = "Stop"
if ($Iterations -lt 1 -or $Iterations -gt 100) {
    throw "Iterations must be between 1 and 100"
}
if ($AnalysisLimit -lt 0 -or $AnalysisLimit -gt 67108864) {
    throw "AnalysisLimit must be between 0 and 67108864 bytes (64 MiB)"
}
if ($FunctionAddress -lt -1) { throw "FunctionAddress must be nonnegative when supplied" }
if ($EngineByteCount -lt 0 -or $EngineByteCount -gt 4096 -or
        ($EngineByteCount -gt 0 -and $FunctionAddress -lt 0)) {
    throw "EngineByteCount requires FunctionAddress and must be between 1 and 4096 bytes when supplied"
}
if ($DisasmOffset -lt -1 -or $DisasmCount -lt 0 -or $DisasmCount -gt 4096 -or
        (($DisasmOffset -ge 0) -ne ($DisasmCount -gt 0))) {
    throw "DisasmOffset and DisasmCount must be paired with a nonnegative offset and 1 to 4096 instructions"
}

$repoRoot = Split-Path -Parent $PSScriptRoot
$resolvedInput = (Resolve-Path -LiteralPath $InputPath -ErrorAction Stop).Path
$cli = Join-Path $repoRoot "out\tigrrev.exe"
if (-not (Test-Path -LiteralPath $cli -PathType Leaf)) {
    throw "native CLI is missing: $cli"
}

$hash = (Get-FileHash -LiteralPath $resolvedInput -Algorithm SHA256).Hash
$cliHash = (Get-FileHash -LiteralPath $cli -Algorithm SHA256).Hash
$inputBytes = (Get-Item -LiteralPath $resolvedInput).Length
if ($DisasmOffset -ge $inputBytes) { throw "DisasmOffset must be inside the input" }
$report = @(& $cli inspect $resolvedInput)
if ($LASTEXITCODE -ne 0) { throw "Could not inspect the benchmark input" }
$format = ($report | Where-Object { $_ -cmatch '^format=' } | Select-Object -First 1) -replace '^format=', ''
$machine = ($report | Where-Object { $_ -cmatch '^machine=' } | Select-Object -First 1) -replace '^machine=', ''
$commands = @()
$commands += ,@("inspect", $resolvedInput)
$commands += ,@("symbols", $resolvedInput)
$commands += ,@("strings", $resolvedInput, "5")
$commands += ,@("jni", $resolvedInput)
if ($IncludeCallgraph) {
    $graphLimit = if ($AnalysisLimit -gt 0) { $AnalysisLimit } else { 8388608 }
    $commands += ,@("callgraph", $resolvedInput, [string]$graphLimit)
}
if ($Section -ne "") {
    if ($AnalysisLimit -gt 0) {
        $commands += ,@("analyze-section", $resolvedInput, $Section,
                        [string]$AnalysisLimit)
    } else {
        $commands += ,@("analyze-section", $resolvedInput, $Section)
    }
}
if ($DisasmCount -gt 0) {
    $window = @("disasm", $resolvedInput, [string]$DisasmOffset, [string]$DisasmCount)
    if ($FunctionAddress -ge 0) { $window += [string]$FunctionAddress }
    $commands += ,$window
}
if ($FunctionAddress -ge 0) {
    $addressText = [string]$FunctionAddress
    if ($format -ceq "DEX") {
        $commands += ,@("dex-cfg", $resolvedInput, $addressText)
        $commands += ,@("dex-ir", $resolvedInput, $addressText)
    }
    $commands += ,@("decompile", $resolvedInput, $addressText)
}

function New-BenchmarkRow([string]$label, [string]$executableHash, [double[]]$samples,
                          [bool]$engine = $false, [string]$compiler = "") {
    [pscustomobject]@{
        Command = $label
        Iterations = $samples.Count
        InputSha256 = $hash
        InputBytes = $inputBytes
        InputFormat = $format
        InputMachine = $machine
        ExecutableSha256 = $executableHash
        Target = "windows-x64"
        Section = $(if ($label -eq "analyze-section") { $Section })
        AnalysisLimit = $(if ($label -eq "callgraph") { $graphLimit } elseif ($label -eq "analyze-section") { $AnalysisLimit })
        FunctionAddress = $(if ($engine -or ($FunctionAddress -ge 0 -and $label -in @("disasm", "dex-cfg", "dex-ir", "decompile"))) { $FunctionAddress })
        DisasmOffset = $(if ($label -eq "disasm") { $DisasmOffset })
        DisasmCount = $(if ($label -eq "disasm") { $DisasmCount })
        MinMs = [math]::Round((($samples | Measure-Object -Minimum).Minimum), 3)
        AvgMs = [math]::Round((($samples | Measure-Object -Average).Average), 3)
        MaxMs = [math]::Round((($samples | Measure-Object -Maximum).Maximum), 3)
        EngineByteCount = $(if ($engine) { $EngineByteCount })
        Compiler = $(if ($engine) { $compiler })
        BuildMode = $(if ($engine) { "release" })
    }
}

function Measure-EngineWindow {
    $compilerVersion = (& daomai --version | Out-String).Trim()
    if ($LASTEXITCODE -ne 0 -or $compilerVersion -eq "") { throw "Could not identify DaoMai" }
    $benchmarkRoot = Join-Path $repoRoot "work\benchmarks"
    New-Item -ItemType Directory -Force -Path $benchmarkRoot | Out-Null
    $program = Join-Path $benchmarkRoot "engine-benchmark.exe"
    Push-Location $repoRoot
    try {
        $buildLog = & daomai build --strict --release apps\cli\engine_benchmark.tg --path . -o $program
        if ($LASTEXITCODE -ne 0) { throw "Engine benchmark build failed: $buildLog" }
    } finally {
        Pop-Location
    }
    $programHash = (Get-FileHash -LiteralPath $program -Algorithm SHA256).Hash
    $output = & $program $resolvedInput $FunctionAddress $EngineByteCount $Iterations
    if ($LASTEXITCODE -ne 0) { throw "Engine benchmark failed: $output" }
    $samples = [ordered]@{ inspect = @(); 'decode-lift' = @(); cfg = @(); ssa = @(); render = @() }
    foreach ($line in $output) {
        if ($line -cnotmatch '^(inspect|decode-lift|cfg|ssa|render)_us=([0-9]+)$') {
            throw "Invalid engine benchmark measurement: $line"
        }
        $samples[$Matches[1]] += [long]$Matches[2] / 1000.0
    }
    if ((Get-FileHash -LiteralPath $program -Algorithm SHA256).Hash -cne $programHash) {
        throw "The engine benchmark executable changed during measurement"
    }
    foreach ($phase in $samples.Keys) {
        if ($samples[$phase].Count -ne $Iterations) { throw "Incomplete engine phase: $phase" }
        New-BenchmarkRow "engine-$phase" $programHash $samples[$phase] $true $compilerVersion
    }
}

$engineRows = @()
if ($EngineByteCount -gt 0) { $engineRows = @(Measure-EngineWindow) }
$rows = @()
foreach ($command in $commands) {
    $samples = @()
    for ($iteration = 0; $iteration -lt $Iterations; $iteration++) {
        $watch = [System.Diagnostics.Stopwatch]::StartNew()
        & $cli @command *> $null
        $exitCode = $LASTEXITCODE
        $watch.Stop()
        if ($exitCode -ne 0) {
            throw ("benchmark command failed: " + $command[0] + " exit=" + $exitCode)
        }
        $samples += $watch.Elapsed.TotalMilliseconds
    }
    $rows += New-BenchmarkRow $command[0] $cliHash $samples
}
$rows += $engineRows

if ((Get-FileHash -LiteralPath $resolvedInput -Algorithm SHA256).Hash -cne $hash -or
        (Get-FileHash -LiteralPath $cli -Algorithm SHA256).Hash -cne $cliHash) {
    throw "The input or benchmark executable changed during the benchmark"
}

if ($OutputPath -eq "") {
    $workRoot = Join-Path $repoRoot "work\benchmarks"
    New-Item -ItemType Directory -Force -Path $workRoot | Out-Null
    $stamp = Get-Date -Format "yyyyMMdd-HHmmss"
    $OutputPath = Join-Path $workRoot ("benchmark-" + $stamp + ".csv")
}
$parent = Split-Path -Parent $OutputPath
if ($parent -ne "") {
    New-Item -ItemType Directory -Force -Path $parent | Out-Null
}
$rows | Export-Csv -LiteralPath $OutputPath
Write-Host ("input=" + $resolvedInput)
Write-Host ("sha256=" + $hash)
$rows | Format-Table Command, Iterations, MinMs, AvgMs, MaxMs -AutoSize | Out-String | Write-Host
Write-Host ("results=" + $OutputPath)
Write-Host "benchmark artifacts are local and ignored by Git"
