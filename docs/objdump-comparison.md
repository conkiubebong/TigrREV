# Independent objdump comparison

TigrRev does not depend on GNU binutils at runtime. For decoder acceptance,
`scripts\compare-objdump.ps1` can run the same AArch64 window through the
native TigrRev decoder and WSL GNU `objdump`:

```powershell
.\scripts\compare-objdump.ps1 `
  -InputPath E:\REA_APP\workspace\comv\libnzxkjmfw.so `
  -FileOffset 1394216 `
  -Address 1394216 `
  -InstructionCount 49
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
Android ARM64 fixture), then falls back to `objdump`. It is an optional
developer acceptance tool. It does not execute the input binary or make GNU
objdump a product dependency.

For repeatable sampling across a large executable section, use:

```powershell
.\scripts\sample-objdump.ps1 `
  -InputPath E:\path\to\external\lib.so `
  -StartOffset 1340320 -EndOffset 12249088 `
  -Step 50000 -InstructionCount 8
```

The sampler passes the same external path to `compare-objdump.ps1`, reports
only mismatch summaries, and leaves detailed comparison files under the
ignored `work\external\` directory. It never copies or commits the fixture.
