$ErrorActionPreference = "Stop"
$toolkitRoot = "E:\github\tigr-anything"
$serverPath = Join-Path $toolkitRoot "out\tigr-anything-mcp.exe"
if (-not (Test-Path -LiteralPath $serverPath -PathType Leaf)) {
    throw "tigr-anything MCP server is missing: $serverPath"
}

$start = New-Object System.Diagnostics.ProcessStartInfo
$start.FileName = $serverPath
$start.WorkingDirectory = $toolkitRoot
$start.UseShellExecute = $false
$start.CreateNoWindow = $true
$start.RedirectStandardInput = $true
$start.RedirectStandardOutput = $true
$start.RedirectStandardError = $true
$process = New-Object System.Diagnostics.Process
$process.StartInfo = $start
$process.Start() | Out-Null
try {
    function Send-Mcp([string]$json) {
        $process.StandardInput.WriteLine($json)
        $process.StandardInput.Flush()
        $line = $process.StandardOutput.ReadLine()
        if ($null -eq $line) { throw "compiler MCP closed stdout" }
        return ($line | ConvertFrom-Json)
    }

    $init = Send-Mcp '{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-06-18","clientInfo":{"name":"TigrREV","version":"1"},"capabilities":{}}}'
    if ($init.result.protocolVersion -ne "2025-06-18") { throw "compiler MCP initialize failed" }
    $process.StandardInput.WriteLine('{"jsonrpc":"2.0","method":"notifications/initialized"}')
    $process.StandardInput.Flush()
    $caps = Send-Mcp '{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"compiler_capabilities","arguments":{}}}'
    $value = $caps.result.structuredContent
    if ($value.mcp -ne $true -or $value.feature -ne "mcp" -or $value.server -ne "daomaiui.debug.mcp" -or $value.implies[0] -ne "ui-debug") {
        throw "compiler_capabilities contract was incomplete"
    }
    Write-Host "compiler_capabilities MCP contract: ok"
} finally {
    if (-not $process.HasExited) {
        $process.StandardInput.Close()
        if (-not $process.WaitForExit(2000)) { $process.Kill() }
    }
}
