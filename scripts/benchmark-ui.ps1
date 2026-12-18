param(
    [Parameter(Mandatory = $true)]
    [string]$InputPath,
    [int]$Iterations = 3,
    [string]$OutputPath = "",
    [switch]$IncludeAnalyzeReplay,
    [switch]$IncludeWorkerReplay
)

$ErrorActionPreference = "Stop"
if ($Iterations -lt 1 -or $Iterations -gt 100) {
    throw "Iterations must be between 1 and 100"
}
$repoRoot = Split-Path -Parent $PSScriptRoot
$resolvedInput = (Resolve-Path -LiteralPath $InputPath -ErrorAction Stop).Path
$hash = (Get-FileHash -LiteralPath $resolvedInput -Algorithm SHA256).Hash
$compilerVersion = (& daomai --version | Out-String).Trim()
if ($LASTEXITCODE -ne 0 -or $compilerVersion -eq "") { throw "Could not identify DaoMai" }
$rows = @()

function New-BenchmarkRow([string]$label, [string]$inputSha256,
                          [string]$executableSha256, [double[]]$samples,
                          [int[]]$pendingFrames = @()) {
    return [pscustomobject]@{
        Command = $label
        Iterations = $samples.Count
        InputSha256 = $inputSha256
        InputKind = $(if ($inputSha256) { "file" } else { "embedded fixture" })
        ExecutableSha256 = $executableSha256
        Target = "windows-x64"
        MinMs = [math]::Round((($samples | Measure-Object -Minimum).Minimum), 3)
        AvgMs = [math]::Round((($samples | Measure-Object -Average).Average), 3)
        MaxMs = [math]::Round((($samples | Measure-Object -Maximum).Maximum), 3)
        Compiler = $compilerVersion
        BuildMode = "release"
        MinPendingFrames = $(if ($pendingFrames.Count) { ($pendingFrames | Measure-Object -Minimum).Minimum })
        MaxPendingFrames = $(if ($pendingFrames.Count) { ($pendingFrames | Measure-Object -Maximum).Maximum })
    }
}

function Measure-Executable([string]$label, [string]$program,
                            [string[]]$arguments, [string]$inputSha256) {
    $executableSha256 = (Get-FileHash -LiteralPath $program -Algorithm SHA256).Hash
    $samples = @()
    for ($iteration = 0; $iteration -lt $Iterations; $iteration++) {
        $watch = [System.Diagnostics.Stopwatch]::StartNew()
        & $program @arguments *> $null
        $exitCode = $LASTEXITCODE
        $watch.Stop()
        if ($exitCode -ne 0) {
            throw ("UI benchmark command failed: " + $label + " exit=" + $exitCode)
        }
        $samples += $watch.Elapsed.TotalMilliseconds
    }
    if ((Get-FileHash -LiteralPath $program -Algorithm SHA256).Hash -cne $executableSha256) {
        throw "The UI benchmark executable changed during $label"
    }
    New-BenchmarkRow $label $inputSha256 $executableSha256 $samples
}

