param(
    [switch]$KeepArtifacts,
    [switch]$IncludeMcpServer
)

$repoRoot = Split-Path -Parent $PSScriptRoot
Push-Location $repoRoot
try {
    & (Join-Path $repoRoot "scripts\prepare-daomaiui-compat.ps1")
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    & daomai run --strict --features mcp --path . apps\desktop\ui_snapshot_smoke.tg
    if ($LASTEXITCODE -ne 0) { exit 1 }
    & daomai run --strict --features mcp --path . apps\desktop\ui_accessibility_smoke.tg
    if ($LASTEXITCODE -ne 0) { exit 1 }
    $comparisonOut = "out\tigrrev-comparison-worker-smoke.exe"
    & daomai build --strict --path . apps\desktop\comparison_worker_smoke.tg -o $comparisonOut
    if ($LASTEXITCODE -ne 0) { exit 1 }
    & (Join-Path $repoRoot $comparisonOut)
    if ($LASTEXITCODE -ne 0) { exit 1 }
    $analysisReportOut = "out\tigrrev-analysis-report-smoke.exe"
    & daomai build --strict --path . apps\desktop\analysis_report_smoke.tg -o $analysisReportOut
    if ($LASTEXITCODE -ne 0) { exit 1 }
    & (Join-Path $repoRoot $analysisReportOut)
    if ($LASTEXITCODE -ne 0) { exit 1 }
    $analysisOut = "out\tigrrev-analysis-worker-smoke.exe"
    & daomai build --strict --path . apps\desktop\analysis_worker_smoke.tg -o $analysisOut
    if ($LASTEXITCODE -ne 0) { exit 1 }
    & (Join-Path $repoRoot $analysisOut)
    if ($LASTEXITCODE -ne 0) { exit 1 }
    if (-not $IncludeMcpServer) {
        Write-Host "DaoMaiUI snapshot inspector: ok"
        exit 0
    }

    $debugOut = "out\tigrrev-ui-debug-smoke.exe"
    & daomai build --strict --features mcp apps\desktop\ui_debug_smoke.tg --path . --path modules\tigr_winsock --path modules\tigr_daomaiui --path modules\tigr_json -o $debugOut
    if ($LASTEXITCODE -ne 0) { exit 1 }

    $debugStdout = Join-Path $repoRoot "out\ui-debug-smoke.stdout"
    $debugStderr = Join-Path $repoRoot "out\ui-debug-smoke.stderr"
    $process = Start-Process -FilePath (Join-Path $repoRoot $debugOut) -PassThru -WindowStyle Hidden -RedirectStandardOutput $debugStdout -RedirectStandardError $debugStderr
    try {
        $snapshot = $null
        $accessibility = $null
        $lastError = ""
        for ($attempt = 0; $attempt -lt 80; $attempt++) {
            Start-Sleep -Milliseconds 50
            try {
                $snapshot = Invoke-RestMethod -Uri "http://127.0.0.1:18765/snapshot" -Headers @{ Authorization = "Bearer tigrrev-test" } -TimeoutSec 2
                $accessibility = Invoke-RestMethod -Uri "http://127.0.0.1:18765/accessibility-tree" -Headers @{ Authorization = "Bearer tigrrev-test" } -TimeoutSec 2
                break
            } catch {
                $lastError = $_.Exception.Message
            }
            if ($process.HasExited) { break }
        }
        if ($null -eq $snapshot) {
            if (Test-Path $debugStdout) { Write-Host (Get-Content $debugStdout -Raw) }
            if (Test-Path $debugStderr) { Write-Host (Get-Content $debugStderr -Raw) }
            throw "DaoMaiUI snapshot was not served: $lastError"
        }
        if ($snapshot.widgets.Count -le 0) { throw "snapshot contained no widgets" }
        if ($snapshot.texts.Count -le 0) { throw "snapshot contained no painted text" }
        if ($accessibility.schema -ne "tigr-ui-accessibility/1" -or $accessibility.nodes.Count -le 0) {
            throw "accessibility tree contract was incomplete"
        }

        if (-not $process.HasExited) { Stop-Process -Id $process.Id -Force }
        & (Join-Path $repoRoot "scripts\test-daomaiui-mcp-live.ps1")
        if ($LASTEXITCODE -ne 0) { throw "DaoMaiUI MCP contract gate failed" }
        Write-Host "DaoMaiUI debug inspector/MCP: ok"
    } finally {
        if (-not $process.HasExited) { Stop-Process -Id $process.Id -Force }
    }
} finally {
    if (-not $KeepArtifacts) {
        Remove-Item -LiteralPath (Join-Path $repoRoot "out\ui-debug-mcp.in") -Force -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath (Join-Path $repoRoot "out\ui-debug-mcp.out") -Force -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath (Join-Path $repoRoot "out\ui-debug-smoke.stdout") -Force -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath (Join-Path $repoRoot "out\ui-debug-smoke.stderr") -Force -ErrorAction SilentlyContinue
    }
    Pop-Location
}
