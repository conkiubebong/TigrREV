param(
    [switch]$Quiet
)

$repoRoot = Split-Path -Parent $PSScriptRoot
Push-Location $repoRoot
try {
    $forbiddenDirectories = @(
        '/work/',
        '/analysis/',
        '/artifacts/',
        '/fixtures-local/'
    )
    $forbiddenExtensions = @(
        '.so', '.dylib', '.a', '.elf', '.apk', '.ipa', '.core',
        '.dump', '.dmp', '.mem', '.hex', '.raw', '.trace', '.bin',
        '.img', '.map', '.i64', '.idb'
    )

    $tracked = @(git ls-files)
    $violations = @(
        $tracked | Where-Object {
            $normalized = ('/' + $_).Replace('\', '/').ToLowerInvariant()
            $directoryMatch = $false
            foreach ($directory in $forbiddenDirectories) {
                if ($normalized.Contains($directory)) {
                    $directoryMatch = $true
                    break
                }
            }
            $extensionMatch = $false
            foreach ($extension in $forbiddenExtensions) {
                if ($normalized.EndsWith($extension)) {
                    $extensionMatch = $true
                    break
                }
            }
            $directoryMatch -or $extensionMatch
        }
    )

    if ($violations.Count -gt 0) {
        Write-Error ("Tracked reverse-engineering work products detected:`n" + ($violations -join "`n"))
        exit 1
    }
    if (-not $Quiet) {
        Write-Host "Repository hygiene: ok"
    }
}
finally {
    Pop-Location
}
