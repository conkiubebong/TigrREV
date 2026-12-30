param([string]$WslBinutilsDirectory)

$ErrorActionPreference = "Stop"
$repoRoot = Split-Path -Parent $PSScriptRoot

function Invoke-Checked {
    param([string]$Command, [string[]]$Arguments)
    & $Command @Arguments
    if ($LASTEXITCODE -ne 0) {
        throw ("command failed with exit " + $LASTEXITCODE + ": " + $Command +
            " " + ($Arguments -join " "))
    }
}

function Get-BinutilsTool {
    param([string]$Name)
    if ($WslBinutilsDirectory) {
        return $WslBinutilsDirectory.TrimEnd("/") + "/riscv64-linux-gnu-" + $Name
    }
    return "riscv64-linux-gnu-" + $Name
}

$fixtures = @(
    @{
        Id = "mixed"; Symbol = "riscv_mixed"; Count = 6; Arity = 0
        Source = "acceptance-riscv.s"; Runner = "acceptance-riscv-runner.s"
        March = "rv64gc"; Address = 18; FileOffset = 82
        Cases = @(@{ Arguments = "-"; Result = "40" })
    }
    @{
        Id = "abi"; Symbol = "rv_difference"; Count = 2; Arity = 3
        Cases = @(
            @{ Arguments = "7,777,40"; Result = "33" }
            @{ Arguments = "-7,8,19"; Result = "26" }
            @{ Arguments = "100,-12,-5"; Result = "-105" }
        )
    }
    @{
        Id = "branch"; Symbol = "rv_equal"; Count = 5; Arity = 2
        Cases = @(
            @{ Arguments = "-12,-12"; Result = "-5" }
            @{ Arguments = "41,42"; Result = "36" }
        )
    }
    @{
        Id = "compressed-branch"; Symbol = "rv_compressed_branch"; Count = 5; Arity = 1
        March = "rv64gc"
        Cases = @(
            @{ Arguments = "0"; Result = "9" }
            @{ Arguments = "1"; Result = "7" }
            @{ Arguments = "-9223372036854775808"; Result = "7" }
        )
    }
    @{
        Id = "upper-lui"; Symbol = "rv_lui_negative"; Count = 2; Arity = 0
        Source = "acceptance-riscv-upper.s"; March = "rv64gc"
        Cases = @(@{ Arguments = "-"; Result = "-2147483648" })
    }
    @{
        Id = "upper-clui"; Symbol = "rv_clui_negative"; Count = 2; Arity = 0
        Source = "acceptance-riscv-upper.s"; March = "rv64gc"; Address = 8; FileOffset = 72
        Cases = @(@{ Arguments = "-"; Result = "-131072" })
    }
    @{
        Id = "overflow-add"; Symbol = "rv_overflow_add"; Count = 2; Arity = 2
        Source = "acceptance-riscv-overflow.s"
        Cases = @(
            @{ Arguments = "9223372036854775807,1"; Result = "-9223372036854775808" }
            @{ Arguments = "-9223372036854775808,-1"; Result = "9223372036854775807" }
            @{ Arguments = "4294967296,7"; Result = "4294967303" }
        )
    }
    @{
        Id = "overflow-addi-positive"; Symbol = "rv_overflow_addi_positive"; Count = 2; Arity = 1
        Source = "acceptance-riscv-overflow.s"; Address = 8; FileOffset = 72
        Cases = @(
            @{ Arguments = "9223372036854775807"; Result = "-9223372036854775808" }
            @{ Arguments = "9223372036854775806"; Result = "9223372036854775807" }
        )
    }
    @{
        Id = "overflow-addi-negative"; Symbol = "rv_overflow_addi_negative"; Count = 2; Arity = 1
        Source = "acceptance-riscv-overflow.s"; Address = 16; FileOffset = 80
        Cases = @(
            @{ Arguments = "-9223372036854775808"; Result = "9223372036854775807" }
            @{ Arguments = "-9223372036854775807"; Result = "-9223372036854775808" }
        )
    }
    @{
        Id = "overflow-sub"; Symbol = "rv_overflow_sub"; Count = 2; Arity = 2
        Source = "acceptance-riscv-overflow.s"; Address = 24; FileOffset = 88
        Cases = @(
            @{ Arguments = "9223372036854775807,-1"; Result = "-9223372036854775808" }
            @{ Arguments = "-9223372036854775808,1"; Result = "9223372036854775807" }
            @{ Arguments = "4294967296,7"; Result = "4294967289" }
        )
    }
    @{
        Id = "word"; Symbol = "rv_word"; Count = 8; Arity = 2
        March = "rv64gc"
        Cases = @(
            @{ Arguments = "0,0"; Result = "-12" }
            @{ Arguments = "9223372036854775807,-9223372036854775808"; Result = "8" }
            @{ Arguments = "-9223372036854775808,9223372036854775807"; Result = "11" }
            @{ Arguments = "0,2147483647"; Result = "-2147483637" }
        )
    }
    @{
        Id = "shift"; Symbol = "rv_shift"; Count = 12; Arity = 3
        March = "rv64gc"
        Cases = @(
            @{ Arguments = "0,0,0"; Result = "0" }
            @{ Arguments = "1,0,0"; Result = "9223372034707292160" }
            @{ Arguments = "-1,0,0"; Result = "9223372034707292160" }
            @{ Arguments = "2,0,0"; Result = "0" }
            @{ Arguments = "0,-9223372036854775808,0"; Result = "1" }
            @{ Arguments = "0,2147483648,0"; Result = "1" }
            @{ Arguments = "0,0,-9223372036854775808"; Result = "-1" }
            @{ Arguments = "0,0,2147483648"; Result = "-1" }
            @{ Arguments = "0,0,-9223372034707292160"; Result = "0" }
        )
    }
    @{
        Id = "register-sll"; Symbol = "rv_sll"; Count = 2; Arity = 2
        Source = "acceptance-riscv-register-shifts.s"; Address = 0; FileOffset = 64
        Cases = @(
            @{ Arguments = "-9223372034707292159,0"; Result = "-9223372034707292159" }
            @{ Arguments = "-9223372034707292159,31"; Result = "4611686020574871552" }
            @{ Arguments = "-9223372034707292159,32"; Result = "-9223372032559808512" }
            @{ Arguments = "-9223372034707292159,63"; Result = "-9223372036854775808" }
            @{ Arguments = "-9223372034707292159,64"; Result = "-9223372034707292159" }
            @{ Arguments = "-9223372034707292159,-1"; Result = "-9223372036854775808" }
            @{ Arguments = "6442450947,1"; Result = "12884901894" }
            @{ Arguments = "-9223372036854775805,1"; Result = "6" }
        )
    }
    @{
        Id = "register-srl"; Symbol = "rv_srl"; Count = 2; Arity = 2
        Source = "acceptance-riscv-register-shifts.s"; Address = 8; FileOffset = 72
        Cases = @(
            @{ Arguments = "-9223372034707292159,0"; Result = "-9223372034707292159" }
            @{ Arguments = "-9223372034707292159,31"; Result = "4294967297" }
            @{ Arguments = "-9223372034707292159,32"; Result = "2147483648" }
            @{ Arguments = "-9223372034707292159,63"; Result = "1" }
            @{ Arguments = "-9223372034707292159,64"; Result = "-9223372034707292159" }
            @{ Arguments = "-9223372034707292159,-1"; Result = "1" }
            @{ Arguments = "6442450947,1"; Result = "3221225473" }
            @{ Arguments = "-9223372036854775805,1"; Result = "4611686018427387905" }
        )
    }
    @{
        Id = "register-sra"; Symbol = "rv_sra"; Count = 2; Arity = 2
        Source = "acceptance-riscv-register-shifts.s"; Address = 16; FileOffset = 80
        Cases = @(
            @{ Arguments = "-9223372034707292159,0"; Result = "-9223372034707292159" }
            @{ Arguments = "-9223372034707292159,31"; Result = "-4294967295" }
            @{ Arguments = "-9223372034707292159,32"; Result = "-2147483648" }
            @{ Arguments = "-9223372034707292159,63"; Result = "-1" }
            @{ Arguments = "-9223372034707292159,64"; Result = "-9223372034707292159" }
            @{ Arguments = "-9223372034707292159,-1"; Result = "-1" }
            @{ Arguments = "6442450947,1"; Result = "3221225473" }
            @{ Arguments = "-9223372036854775805,1"; Result = "-4611686018427387903" }
        )
    }
    @{
        Id = "register-sllw"; Symbol = "rv_sllw"; Count = 2; Arity = 2
        Source = "acceptance-riscv-register-shifts.s"; Address = 24; FileOffset = 88
        Cases = @(
            @{ Arguments = "-9223372034707292159,0"; Result = "-2147483647" }
            @{ Arguments = "-9223372034707292159,31"; Result = "-2147483648" }
            @{ Arguments = "-9223372034707292159,32"; Result = "-2147483647" }
            @{ Arguments = "-9223372034707292159,63"; Result = "-2147483648" }
            @{ Arguments = "-9223372034707292159,64"; Result = "-2147483647" }
            @{ Arguments = "-9223372034707292159,-1"; Result = "-2147483648" }
            @{ Arguments = "6442450947,1"; Result = "6" }
            @{ Arguments = "-9223372036854775805,1"; Result = "6" }
        )
    }
    @{
        Id = "register-srlw"; Symbol = "rv_srlw"; Count = 2; Arity = 2
        Source = "acceptance-riscv-register-shifts.s"; Address = 32; FileOffset = 96
        Cases = @(
            @{ Arguments = "-9223372034707292159,0"; Result = "-2147483647" }
            @{ Arguments = "-9223372034707292159,31"; Result = "1" }
            @{ Arguments = "-9223372034707292159,32"; Result = "-2147483647" }
            @{ Arguments = "-9223372034707292159,63"; Result = "1" }
            @{ Arguments = "-9223372034707292159,64"; Result = "-2147483647" }
            @{ Arguments = "-9223372034707292159,-1"; Result = "1" }
            @{ Arguments = "6442450947,1"; Result = "1073741825" }
            @{ Arguments = "-9223372036854775805,1"; Result = "1" }
        )
    }
    @{
        Id = "register-sraw"; Symbol = "rv_sraw"; Count = 2; Arity = 2
        Source = "acceptance-riscv-register-shifts.s"; Address = 40; FileOffset = 104
        Cases = @(
            @{ Arguments = "-9223372034707292159,0"; Result = "-2147483647" }
            @{ Arguments = "-9223372034707292159,31"; Result = "-1" }
            @{ Arguments = "-9223372034707292159,32"; Result = "-2147483647" }
            @{ Arguments = "-9223372034707292159,63"; Result = "-1" }
            @{ Arguments = "-9223372034707292159,64"; Result = "-2147483647" }
            @{ Arguments = "-9223372034707292159,-1"; Result = "-1" }
            @{ Arguments = "6442450947,1"; Result = "-1073741823" }
            @{ Arguments = "-9223372036854775805,1"; Result = "1" }
        )
    }
    @{
        Id = "join"; Symbol = "rv_join"; Count = 7; Arity = 2
        Cases = @(
            @{ Arguments = "-12,-12"; Result = "-17" }
            @{ Arguments = "41,42"; Result = "78" }
        )
    }
    @{
        Id = "loop"; Symbol = "rv_loop"; Count = 9; Arity = 3
        Cases = @(
            @{ Arguments = "19,-7,1"; Result = "-26" }
            @{ Arguments = "19,-7,2"; Result = "26" }
            @{ Arguments = "-100,-20,5"; Result = "80" }
            @{ Arguments = "-100,-20,128"; Result = "-80" }
        )
    }
    @{
        Id = "loop-pretest"; Symbol = "rv_loop_pretest"; Count = 7; Arity = 1
        Source = "acceptance-riscv-loop.s"; Address = 36; FileOffset = 100
        Cases = @(
            @{ Arguments = "0"; Result = "0" }
            @{ Arguments = "1"; Result = "2" }
            @{ Arguments = "8"; Result = "16" }
        )
    }
    @{
        Id = "guarded-loop"; Symbol = "rv_guarded_loop"; Count = 10; Arity = 2
        Cases = @(
            @{ Arguments = "-7,0"; Result = "0" }
            @{ Arguments = "-7,1"; Result = "-7" }
            @{ Arguments = "19,128"; Result = "2432" }
            @{ Arguments = "2147483647,2"; Result = "-2" }
            @{ Arguments = "1073741824,2"; Result = "-2147483648" }
        )
    }
    @{
        Id = "stack"; Symbol = "rv_spill"; Count = 8; Arity = 2
        Cases = @(
            @{ Arguments = "41,42"; Result = "9" }
            @{ Arguments = "27,-2"; Result = "-51" }
        )
    }
)

