param(
    [Parameter(Mandatory = $true)] [string]$ArtifactDirectory
)

$ErrorActionPreference = "Stop"
if ([Runtime.InteropServices.RuntimeInformation]::OSArchitecture -ne [Runtime.InteropServices.Architecture]::X64) {
    throw "The Windows x64 portable CLI smoke requires an x64 host"
}

$source = Join-Path (Resolve-Path -LiteralPath $ArtifactDirectory).Path "tigrrev.exe"
$artifact = Get-Item -LiteralPath $source
if ($artifact.PSIsContainer -or $artifact.Length -le 0) { throw "Missing or empty Windows CLI artifact" }
$bytes = $artifact.Length
$hash = (Get-FileHash -LiteralPath $source -Algorithm SHA256).Hash.ToLowerInvariant()
$stage = Join-Path ([IO.Path]::GetTempPath()) ("TigrRev " + [char]0x7814 + " " + [Guid]::NewGuid().ToString("N"))
$executable = Join-Path $stage ("TigrRev " + [char]0x1EEF + " portable.exe")
$fixture = Join-Path $stage ("Byte " + [char]0x1EEF + " fixture.bin")
New-Item -ItemType Directory -Path $stage | Out-Null
try {
    Copy-Item -LiteralPath $source -Destination $executable
    if ((Get-FileHash -LiteralPath $executable -Algorithm SHA256).Hash.ToLowerInvariant() -cne $hash) {
        throw "Staged Windows CLI digest does not match the artifact"
    }
    $sample = [Text.Encoding]::ASCII.GetBytes("OUTSIDE" + [char]0 + "TIGRREV_PORTABLE" + [char]0 + "OTHER")
    [IO.File]::WriteAllBytes($fixture, $sample)

    $originalSearchPath = [Environment]::GetEnvironmentVariable("PATH", "Process")
    $systemSearchPath = [Environment]::SystemDirectory + [IO.Path]::PathSeparator + $env:SystemRoot
    Push-Location -LiteralPath $stage
    try {
        [Environment]::SetEnvironmentVariable("PATH", $systemSearchPath, "Process")
        $version = @(& $executable version)
        if ($LASTEXITCODE -ne 0 -or -not ($version -cmatch '^engine=[0-9]+\.[0-9]+$') -or
                -not ($version -cmatch '^plugin_sdk=[0-9]+\.[0-9]+$')) {
            throw "Windows portable CLI version check failed"
        }
        $report = @(& $executable inspect (Split-Path -Leaf $executable))
        if ($LASTEXITCODE -ne 0 -or $report -cnotcontains 'format=PE' -or
                $report -cnotcontains 'machine=x86-64' -or $report -cnotcontains 'bits=64') {
            throw "Windows portable CLI self-inspection failed"
        }
        $result = @(& $executable plugin (Split-Path -Leaf $fixture) strings --range 8 16)
        if ($LASTEXITCODE -ne 0 -or $result.Count -ne 2 -or
                $result[0] -cne 'plugin=strings lines=1 file_offset=8 byte_count=16' -or
                $result[1] -cne 'TIGRREV_PORTABLE') {
            throw "Windows portable CLI plugin output did not match"
        }
        $failure = @(& $executable plugin (Split-Path -Leaf $fixture) strings --range 8 999)
        if ($LASTEXITCODE -ne 1 -or $failure.Count -ne 1 -or
                $failure[0] -cne 'error=plugin byte range is outside the input: strings') {
            throw "Windows portable CLI did not reject the invalid byte range"
        }
    } finally {
        [Environment]::SetEnvironmentVariable("PATH", $originalSearchPath, "Process")
        Pop-Location
    }
    if ((Get-FileHash -LiteralPath $source -Algorithm SHA256).Hash.ToLowerInvariant() -cne $hash) {
        throw "Windows CLI artifact changed during the smoke test"
    }
} finally {
    foreach ($path in @($executable, $fixture)) {
        if (Test-Path -LiteralPath $path) { Remove-Item -LiteralPath $path -Force }
    }
    Remove-Item -LiteralPath $stage
}

[pscustomobject][ordered]@{
    schema = 1
    profile = "tigrrev-windows-portable/1"
    target = "windows-x64"
    role = "cli"
    file = "tigrrev.exe"
    sha256 = $hash
    bytes = $bytes
    host_os = "Windows"
    host_machine = "x86_64"
}
