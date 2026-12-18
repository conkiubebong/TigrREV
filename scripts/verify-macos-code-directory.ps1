param(
    [Parameter(Mandatory = $true)] [string]$ArtifactPath
)

$ErrorActionPreference = "Stop"
$artifact = Get-Item -LiteralPath $ArtifactPath
$image = [System.IO.File]::ReadAllBytes($artifact.FullName)

function Read-BigEndianU32([int]$Offset) {
    return ([long]$image[$Offset] -shl 24) -bor ([long]$image[$Offset + 1] -shl 16) -bor
        ([long]$image[$Offset + 2] -shl 8) -bor $image[$Offset + 3]
}

if ($image.Length -lt 32 -or [BitConverter]::ToUInt32($image, 0) -ne 0xFEEDFACFL -or
        [BitConverter]::ToUInt32($image, 12) -ne 2) {
    throw "Expected a thin 64-bit Mach-O executable in $($artifact.Name)"
}
$commandCount = [BitConverter]::ToUInt32($image, 16)
$commandSize = [BitConverter]::ToUInt32($image, 20)
if ($commandSize -gt $image.Length - 32 -or $commandCount -gt [Math]::Floor($commandSize / 8)) {
    throw "Mach-O load commands are outside $($artifact.Name)"
}
$cursor = 32
$commandEnd = 32 + [int]$commandSize
$signatureOffset = -1
$signatureSize = 0
$linkeditStart = -1
$linkeditEnd = -1
$macosPlatform = $false
for ($commandIndex = 0; $commandIndex -lt $commandCount; $commandIndex++) {
    if ($commandEnd - $cursor -lt 8) { throw "Truncated Mach-O load command" }
    $kind = [BitConverter]::ToUInt32($image, $cursor)
    $size = [BitConverter]::ToUInt32($image, $cursor + 4)
    if ($size -lt 8 -or ($size % 8) -ne 0 -or $size -gt $commandEnd - $cursor) {
        throw "Invalid Mach-O load command size"
    }
    switch ($kind) {
        0x19 {
            if ($size -lt 72) { throw "Truncated LC_SEGMENT_64" }
            $name = [Text.Encoding]::ASCII.GetString($image, $cursor + 8, 16).TrimEnd([char]0)
            if ($name -ceq "__LINKEDIT") {
                $offset = [BitConverter]::ToUInt64($image, $cursor + 40)
                $length = [BitConverter]::ToUInt64($image, $cursor + 48)
                if ($linkeditStart -ge 0 -or $offset -gt $image.Length -or $length -gt $image.Length - $offset) {
                    throw "Invalid Mach-O __LINKEDIT file range"
                }
                $linkeditStart = [int]$offset
                $linkeditEnd = $linkeditStart + [int]$length
            }
        }
        0x1D {
            if ($size -ne 16 -or $signatureOffset -ge 0) { throw "Invalid or duplicate LC_CODE_SIGNATURE" }
            $signatureOffset = [long][BitConverter]::ToUInt32($image, $cursor + 8)
            $signatureSize = [long][BitConverter]::ToUInt32($image, $cursor + 12)
        }
        0x32 {
            if ($size -lt 24 -or $macosPlatform -or [BitConverter]::ToUInt32($image, $cursor + 8) -ne 1) {
                throw "Invalid or duplicate macOS LC_BUILD_VERSION"
            }
            $macosPlatform = $true
        }
    }
    $cursor += [int]$size
}
if ($cursor -ne $commandEnd -or -not $macosPlatform -or $linkeditStart -lt $commandEnd -or
        $signatureOffset -lt $linkeditStart -or $signatureSize -lt 108 -or
        $signatureOffset + $signatureSize -ne $image.Length -or $linkeditEnd -ne $image.Length) {
    throw "Invalid Mach-O code signature range or macOS load commands"
}

# DaoMai emits one primary ad-hoc CodeDirectory with a contiguous page table.
$signatureOffset = [int]$signatureOffset
if ((Read-BigEndianU32 $signatureOffset) -ne 0xFADE0CC0L -or
        (Read-BigEndianU32 ($signatureOffset + 4)) -ne $signatureSize -or
        (Read-BigEndianU32 ($signatureOffset + 8)) -ne 1 -or
        (Read-BigEndianU32 ($signatureOffset + 12)) -ne 0) {
    throw "Unsupported Mach-O signature container"
}
$directoryOffset = Read-BigEndianU32 ($signatureOffset + 16)
if ($directoryOffset -lt 20 -or $directoryOffset -gt $signatureSize - 88) {
    throw "Mach-O CodeDirectory offset is outside the signature"
}
$directory = $signatureOffset + [int]$directoryOffset
$length = Read-BigEndianU32 ($directory + 4)
$version = Read-BigEndianU32 ($directory + 8)
$flags = Read-BigEndianU32 ($directory + 12)
$hashOffset = Read-BigEndianU32 ($directory + 16)
$identifierOffset = Read-BigEndianU32 ($directory + 20)
$specialSlots = Read-BigEndianU32 ($directory + 24)
$slots = Read-BigEndianU32 ($directory + 28)
$signedBytes = Read-BigEndianU32 ($directory + 32)
$hashSize = $image[$directory + 36]
$hashType = $image[$directory + 37]
$pageShift = $image[$directory + 39]
if ((Read-BigEndianU32 $directory) -ne 0xFADE0C02L -or $length -ne $signatureSize - $directoryOffset -or
        $version -ne 0x20400 -or ($flags -band 2) -eq 0 -or $specialSlots -ne 0 -or
        $signedBytes -ne $signatureOffset -or $hashSize -ne 32 -or $hashType -ne 2 -or
        $pageShift -lt 12 -or $pageShift -gt 16 -or (Read-BigEndianU32 ($directory + 44)) -ne 0 -or
        (Read-BigEndianU32 ($directory + 56)) -ne 0 -or (Read-BigEndianU32 ($directory + 60)) -ne 0) {
    throw "Unsupported Mach-O ad-hoc SHA-256 CodeDirectory"
}
$pageSize = 1 -shl $pageShift
$tableEnd = $hashOffset + $slots * $hashSize
if ($slots -ne [Math]::Ceiling($signedBytes / $pageSize) -or
        $identifierOffset -lt 88 -or $hashOffset -le $identifierOffset -or
        $tableEnd -gt $length -or $length - $tableEnd -gt 15 -or
        [Array]::IndexOf($image, [byte]0, ($directory + [int]$identifierOffset),
            [int]($hashOffset - $identifierOffset)) -lt 0) {
    throw "Invalid Mach-O CodeDirectory page table"
}
for ($padding = [int]$tableEnd; $padding -lt $length; $padding++) {
    if ($image[$directory + $padding] -ne 0) { throw "Invalid Mach-O CodeDirectory padding" }
}
$sha = [System.Security.Cryptography.SHA256]::Create()
try {
    for ($page = 0; $page -lt $slots; $page++) {
        $offset = $page * $pageSize
        $count = [Math]::Min($pageSize, $signatureOffset - $offset)
        $hash = [BitConverter]::ToString($sha.ComputeHash($image, $offset, $count))
        $stored = [BitConverter]::ToString($image, $directory + [int]$hashOffset + $page * $hashSize, $hashSize)
        if ($hash -cne $stored) { throw "Mach-O code page $page hash mismatch in $($artifact.Name)" }
    }
}
finally {
    $sha.Dispose()
}

[pscustomobject][ordered]@{
    scheme = "adhoc-sha256"
    page_size = $pageSize
    code_slots = $slots
    signed_bytes = $signedBytes
}