Push-Location $repoRoot
try {
    $wslRoot = (Invoke-Checked wsl.exe @("--", "wslpath", "-a",
        $repoRoot.Replace("\", "/"))).Trim()
    $assembler = Get-BinutilsTool "as"
    $linker = Get-BinutilsTool "ld"
    $objdump = Get-BinutilsTool "objdump"
    foreach ($tool in @($assembler, $linker, $objdump, "qemu-riscv64")) {
        Invoke-Checked wsl.exe @("--", $tool, "--version") | Out-Null
    }

    $runId = "rv64-" + [guid]::NewGuid().ToString("N").Substring(0, 12)
    $work = "work/reconstruction/" + $runId
    $wslWork = "$wslRoot/$work"
    New-Item -ItemType Directory -Force -Path $work, "out" | Out-Null
    $cli = ".\out\tigrrev.exe"
    Invoke-Checked daomai @("build", "--strict", "--release",
        "cli/main.tg", "--path", ".", "-o", $cli)

    # Build the pure-Tigr ABI harness (native, FFI) once and reuse it for every case.
    $harnessBin = "/tmp/tigrrev-abi-$runId"
    Invoke-Checked wsl.exe @("--", "bash", "-lc",
        "cd '$wslRoot' && daomai build tools/candidate_abi_harness.tg " +
        "--path modules/tigr_process --path modules/tigr_posix -o '$harnessBin'")

    $checkedCalls = 0
    foreach ($fixture in $fixtures) {
        $id = $fixture.Id
        $symbol = $fixture.Symbol
        $object = "$wslWork/$id.o"
        $program = "$wslWork/$id-original"
        $candidate = "$work/$id.tg"
        $library = "$work/$id.so"
        $source = if ($fixture.Source) { $fixture.Source } else { "acceptance-riscv-$id.s" }
        $march = if ($fixture.March) { $fixture.March } else { "rv64g" }
        $fileOffset = if ($fixture.FileOffset) { $fixture.FileOffset } else { 64 }
        $address = [int64]$fixture.Address
        Write-Host "[rv64] $id"
        Invoke-Checked wsl.exe @("--", $assembler, "-march=$march", "-o", $object,
            "$wslRoot/tests/fixtures/$source")
        $linkObjects = @($object)
        if ($fixture.Runner) {
            $runner = "$wslWork/$id-runner.o"
            Invoke-Checked wsl.exe @("--", $assembler, "-march=$march", "-o", $runner,
                "$wslRoot/tests/fixtures/$($fixture.Runner)")
            $linkObjects += $runner
        }
        Invoke-Checked wsl.exe (@("--", $linker, "-static", "-o", $program) + $linkObjects)
        Invoke-Checked wsl.exe @("--", "qemu-riscv64", $program)

        & .\tools\compare-objdump.ps1 -StrictCount -Architecture riscv `
            -InputPath "$work/$id.o" -FileOffset $fileOffset -Address $address `
            -InstructionCount $fixture.Count -WslObjdump $objdump `
            -ArtifactLabel "$runId-$id"
        if ($LASTEXITCODE -ne 0) {
            throw "objdump comparison failed for $id"
        }

        $export = @(Invoke-Checked $cli @("decompile-name", "$work/$id-original",
            $symbol, $candidate))
        $export | Write-Host
        if (-not ($export -match '^exported=.* complete=True warnings=0$') `
                -or -not (Test-Path -LiteralPath $candidate -PathType Leaf)) {
            throw "candidate export is incomplete for $id"
        }

        & .\tools\package-tigr-candidate.ps1 -CandidatePath $candidate `
            -FunctionName $symbol -Arity $fixture.Arity `
            -ProjectDir "$work/$id-project" -OutputPath $library
        if ($LASTEXITCODE -ne 0) {
            throw "packaging failed for $id"
        }
        $contract = "tigrrev-i64/1:${symbol}:$($fixture.Arity)"
        foreach ($case in $fixture.Cases) {
            Invoke-Checked wsl.exe @("--", $harnessBin, "$wslWork/$id.so",
                $symbol, $case.Result, $contract, [string]$fixture.Arity,
                $case.Arguments)
            $checkedCalls++
        }
    }
    Write-Host ("RV64 reconstruction: ok fixtures=" + $fixtures.Count +
        " cases=" + $checkedCalls + " artifacts=" + $work)
} finally {
    Pop-Location
}
