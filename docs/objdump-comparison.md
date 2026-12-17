# Independent objdump comparison

TigrRev does not depend on GNU binutils at runtime. For decoder acceptance,
`scripts\compare-objdump.ps1` can run the same ARM32, ARM32 Thumb, ARM64, RISC-V, or x86-64 window through
the native TigrRev decoder and WSL GNU `objdump`:

```powershell
.\scripts\compare-objdump.ps1 `
  -InputPath E:\REA_APP\workspace\comv\libnzxkjmfw.so `
  -FileOffset 1394216 `
  -Address 1394216 `
  -InstructionCount 49
```

For ARM32, ARM32 Thumb, RISC-V, or x86-64, pass the matching `-Architecture` value; the file offset and address must be
the same address space used by the ELF/PE loader:

```powershell
.\scripts\compare-objdump.ps1 `
  -InputPath E:\path\to\external\program `
  -FileOffset 18240 -Address 18240 `
  -InstructionCount 32 -Architecture riscv
```

The two text outputs are written under `work\external\`, which is ignored by
Git. The script parses both outputs and fails if instruction count, address
boundaries, or mnemonics differ. `FileOffset` is the file byte position used
by TigrRev; `Address` is the virtual address used for PC-relative targets.
This keeps the comparison explicit when a format's virtual address and file
offset differ. For `mrs` and `msr`, the script also compares the decoded
system-register operands. The comparison accepts the documented `movz`/`mov`
and `movn`/`mov` aliases, plus `word`/`.inst` for an unsupported raw encoding,
while the TigrRev fixture still checks register width and move-wide semantics.

The script prefers `aarch64-linux-gnu-objdump` when available (needed by the
Android ARM64 fixture). ARM32, ARM32 Thumb, and RISC-V similarly prefer their GNU cross
objdump binaries, then fall back to `objdump`. It is an optional
developer acceptance tool. It does not execute the input binary or make GNU
objdump a product dependency.

For repeatable sampling across a large executable section, use:

```powershell
.\scripts\sample-objdump.ps1 `
  -InputPath E:\path\to\external\lib.so `
  -StartOffset 1340320 -EndOffset 12249088 `
  -Step 50000 -InstructionCount 8 -Architecture arm64
```

When the ELF virtual address differs from the file offset, pass the explicit
delta with `-AddressBias` (for example, an ELF text mapping at file offset
`43236160` and virtual address `43252544` uses `-AddressBias 16384`). The
sampler always retains the separate file offset and virtual address when
calling the comparator.

For ARM32, sampled offsets must be A32 instruction boundaries. RISC-V samples
may start at either a 16-bit compressed or 32-bit instruction boundary; the
comparator uses an upper-bound stop window and checks the emitted addresses.
For `arm32-thumb`, use halfword-aligned Thumb boundaries; the comparator passes
`-M force-thumb` to GNU objdump and uses the explicit `disasm-thumb` CLI path.

The sampler passes the same external path to `compare-objdump.ps1`, reports
only mismatch summaries, and leaves detailed comparison files under the
ignored `work\external\` directory. It never copies or commits the fixture.
For x86-64, because instruction lengths vary, each sampled offset must be an
instruction boundary discovered from symbols or a prior disassembly pass.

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

The 32-instruction window matched boundaries and mnemonics. The input was the
local build with SHA-256
`F17953B170F15B71C86BE541267A65AF39B52554088EA96ABBD5D66F785F637C`;
rebuilds must record their own hash because the executable is ignored and is
not an acceptance fixture in Git.
