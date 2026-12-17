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
    if (-not $IncludeMcpServer) {
        Write-Host "DaoMaiUI snapshot inspector: ok"
        exit 0
    }

    $debugOut = "out\tigrrev-ui-debug-smoke.exe"
    $mcpOut = "out\daomaiui-mcp.exe"
    & daomai build --strict --features mcp apps\desktop\ui_debug_smoke.tg --path . -o $debugOut
    if ($LASTEXITCODE -ne 0) { exit 1 }
    & daomai build --strict --features mcp modules\tigr_daomaiui\daomaiui\debug\mcp\main.tg --path . -o $mcpOut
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

        $inputPath = Join-Path $repoRoot "out\ui-debug-mcp.in"
        $outputPath = Join-Path $repoRoot "out\ui-debug-mcp.out"
        $mcpInput = @'
{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18"}}
{"jsonrpc":"2.0","id":2,"method":"tools/list","params":{}}
{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"ui.inspect_tree","arguments":{}}}
{"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"ui.accessibility_tree","arguments":{}}}
'@
        [System.IO.File]::WriteAllText($inputPath, $mcpInput)
        $mcp = Start-Process -FilePath (Join-Path $repoRoot $mcpOut) -ArgumentList "18765 tigrrev-test" -PassThru -WindowStyle Hidden -RedirectStandardInput $inputPath -RedirectStandardOutput $outputPath
        try {
            Start-Sleep -Milliseconds 300
            $mcpText = if (Test-Path $outputPath) { Get-Content $outputPath -Raw } else { "" }
            if ($mcpText -notmatch '"serverInfo"' -or $mcpText -notmatch 'ui.inspect_tree' -or $mcpText -notmatch 'ui.accessibility_tree' -or $mcpText -notmatch 'tigr-ui-accessibility/1') {
                throw "DaoMaiUI MCP handshake/tools response was incomplete"
            }
        } finally {
            if (-not $mcp.HasExited) { Stop-Process -Id $mcp.Id -Force }
        }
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