function Measure-AnalyzeReplay([string]$program, [bool]$worker) {
    $executableSha256 = (Get-FileHash -LiteralPath $program -Algorithm SHA256).Hash
    $samples = [ordered]@{ click = @(); model = @(); frame = @() }
    $replayArgs = @($resolvedInput)
    $prefix = "ui-analyze"
    if ($worker) {
        $samples = [ordered]@{ click = @(); 'first-frame' = @(); 'longest-pending-frame' = @(); 'result-frame' = @() }
        $replayArgs += '--worker'
        $prefix = "ui-worker"
    }
    $pendingFrames = @()
    for ($iteration = 0; $iteration -lt $Iterations; $iteration++) {
        $output = & $program @replayArgs
        if ($LASTEXITCODE -ne 0) { throw "Analyze replay failed: $output" }
        $timings = @{}
        $frames = 0
        foreach ($line in $output) {
            if ($worker -and $frames -eq 0 -and $line -cmatch '^pending_frames=([1-9][0-9]*)$') {
                $frames = [int]$Matches[1]
                continue
            }
            if ($line -cnotmatch '^([a-z-]+)_us=([0-9]+)$' -or
                    -not $samples.Contains($Matches[1]) -or $timings.ContainsKey($Matches[1])) {
                throw "Invalid Analyze replay measurement: $line"
            }
            $timings[$Matches[1]] = [long]$Matches[2]
        }
        if ($timings.Count -ne $samples.Count) {
            throw "Analyze replay timing phases are incomplete or inconsistent"
        }
        if ($worker) {
            if ($frames -eq 0 -or $timings['first-frame'] + $timings['result-frame'] -gt $timings.click -or
                    $timings['longest-pending-frame'] + $timings['result-frame'] -gt $timings.click) {
                throw "Invalid background Analyze replay timings"
            }
            $pendingFrames += $frames
        } elseif ($timings.model + $timings.frame -gt $timings.click) {
            throw "Analyze replay timing phases are inconsistent"
        }
        foreach ($phase in $timings.Keys) {
            $samples[$phase] += $timings[$phase] / 1000.0
        }
    }
    if ((Get-FileHash -LiteralPath $program -Algorithm SHA256).Hash -cne $executableSha256) {
        throw "The UI benchmark executable changed during the Analyze replay"
    }
    foreach ($phase in $samples.Keys) {
        New-BenchmarkRow "$prefix-$phase" $hash $executableSha256 $samples[$phase] $pendingFrames
    }
}

Push-Location $repoRoot
try {
    $benchmarkRoot = Join-Path $repoRoot "work\benchmarks"
    New-Item -ItemType Directory -Force -Path $benchmarkRoot | Out-Null
    $uiExecutable = Join-Path $benchmarkRoot "ui-smoke-benchmark.exe"
    $modelExecutable = Join-Path $benchmarkRoot "model-benchmark.exe"
    & daomai build --release apps\desktop\ui_smoke.tg --path . `
        -o $uiExecutable *> $null
    if ($LASTEXITCODE -ne 0) { throw "UI smoke build failed" }
    & daomai build --release apps\desktop\model_benchmark.tg --path . `
        -o $modelExecutable *> $null
    if ($LASTEXITCODE -ne 0) { throw "desktop model build failed" }
    $rows += Measure-Executable "ui-smoke" $uiExecutable @() ""
    $rows += Measure-Executable "desktop-model" $modelExecutable @($resolvedInput) $hash
    if ($IncludeAnalyzeReplay -or $IncludeWorkerReplay) {
        $replayExecutable = Join-Path $benchmarkRoot "ui-replay-benchmark.exe"
        & daomai build --strict --release apps\desktop\ui_replay_benchmark.tg --path . -o $replayExecutable
        if ($LASTEXITCODE -ne 0) { throw "Analyze replay build failed" }
        if ($IncludeAnalyzeReplay) { $rows += Measure-AnalyzeReplay $replayExecutable $false }
        if ($IncludeWorkerReplay) { $rows += Measure-AnalyzeReplay $replayExecutable $true }
    }
}
finally {
    Pop-Location
}

if ((Get-FileHash -LiteralPath $resolvedInput -Algorithm SHA256).Hash -cne $hash) {
    throw "The input changed during the UI benchmark"
}

if ($OutputPath -eq "") {
    $workRoot = Join-Path $repoRoot "work\benchmarks"
    New-Item -ItemType Directory -Force -Path $workRoot | Out-Null
    $stamp = Get-Date -Format "yyyyMMdd-HHmmss"
    $OutputPath = Join-Path $workRoot ("ui-benchmark-" + $stamp + ".csv")
}
$parent = Split-Path -Parent $OutputPath
if ($parent -ne "") { New-Item -ItemType Directory -Force -Path $parent | Out-Null }
$rows | Export-Csv -LiteralPath $OutputPath
Write-Host ("input=" + $resolvedInput)
Write-Host ("sha256=" + $hash)
$rows | Format-Table Command, Iterations, MinMs, AvgMs, MaxMs, MinPendingFrames, MaxPendingFrames -AutoSize | Out-String | Write-Host
Write-Host ("results=" + $OutputPath)
Write-Host "UI benchmark artifacts are local and ignored by Git"
