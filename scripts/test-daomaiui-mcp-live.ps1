param(
    [switch]$KeepArtifacts
)

$ErrorActionPreference = "Stop"
$repoRoot = Split-Path -Parent $PSScriptRoot

function Assert-HttpStatus {
    param(
        [string]$Uri,
        [string]$Method,
        [hashtable]$Headers,
        [int]$Expected
    )
    $actual = 0
    try {
        $response = Invoke-WebRequest -Uri $Uri -Method $Method -Headers $Headers -UseBasicParsing -TimeoutSec 2
        $actual = [int]$response.StatusCode
    } catch {
        if ($null -ne $_.Exception.Response) {
            $actual = [int]$_.Exception.Response.StatusCode.value__
        } else {
            throw
        }
    }
    if ($actual -ne $Expected) {
        throw "HTTP $Method $Uri expected $Expected, got $actual"
    }
}

function Invoke-McpStdio {
    param(
        [string]$Executable,
        [string]$Payload
    )
    $start = New-Object System.Diagnostics.ProcessStartInfo
    $start.FileName = $Executable
    $start.Arguments = "18765 tigrrev-test"
    $start.UseShellExecute = $false
    $start.CreateNoWindow = $true
    $start.RedirectStandardInput = $true
    $start.RedirectStandardOutput = $true
    $start.RedirectStandardError = $true
    $mcp = New-Object System.Diagnostics.Process
    $mcp.StartInfo = $start
    $mcp.Start() | Out-Null
    try {
        $mcp.StandardInput.Write($Payload)
        $mcp.StandardInput.Close()
        $text = $mcp.StandardOutput.ReadToEnd()
        $errorText = $mcp.StandardError.ReadToEnd()
        $mcp.WaitForExit(10000)
        return [pscustomobject]@{ Text = $text; Error = $errorText }
    } finally {
        if (-not $mcp.HasExited) { $mcp.Kill() }
    }
}

Push-Location $repoRoot
try {
    & (Join-Path $repoRoot "scripts\prepare-daomaiui-compat.ps1")
    if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }

    $debugOut = "out\tigrrev-ui-debug-live.exe"
    $mcpOut = "out\daomaiui-mcp-live.exe"
    & daomai build --strict --features mcp apps\desktop\ui_debug_smoke.tg --path . --path modules\tigr_winsock --path modules\tigr_daomaiui --path modules\tigr_json -o $debugOut
    if ($LASTEXITCODE -ne 0) { exit 1 }
    & daomai build --strict --features mcp apps\desktop\mcp_main.tg --path . --path modules\tigr_winsock --path modules\tigr_daomaiui --path modules\tigr_json -o $mcpOut
    if ($LASTEXITCODE -ne 0) { exit 1 }

    $debugStdout = Join-Path $repoRoot "out\ui-debug-live.stdout"
    $debugStderr = Join-Path $repoRoot "out\ui-debug-live.stderr"
    $debug = Start-Process -FilePath (Join-Path $repoRoot $debugOut) -PassThru -WindowStyle Hidden -RedirectStandardOutput $debugStdout -RedirectStandardError $debugStderr
    try {
        $ready = $false
        for ($attempt = 0; $attempt -lt 100; $attempt++) {
            Start-Sleep -Milliseconds 50
            try {
                $health = Invoke-RestMethod -Uri "http://127.0.0.1:18765/health" -Headers @{ Authorization = "Bearer tigrrev-test" } -TimeoutSec 2
                if ($health.ok -eq $true) { $ready = $true; break }
            } catch { }
            if ($debug.HasExited) { break }
        }
        if (-not $ready) { throw "live DaoMaiUI debug app did not become ready" }

        Assert-HttpStatus "http://127.0.0.1:18765/snapshot" "GET" @{ Authorization = "Bearer wrong-token" } 401
        Assert-HttpStatus "http://127.0.0.1:18765/snapshot" "GET" @{ Authorization = "Bearer tigrrev-test"; Host = "evil.example" } 403
        Assert-HttpStatus "http://127.0.0.1:18765/snapshot" "POST" @{ Authorization = "Bearer tigrrev-test" } 405
        Write-Host "DaoMaiUI HTTP auth/method guards: ok"

        foreach ($tool in @("ui.inspect_tree", "ui_snapshot", "ui.accessibility_tree")) {
            $payload = "{""jsonrpc"":""2.0"",""id"":1,""method"":""initialize"",""params"":{""protocolVersion"":""2025-06-18""}}`n"
            $payload += "{""jsonrpc"":""2.0"",""id"":2,""method"":""tools/list"",""params"":{}}`n"
            $payload += "{""jsonrpc"":""2.0"",""id"":3,""method"":""tools/call"",""params"":{""name"":""$tool"",""arguments"":{}}}`n"
            $result = Invoke-McpStdio (Join-Path $repoRoot $mcpOut) $payload
            $text = $result.Text
            $errorText = $result.Error
            if ($text -notmatch '"serverInfo"' -or $text -notmatch [regex]::Escape($tool) -or $text -notmatch 'readOnlyHint') {
                throw "MCP tools/call failed for ${tool}: $errorText output=$text"
            }
            if (($tool -eq "ui.inspect_tree" -or $tool -eq "ui_snapshot") -and $text -notmatch 'widgets') {
                throw "snapshot tools/call did not return widgets: $text"
            }
            if (($tool -eq "ui.inspect_tree" -or $tool -eq "ui_snapshot") -and $text -notmatch 'RE Skills') {
                throw "snapshot tools/call did not expose the RE skill panel"
            }
            if (($tool -eq "ui.inspect_tree" -or $tool -eq "ui_snapshot") -and
                ($text -notmatch 'Architecture slice' -or $text -notmatch 'arm64')) {
                throw "snapshot tools/call did not expose the selected Mach-O architecture"
            }
            if ($tool -eq "ui.accessibility_tree" -and $text -notmatch 'tigr-ui-accessibility/1') {
                throw "accessibility tools/call did not return the accessibility schema: $text"
            }
            Write-Host ("MCP tools/call " + $tool + ": ok")
        }
        Write-Host "DaoMaiUI live MCP tools/call: ok"

        $unknown = Invoke-McpStdio (Join-Path $repoRoot $mcpOut) ('{"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"unknown.tool","arguments":{}}}' + "`n")
        if ($unknown.Text -notmatch '"code":-32602') {
            throw "unknown MCP tool was not rejected: $($unknown.Text)"
        }
        $malformed = Invoke-McpStdio (Join-Path $repoRoot $mcpOut) ('{not-json' + "`n")
        if ($malformed.Text -notmatch '"code":-32700') {
            throw "malformed MCP JSON was not rejected: $($malformed.Text)"
        }
        $oversizedLine = ('x' * 65537) + "`n"
        $oversized = Invoke-McpStdio (Join-Path $repoRoot $mcpOut) $oversizedLine
        if ($oversized.Text -notmatch '"code":-32700' -or $oversized.Text -notmatch 'frame too long') {
            throw "oversized MCP frame was not rejected"
        }
        Write-Host "DaoMaiUI MCP malformed/tool/frame guards: ok"
    } finally {
        if (-not $debug.HasExited) { Stop-Process -Id $debug.Id -Force }
    }
} finally {
    if (-not $KeepArtifacts) {
        Remove-Item -LiteralPath (Join-Path $repoRoot "out\ui-debug-live.stdout") -Force -ErrorAction SilentlyContinue
        Remove-Item -LiteralPath (Join-Path $repoRoot "out\ui-debug-live.stderr") -Force -ErrorAction SilentlyContinue
    }
    Pop-Location
}
