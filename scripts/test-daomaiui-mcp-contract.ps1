$ErrorActionPreference = "Stop"
$repoRoot = Split-Path -Parent $PSScriptRoot
Push-Location $repoRoot
try {
    & (Join-Path $repoRoot "scripts\prepare-daomaiui-compat.ps1")
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
    $mcpOut = "out\daomaiui-mcp.exe"
    & daomai build --strict --features mcp apps\desktop\mcp_main.tg --path . --path modules\tigr_winsock --path modules\tigr_daomaiui --path modules\tigr_json -o $mcpOut
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

    $inputPath = Join-Path $repoRoot "out\daomaiui-mcp-contract.in"
    $outputPath = Join-Path $repoRoot "out\daomaiui-mcp-contract.out"
    $payload = '{"jsonrpc":"2.0","id":2,"method":"tools/list","params":{}}' + "`n"
    [System.IO.File]::WriteAllText($inputPath, $payload)
    $start = New-Object System.Diagnostics.ProcessStartInfo
    $start.FileName = Join-Path $repoRoot $mcpOut
    $start.Arguments = "18765 tigrrev-test"
    $start.UseShellExecute = $false
    $start.CreateNoWindow = $true
    $start.RedirectStandardInput = $true
    $start.RedirectStandardOutput = $true
    $start.RedirectStandardError = $true
    $process = New-Object System.Diagnostics.Process
    $process.StartInfo = $start
    $process.Start() | Out-Null
    $process.StandardInput.Write($payload)
    $process.StandardInput.Close()
    try {
        $text = $process.StandardOutput.ReadToEnd()
        $errorText = $process.StandardError.ReadToEnd()
        $finished = $process.WaitForExit(5000)
        if ($text -eq "") { throw "DaoMaiUI MCP returned no stdio response" }
        foreach ($marker in @('ui.inspect_tree', 'ui_snapshot', 'ui.accessibility_tree', 'readOnlyHint')) {
            if ($text -notmatch [regex]::Escape($marker)) {
                throw "DaoMaiUI MCP contract missing: $marker response=$text stderr=$errorText"
            }
        }
        Write-Host "DaoMaiUI MCP tools/list contract: ok"
    } finally {
        if (-not $process.HasExited) { $process.Kill() }
    }
} finally {
    Remove-Item -LiteralPath (Join-Path $repoRoot "out\daomaiui-mcp-contract.in") -Force -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath (Join-Path $repoRoot "out\daomaiui-mcp-contract.out") -Force -ErrorAction SilentlyContinue
    Pop-Location
}
