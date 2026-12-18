param(
    [Parameter(Mandatory = $true)][string]$D8Jar,
    [string]$JdkBin,
    [switch]$RunLinuxTarget
)

$ErrorActionPreference = 'Stop'
$D8Jar = (Resolve-Path -LiteralPath $D8Jar).Path
$java = 'java'
$javac = 'javac'
if ($JdkBin) {
    $JdkBin = (Resolve-Path -LiteralPath $JdkBin).Path
    $java = Join-Path $JdkBin 'java.exe'
    $javac = Join-Path $JdkBin 'javac.exe'
}
$repoRoot = Split-Path -Parent $PSScriptRoot
$work = "work/dex-narrow-replay/$([guid]::NewGuid().ToString('N'))"

function Convert-TigrInteger([string]$Value) {
    if ($Value -eq '-9223372036854775808') { return '(-9223372036854775807 - 1)' }
    return $Value
}

Push-Location $repoRoot
try {
    New-Item -ItemType Directory -Path "$work/jvm", "$work/dex" -Force | Out-Null
    & $javac -Xlint:-options --release 8 -d "$work/jvm" tests/fixtures/DalvikNarrowScalars.java
    if ($LASTEXITCODE -ne 0) { throw 'could not build the Java fixture' }
    & $java -cp $D8Jar com.android.tools.r8.D8 --min-api 23 --output "$work/dex" "$work/jvm/DalvikNarrowScalars.class"
    if ($LASTEXITCODE -ne 0) { throw 'could not build the DEX fixture' }
    & daomai build --strict --release --path . apps/cli/main.tg -o "$work/tigrrev.exe"
    if ($LASTEXITCODE -ne 0) { throw 'could not build the native CLI' }

    $cli = Join-Path $repoRoot "$work/tigrrev.exe"
    $dex = "$work/dex/classes.dex"
    $symbols = @(& $cli symbols $dex)
    if ($LASTEXITCODE -ne 0) { throw 'could not read fixture methods' }
    $prototypes = [ordered]@{
        castByte = '(I)I'; castShort = '(I)I'; castChar = '(I)I'
        callByte = '(I)I'; callShort = '(I)I'; callChar = '(I)I'
        stepByte = '(B)B'; stepShort = '(S)S'; stepChar = '(C)C'
        callWide = '(JI)I'
    }
    $boundaries = @(-2147483648, -65537, -65536, -32769, -32768, -257, -256, -129, -128, -1,
        0, 1, 126, 127, 128, 255, 256, 32766, 32767, 32768, 65534, 65535, 65536, 2147483647)
    $values = @($boundaries)
    $random = [System.Random]::new(42)
    $wide = @('-9223372036854775808 7', '9223372036854775807 -1', '4294967296 5',
        '-4294967297 2147483647', '0 -2147483648')
    $bytes = [byte[]]::new(8)
    for ($i = 0; $i -lt 64; $i++) {
        $random.NextBytes($bytes)
        $values += [BitConverter]::ToInt32($bytes, 0)
        $wide += "$([BitConverter]::ToInt64($bytes, 0)) $([BitConverter]::ToInt32($bytes, 4))"
    }
    if ($RunLinuxTarget) {
        $wslRepo = (& wsl.exe -- wslpath -a $repoRoot.Replace('\', '/')).Trim()
        if ($LASTEXITCODE -ne 0 -or -not $wslRepo) { throw 'could not resolve the WSL repository path' }
    }
    $total = 0
    foreach ($method in $prototypes.Keys) {
        $pattern = "symbol=LDalvikNarrowScalars;->$method address=(\d+) "
        $symbol = @($symbols -cmatch $pattern)
        if ($symbol.Count -ne 1 -or $symbol[0] -cnotmatch $pattern) { throw "missing method $method" }
        $offset = $Matches[1]
        $source = "$work/$method.tg"
        $report = @(& $cli export-tigr $dex $offset $source)
        $entry = @($report -cmatch '^dex_export function=\w+ arity=\d+ code_off=\d+$')
        if ($LASTEXITCODE -ne 0 -or $entry.Count -ne 1 -or
            $report -cnotcontains "dex_prototype=$($prototypes[$method])") {
            throw "invalid export for $method : $report"
        }
        $name = ($entry[0] -split '[ =]')[2]
        $data = $values
        if ($method -eq 'callWide') { $data = $wide }
        $commands = @($data | ForEach-Object { "$method $_" })
        $expected = @($commands | & $java -cp "$work/jvm" DalvikNarrowScalars --stdin)
        if ($LASTEXITCODE -ne 0 -or $expected.Count -ne $data.Count) { throw "JVM replay failed for $method" }
        $calls = foreach ($row in $data) {
            $argsText = @("$row" -split ' ' | ForEach-Object { Convert-TigrInteger $_ })
            "print($name($($argsText -join ', ')))"
        }
        Add-Content -LiteralPath $source -Encoding Ascii -Value $calls
        & daomai build --strict --release --path . $source -o "$work/$method.exe"
        if ($LASTEXITCODE -ne 0) { throw "Tigr build failed for $method" }
        $actual = @(& (Join-Path $repoRoot "$work/$method.exe"))
        if ($LASTEXITCODE -ne 0 -or ($actual -join ',') -cne ($expected -join ',')) {
            throw "Windows replay differed from JVM for $method"
        }
        if ($RunLinuxTarget) {
            & daomai build --strict --release --target=linux --path . $source -o "$work/$method-linux"
            if ($LASTEXITCODE -ne 0) { throw "Linux Tigr build failed for $method" }
            $actual = @(& wsl.exe --cd $wslRepo -- "$work/$method-linux")
            if ($LASTEXITCODE -ne 0 -or ($actual -join ',') -cne ($expected -join ',')) {
                throw "Linux replay differed from JVM for $method"
            }
        }
        $total += $expected.Count
        Write-Host "Dalvik $method $($prototypes[$method]) matched the JVM ($($expected.Count) cases)"
    }
    Write-Host "Dalvik integral replay: ok cases=$total artifacts=$work"
} finally {
    Pop-Location
}
