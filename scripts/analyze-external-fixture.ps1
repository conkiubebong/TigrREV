param(
    [Parameter(Mandatory = $true)]
    [string]$InputPath,
    [string]$Symbol = "JNI_OnLoad",
    [switch]$SkipBuild,
    [string]$ManifestPath = "",
    [ValidateSet("arm32", "arm32-thumb", "arm64", "riscv", "x86-64")]
    [string]$ObjdumpArchitecture = "",
    [int64]$ObjdumpFileOffset = -1,
    [int64]$ObjdumpAddress = -1,
    [int]$ObjdumpInstructionCount = 0,
    [switch]$RecordDispatch,
    [int64]$DispatchFileOffset = -1,
    [int64]$DispatchAddress = -1,
    [int]$DispatchInstructionCount = 0
)

$repoRoot = Split-Path -Parent $PSScriptRoot
$resolvedInput = (Resolve-Path -LiteralPath $InputPath -ErrorAction Stop).Path
$workRoot = Join-Path $repoRoot "work\external"
New-Item -ItemType Directory -Force -Path $workRoot | Out-Null

$safeSymbol = $Symbol -replace '[^A-Za-z0-9_.-]', '_'
$sourcePath = Join-Path $workRoot ($safeSymbol + ".tg")
$binaryPath = Join-Path $workRoot ($safeSymbol + ".exe")
$jniEvidencePath = Join-Path $workRoot ($safeSymbol + ".jni.txt")
$skillsEvidencePath = Join-Path $workRoot ($safeSymbol + ".skills.txt")
$dispatchEvidencePath = Join-Path $workRoot ($safeSymbol + ".dispatch.txt")
$hash = (Get-FileHash -LiteralPath $resolvedInput -Algorithm SHA256).Hash
if ($ManifestPath -eq "") {
    $ManifestPath = Join-Path $workRoot ($safeSymbol + ".manifest.txt")
}
$manifestLines = @(
    "input=$resolvedInput",
    "sha256=$hash",
    "symbol=$Symbol",
    "source=$sourcePath",
    "candidate=$binaryPath",
    "jni_evidence=$jniEvidencePath",
    "skills_evidence=$skillsEvidencePath",
    "dispatch_evidence=$dispatchEvidencePath",
    "skip_build=$SkipBuild"
)
if ($ObjdumpArchitecture -ne "" -or $ObjdumpFileOffset -ge 0 `
        -or $ObjdumpAddress -ge 0 -or $ObjdumpInstructionCount -gt 0) {
    if ($ObjdumpArchitecture -eq "" -or $ObjdumpFileOffset -lt 0 `
            -or $ObjdumpAddress -lt 0 -or $ObjdumpInstructionCount -lt 1) {
        throw "objdump acceptance requires architecture, file offset, address and instruction count"
    }
    $manifestLines += "objdump_architecture=$ObjdumpArchitecture"
    $manifestLines += "objdump_file_offset=$ObjdumpFileOffset"
    $manifestLines += "objdump_address=$ObjdumpAddress"
    $manifestLines += "objdump_instruction_count=$ObjdumpInstructionCount"
}
if ($RecordDispatch) {
    if ($DispatchFileOffset -lt 0 -or $DispatchAddress -lt 0 `
            -or $DispatchInstructionCount -lt 1) {
        throw "dispatch evidence requires file offset, address and instruction count"
    }
    $manifestLines += "dispatch_file_offset=$DispatchFileOffset"
    $manifestLines += "dispatch_address=$DispatchAddress"
    $manifestLines += "dispatch_instruction_count=$DispatchInstructionCount"
}
Set-Content -LiteralPath $ManifestPath -Value $manifestLines -Encoding utf8

Push-Location $repoRoot
try {
    Write-Host ("input=" + $resolvedInput)
    Write-Host ("sha256=" + $hash)
    Write-Host ("symbol=" + $Symbol)
    $jniOutput = & (Join-Path $repoRoot "out\tigrrev.exe") `
        jni $resolvedInput 2>&1
    $jniExit = $LASTEXITCODE
    $jniOutput | Set-Content -LiteralPath $jniEvidencePath -Encoding utf8
    $jniOutput | ForEach-Object { Write-Host $_ }
    Add-Content -LiteralPath $ManifestPath -Value "jni_exit=$jniExit"
    if ($jniExit -ne 0) {
        exit $jniExit
    }
    $skillsOutput = & (Join-Path $repoRoot "out\tigrrev.exe") `
        re-skills-file $resolvedInput 2>&1
    $skillsExit = $LASTEXITCODE
    $skillsOutput | Set-Content -LiteralPath $skillsEvidencePath -Encoding utf8
    $skillsOutput | ForEach-Object { Write-Host $_ }
    Add-Content -LiteralPath $ManifestPath -Value "skills_exit=$skillsExit"
    if ($skillsExit -ne 0) {
        exit $skillsExit
    }
    $decompileOutput = & (Join-Path $repoRoot "out\tigrrev.exe") `
        decompile-name $resolvedInput $Symbol $sourcePath 2>&1
    $decompileExit = $LASTEXITCODE
    $decompileOutput | ForEach-Object { Write-Host $_ }
    Add-Content -LiteralPath $ManifestPath -Value "decompile_exit=$decompileExit"
    $decompileOutput | ForEach-Object {
        Add-Content -LiteralPath $ManifestPath -Value ("decompile=" + $_)
    }
    $decompileSummary = $decompileOutput | Where-Object {
        $_ -match '^exported=.* complete=(True|False) warnings=([0-9]+)$'
    } | Select-Object -First 1
    if ($null -ne $decompileSummary) {
        if ($decompileSummary -match 'complete=(True|False)') {
            Add-Content -LiteralPath $ManifestPath `
                -Value ("candidate_complete=" + $Matches[1].ToLower())
        }
        if ($decompileSummary -match 'warnings=([0-9]+)$') {
            Add-Content -LiteralPath $ManifestPath `
                -Value ("candidate_warning_count=" + $Matches[1])
        }
    } else {
        Add-Content -LiteralPath $ManifestPath -Value "candidate_complete=unknown"
    }
    if ($decompileExit -ne 0) {
        exit $decompileExit
    }
    Write-Host ("source=" + $sourcePath)

    if ($RecordDispatch) {
        $dispatchOutput = & (Join-Path $repoRoot "out\tigrrev.exe") `
            dispatch $resolvedInput $DispatchFileOffset `
            $DispatchInstructionCount $DispatchAddress 2>&1
        $dispatchExit = $LASTEXITCODE
        $dispatchOutput | Set-Content -LiteralPath $dispatchEvidencePath -Encoding utf8
        $dispatchOutput | ForEach-Object { Write-Host $_ }
        Add-Content -LiteralPath $ManifestPath -Value "dispatch_exit=$dispatchExit"
        if ($dispatchExit -ne 0) {
            exit $dispatchExit
        }
    }

    if ($ObjdumpArchitecture -ne "") {
        $objdumpOutput = & (Join-Path $repoRoot "scripts\compare-objdump.ps1") `
            -InputPath $resolvedInput -FileOffset $ObjdumpFileOffset `
            -Address $ObjdumpAddress `
            -InstructionCount $ObjdumpInstructionCount `
            -Architecture $ObjdumpArchitecture -StrictCount 2>&1
        $objdumpExit = $LASTEXITCODE
        $objdumpOutput | ForEach-Object { Write-Host $_ }
        Add-Content -LiteralPath $ManifestPath -Value "objdump_exit=$objdumpExit"
        $objdumpOutput | ForEach-Object {
            Add-Content -LiteralPath $ManifestPath -Value ("objdump=" + $_)
        }
        if ($objdumpExit -ne 0) {
            exit $objdumpExit
        }
    }

    if (-not $SkipBuild) {
        $buildOutput = & daomai build --strict $sourcePath --path $repoRoot `
            -o $binaryPath 2>&1
        $buildExit = $LASTEXITCODE
        $buildOutput | ForEach-Object { Write-Host $_ }
        Add-Content -LiteralPath $ManifestPath -Value "build_exit=$buildExit"
        $buildOutput | ForEach-Object {
            Add-Content -LiteralPath $ManifestPath -Value ("build=" + $_)
        }
        if ($buildExit -ne 0) {
            exit $buildExit
        }
        Write-Host ("candidate=" + $binaryPath)
    } else {
        Add-Content -LiteralPath $ManifestPath -Value "build=skipped"
    }
    Add-Content -LiteralPath $ManifestPath -Value "workflow=ok"
    Write-Host ("manifest=" + $ManifestPath)
    Write-Host "external fixture workflow: ok"
}
finally {
    Pop-Location
}
