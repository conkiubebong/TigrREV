param(
    [Parameter(Mandatory = $true)]
    [ValidatePattern('^[a-z0-9][a-z0-9-]{0,63}$')]
    [string]$Id
)

$ErrorActionPreference = "Stop"
$repoRoot = Split-Path -Parent $PSScriptRoot

function Invoke-PatternCommand {
    param([string]$Command, [string[]]$Arguments)
    & $Command @Arguments
    if ($LASTEXITCODE -ne 0) {
        throw ("exit " + $LASTEXITCODE + " from " + $Command +
            " " + ($Arguments -join " "))
    }
}

function Assert-I64 {
    param($Value)
    [long]$number = 0
    if ($Value -isnot [string] -or $Value -notmatch '^-?(0|[1-9][0-9]*)$' -or
            -not [long]::TryParse($Value, [ref]$number)) {
        throw "expected a signed 64-bit decimal string"
    }
}

Push-Location $repoRoot
try {
    $record = Get-Content -LiteralPath "knowledge/verified-patterns/$Id.json" -Raw |
        ConvertFrom-Json
    if ($record.schema -ne "tigrstudio-semantic-pattern/1" -or $record.id -cne $Id -or
            $record.architecture -ne "aarch64" -or
            $record.verification.method -ne "differential") {
        throw "expected an AArch64 differential record with the matching id"
    }
    if ($record.fixture -notmatch '^tests/fixtures/[a-z0-9-]+\.s$' -or
            $record.function -notmatch '^[A-Za-z_][A-Za-z0-9_]*$' -or
            $record.regression -notmatch '^tests/[a-z0-9_]+\.tg$' -or
            $record.replay -notmatch '^docs/architecture/[a-z0-9-]+\.md$') {
        throw "invalid source, regression, replay or symbol reference"
    }
    foreach ($source in @($record.fixture, $record.regression, $record.replay)) {
        Invoke-PatternCommand git @("ls-files", "--error-unmatch", "--", $source) |
            Out-Null
    }
    foreach ($field in @($record.claim, $record.inputDomain, $record.observation,
                        $record.verification.original, $record.verification.candidate)) {
        if ($field -isnot [string] -or [string]::IsNullOrWhiteSpace($field)) {
            throw "record is missing a required description"
        }
    }
    $count = [int]$record.objectWindow.instructions
    $offset = [long]$record.objectWindow.fileOffset
    $address = [long]$record.objectWindow.address
    if ($count -lt 1 -or $count -gt 65536 -or $offset -lt 0 -or $address -lt 0) {
        throw "invalid object window"
    }
    $cases = @($record.verification.cases)
    if (-not $record.verification.cases -or -not $record.assumptions -or
            -not $record.limitations) {
        throw "record must state assumptions, limitations and at least one case"
    }
    $arity = @($cases[0].args).Count
    if ($arity -gt 4) { throw "case arity exceeds the packaging ABI" }
    foreach ($case in $cases) {
        if ($case.args -isnot [array] -or @($case.args).Count -ne $arity) {
            throw "case argument counts must match"
        }
        foreach ($value in $case.args) { Assert-I64 $value }
        Assert-I64 $case.result
    }

    $wslRoot = (Invoke-PatternCommand wsl.exe @("--", "wslpath", "-a",
        $repoRoot.Replace("\", "/"))).Trim()
    $runId = [guid]::NewGuid().ToString("N").Substring(0, 12)
    $work = "work/semantic-patterns/$Id-$runId"
    $wslWork = "$wslRoot/$work"
    New-Item -ItemType Directory -Force -Path $work, "out" | Out-Null
    Invoke-PatternCommand daomai @("run", "--strict", "--path", ".", $record.regression)
    Invoke-PatternCommand daomai @("build", "--strict", "--release",
        "cli/main.tg", "--path", ".", "-o", ".\out\tigrrev.exe")
    Invoke-PatternCommand wsl.exe @("--", "aarch64-linux-gnu-as", "-o",
        "$wslWork/original.o", "$wslRoot/$($record.fixture)")
    Invoke-PatternCommand wsl.exe @("--", "aarch64-linux-gnu-ld", "-static",
        "-o", "$wslWork/original", "$wslWork/original.o")
    Invoke-PatternCommand wsl.exe @("--", "qemu-aarch64", "$wslWork/original")

    & .\tools\compare-objdump.ps1 -StrictCount -Architecture arm64 `
        -InputPath "$work/original.o" -FileOffset $offset -Address $address `
        -InstructionCount $count -ArtifactLabel "$Id-$runId"
    if ($LASTEXITCODE -ne 0) { throw "objdump comparison failed" }

    $symbol = $record.function
    $source = "$work/candidate.tg"
    $export = @(Invoke-PatternCommand ".\out\tigrrev.exe" @("decompile-name",
        "$work/original", $symbol, $source))
    $export | Write-Host
    if (-not ($export -match '^exported=.* complete=True warnings=0$') -or
            -not (Test-Path -LiteralPath $source -PathType Leaf)) {
        throw "candidate evidence is incomplete"
    }
    & .\tools\package-tigr-candidate.ps1 -CandidatePath $source `
        -FunctionName $symbol -Arity $arity -ProjectDir "$work/candidate-project" `
        -OutputPath "$work/candidate.so"
    if ($LASTEXITCODE -ne 0) { throw "candidate packaging failed" }

    # Build the pure-Tigr ABI harness (native, FFI) once and reuse it for every case.
    $harnessBin = "/tmp/tigrrev-abi-$runId"
    Invoke-PatternCommand wsl.exe @("--", "bash", "-lc",
        "cd '$wslRoot' && daomai build tools/candidate_abi_harness.tg " +
        "--path modules/tigr_process --path modules/tigr_posix -o '$harnessBin'")

    foreach ($case in $cases) {
        $arguments = if ($arity -gt 0) { $case.args -join "," } else { "-" }
        Invoke-PatternCommand wsl.exe @("--", $harnessBin, "$wslWork/candidate.so",
            $symbol, $case.result, "tigrrev-i64/1:${symbol}:$arity", [string]$arity,
            $arguments)
    }
    Write-Host "semantic pattern: ok id=$Id sampled_cases=$($cases.Count) work=$work"
} finally {
    Pop-Location
}
