# Independent objdump comparison

TigrRev does not depend on GNU binutils at runtime. For decoder acceptance,
`scripts\compare-objdump.ps1` can run the same ARM32, ARM32 Thumb, ARM64,
RISC-V, or x86-64 window through the native TigrRev decoder and WSL GNU
`objdump`.

```powershell
.\scripts\compare-objdump.ps1 `
  -InputPath E:\REA_APP\workspace\comv\libnzxkjmfw.so `
  -FileOffset 1394216 `
  -Address 1394216 `
  -InstructionCount 49
```

For ARM32, ARM32 Thumb, RISC-V, or x86-64, pass the matching `-Architecture`
value. File offset and address must use the address spaces expected by the
loader. Outputs are written under ignored `work\external\`; the script checks
instruction count, address boundaries, mnemonics, and ARM64 system-register
operands. Documented aliases such as `movz`/`mov`, `movn`/`mov`, and
`word`/`.inst` are accepted where appropriate.

The script prefers architecture-specific GNU cross-objdump binaries when
available, then falls back to `objdump`. It is a developer acceptance tool,
not a runtime product dependency. `sample-objdump.ps1` can repeat the check
over a bounded range without copying or committing the input fixture.

Use `-StrictCount` for acceptance. For variable-width x86-64 and compressed
RISC-V, it compares rows through TigrRev's final decoded address instead of
silently truncating GNU output. A missing row or address gap before that
endpoint therefore fails; extra instructions after the requested window do
not create a false failure.

Repeatable multi-architecture runs use a local CSV manifest:

```text
architecture,input,sha256,file_offset,address,instruction_count
x86-64,E:\\path\\sample.exe,HEX_SHA256,1024,5368713216,32
arm64,E:\\path\\sample.so,HEX_SHA256,1394216,1394216,32
```

Run:

```powershell
.\scripts\validate-architecture-acceptance.ps1 `
  -ManifestPath work\architecture-acceptance.csv
```

Add `-RequireAllArchitectures` when the authorized local corpus contains a
sample for every supported decoder. The validator checks each SHA-256 before
invoking strict comparison. The manifest, binaries, and logs remain local
work products.

## Verified x86-64 window

The native Windows CLI PE was compared through WSL at its `.text` entry:

```powershell
.\scripts\compare-objdump.ps1 `
  -InputPath out\tigrrev.exe `
  -FileOffset 1024 `
  -Address 0x140001000 `
  -InstructionCount 32 `
  -Architecture x86-64
```

The input is a local build and its SHA-256 must be recorded for each rebuild;
the executable is ignored and is not an acceptance fixture in Git.

## Verified strict matrix samples

On 2026-12-18, the local two-row manifest passed strict comparison:

- x86-64 PE `out\tigrrev.exe`, SHA-256
  `45B1A6C9DB37970A762A68B944C78CB402891E7B29EBF3A5A2CA63861B60EE78`,
  8 instructions at file offset `1024` / address `5368713216`;
- authorized ARM64 `libnzxkjmfw.so`, SHA-256
  `AD10EA46930FA48E19DCF55E90F4980B8DDB98EF2137B03FC72CA5B1CAE04541`,
  49 instructions at offset/address `1394216`.

Both rows reported matching boundaries and mnemonics; ARM64 system-register
operands also matched. The input libraries and comparison output remain local.
