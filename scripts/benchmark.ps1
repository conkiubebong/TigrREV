param(
    [Parameter(Mandatory = $true)]
    [string]$InputPath,
    [int]$Iterations = 3,
    [string]$Section = "",
    [long]$AnalysisLimit = 0,
    [switch]$IncludeCallgraph,
    [string]$OutputPath = ""
)

$ErrorActionPreference = "Stop"
if ($Iterations -lt 1 -or $Iterations -gt 100) {
    throw "Iterations must be between 1 and 100"
}
if ($AnalysisLimit -lt 0 -or $AnalysisLimit -gt 67108864) {
    throw "AnalysisLimit must be between 0 and 67108864 bytes (64 MiB)"
}

$repoRoot = Split-Path -Parent $PSScriptRoot
$resolvedInput = (Resolve-Path -LiteralPath $InputPath -ErrorAction Stop).Path
$cli = Join-Path $repoRoot "out\tigrrev.exe"
if (-not (Test-Path -LiteralPath $cli -PathType Leaf)) {
    throw "native CLI is missing: $cli"
}

$hash = (Get-FileHash -LiteralPath $resolvedInput -Algorithm SHA256).Hash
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

$rows = @()
foreach ($command in $commands) {
    $label = $command[0]
    $samples = @()
    for ($iteration = 0; $iteration -lt $Iterations; $iteration++) {
        $watch = [System.Diagnostics.Stopwatch]::StartNew()
        & $cli @command *> $null
        $exitCode = $LASTEXITCODE
        $watch.Stop()
        if ($exitCode -ne 0) {
            throw ("benchmark command failed: " + $label + " exit=" + $exitCode)
        }
        $samples += $watch.Elapsed.TotalMilliseconds
    }
    $rows += [pscustomobject]@{
        Command = $label
        Iterations = $Iterations
        InputSha256 = $hash
        MinMs = [math]::Round((($samples | Measure-Object -Minimum).Minimum), 3)
        AvgMs = [math]::Round((($samples | Measure-Object -Average).Average), 3)
        MaxMs = [math]::Round((($samples | Measure-Object -Maximum).Maximum), 3)
    }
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
$rows | Format-Table -AutoSize | Out-String | Write-Host
Write-Host ("results=" + $OutputPath)
Write-Host "benchmark artifacts are local and ignored by Git"
