param(
    [Parameter(Mandatory = $true)]
    [string]$InputPath,
    [int]$Iterations = 3,
    [string]$OutputPath = ""
)

$ErrorActionPreference = "Stop"
if ($Iterations -lt 1 -or $Iterations -gt 100) {
    throw "Iterations must be between 1 and 100"
}
$repoRoot = Split-Path -Parent $PSScriptRoot
$resolvedInput = (Resolve-Path -LiteralPath $InputPath -ErrorAction Stop).Path
$hash = (Get-FileHash -LiteralPath $resolvedInput -Algorithm SHA256).Hash
$rows = @()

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
    return [pscustomobject]@{
        Command = $label
        Iterations = $Iterations
        InputSha256 = $inputSha256
        InputKind = $(if ($inputSha256) { "file" } else { "embedded fixture" })
        ExecutableSha256 = $executableSha256
        Target = "windows-x64"
        MinMs = [math]::Round((($samples | Measure-Object -Minimum).Minimum), 3)
        AvgMs = [math]::Round((($samples | Measure-Object -Average).Average), 3)
        MaxMs = [math]::Round((($samples | Measure-Object -Maximum).Maximum), 3)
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
$rows | Format-Table -AutoSize | Out-String | Write-Host
Write-Host ("results=" + $OutputPath)
Write-Host "UI benchmark artifacts are local and ignored by Git"
