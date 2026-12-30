# Independent objdump comparison

TigrRev does not depend on GNU binutils at runtime. For decoder acceptance,
`tools\compare-objdump.ps1` can run the same ARM32, ARM32 Thumb, ARM64,
RISC-V, or x86-64 window through the native TigrRev decoder and WSL GNU
`objdump`.

```powershell
.\tools\compare-objdump.ps1 `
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
available, then falls back to `objdump`. Pass `-WslObjdump` with the Linux
path to the executable when using a locally extracted toolchain.
`sample-objdump.ps1` can repeat the check
over a bounded range without copying or committing the input fixture.

Use `-StrictCount` for acceptance. TigrRev must emit exactly
`-InstructionCount` rows. For x86-64, Thumb, and RISC-V, the comparison uses
every GNU row through TigrRev's final decoded address. A missing row or an
address gap within the requested window fails the comparison, and GNU rows
past that window are ignored.

Repeatable multi-architecture runs use a local CSV manifest:

```text
architecture,input,sha256,file_offset,address,instruction_count
x86-64,E:\\path\\sample.exe,HEX_SHA256,1024,5368713216,32
arm64,E:\\path\\sample.so,HEX_SHA256,1394216,1394216,32
```

Run:

```powershell
.\tools\validate-architecture-acceptance.ps1 `
  -ManifestPath work\architecture-acceptance.csv
```

Add `-RequireAllArchitectures` when the authorized local corpus contains a
sample for every supported decoder. The validator checks each SHA-256 before
invoking strict comparison. The manifest, binaries, and logs remain local
work products.

## Verified x86-64 window

The native Windows CLI PE was compared through WSL at its `.text` entry:

```powershell
.\tools\compare-objdump.ps1 `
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

## Source-backed ARM and RISC-V samples

GNU Binutils 2.44 assembled the source fixtures and matched the following
strict windows. The Thumb window includes a 32-bit `bl` among 16-bit
instructions. The RISC-V window starts with the 16-bit `c.nop` encoding
`0x0001` followed by four 32-bit instructions. The AArch64 window checks
both the read and write operands for NZCV.

| Architecture | Object | File offset | Address | Instructions |
| --- | --- | ---: | ---: | ---: |
| ARM32 | arm.o | 52 | 0 | 6 |
| Thumb | arm.o | 76 | 24 | 5 |
| RISC-V | rv.o | 64 | 0 | 5 |
| RISC-V mixed-width arithmetic | rv.o | 82 | 18 | 6 |
| AArch64 | a64.o | 64 | 0 | 3 |

From the repository root in WSL:

```sh
mkdir -p work/cross-binutils
arm-linux-gnueabihf-as -o work/cross-binutils/arm.o tests/fixtures/acceptance-arm.s
riscv64-linux-gnu-as -march=rv64gc -o work/cross-binutils/rv.o tests/fixtures/acceptance-riscv.s
aarch64-linux-gnu-as -o work/cross-binutils/a64.o tests/fixtures/acceptance-aarch64.s
sha256sum work/cross-binutils/{arm,rv,a64}.o
```

The checked `arm.o` had SHA-256
`5A40609FEB9056DAB0573F8766B26B19EB89504CCE002763023FB5E72AEAFEEC`;
`rv.o` had SHA-256
`C05CCE57CB2C4ABC76E0B9C1FD83E4BD5B371C4D2B187C9A50EBE982867E73DC`;
`a64.o` had SHA-256
`DD1440D9E2672A31D0CDDB941252A9802A949BDC4B9F7E6870CDCA3D0665ECE4`.
Use the offsets and instruction counts above with `-StrictCount`. These
windows cover the fixture instructions.

## Compiler-generated A32 ELF

Clang 21.0.0 compiled `tests/fixtures/acceptance-compiler.c` with
`--target=armv7a-linux-gnueabihf -O2 -ffreestanding -marm`. Linked with
`-nostdlib -static -fuse-ld=lld -Wl,-e,arithmetic`, the ELF had SHA-256
`4A080EFC03B29662B9C1ACBF58DCA22141EC69E34203A4A233BC817BFCC98545`.
GNU Binutils 2.44 and TigrRev agreed across the 25 instructions in
`.text`, starting at file offset 252 and virtual address `0x200FC`.

```powershell
.\tools\compare-objdump.ps1 -InputPath work\compiler-decoder\a32.elf `
  -FileOffset 252 -Address 0x200FC -InstructionCount 25 `
  -Architecture arm32 -StrictCount -ArtifactLabel clang-a32
.\out\tigrrev.exe decompile-name work\compiler-decoder\a32.elf arithmetic work\compiler-decoder\a32-arithmetic.tg
.\tools\package-tigr-candidate.ps1 -CandidatePath work\compiler-decoder\a32-arithmetic.tg `
  -FunctionName arithmetic -Arity 2 -ProjectDir work\compiler-decoder\a32-candidate `
  -OutputPath work\compiler-decoder\a32-arithmetic.so
```

From WSL, compile a reference runner with the same `$clang`:

```sh
"$clang" --target=armv7a-linux-gnueabihf -O2 -ffreestanding -marm \
  -nostdlib -static -fuse-ld=lld tests/fixtures/acceptance-compiler.c \
  tests/fixtures/acceptance-compiler-runner.c -o work/compiler-decoder/a32-original
qemu-arm work/compiler-decoder/a32-original > work/compiler-decoder/a32-results.bin
daomai build tests/fixtures/verify-compiler-arithmetic.tg --path modules/tigr_process --path modules/tigr_posix -o /tmp/verify-compiler-arithmetic
/tmp/verify-compiler-arithmetic a32 work/compiler-decoder/a32-results.bin \
  work/compiler-decoder/a32-arithmetic.so
```

The native A32 code and the Tigr library agreed on 1,073 pairs of
unsigned 32-bit inputs, including overflow cases. Register arithmetic
uses 32-bit results and AAPCS argument order. Indexed and write-back
transfers and flag-setting arithmetic are decoded and remain unresolved
in Tigr source.

## Compiler-generated Thumb-2 ELF

Clang 21.0.0 from Android NDK `30.0.16138531` compiled
`tests/fixtures/acceptance-compiler.c` for ARMv7 Thumb with optimization.
The linked ELF resolves the loop's call to `mix`. GNU Binutils 2.44 and
TigrRev matched instruction boundaries and mnemonic aliases across its
entire `.text` section. The 24-instruction window starts at file offset
`252` and virtual address `0x200FC`. The ELF SHA-256 was
`B2DC7321D1882C9B96269F5865C745560308460F7DE30BD7592C71A794A9C3E1`.

From the repository root in WSL, with `clang` set to the NDK compiler path:

```sh
mkdir -p work/compiler-decoder
"$clang" --target=armv7a-linux-gnueabihf -O2 -ffreestanding \
  -nostdlib -static -fuse-ld=lld -Wl,-e,arithmetic -mthumb \
  tests/fixtures/acceptance-compiler.c -o work/compiler-decoder/thumb.elf
arm-linux-gnueabihf-objdump -dh work/compiler-decoder/thumb.elf
sha256sum work/compiler-decoder/thumb.elf
```

```powershell
.\tools\compare-objdump.ps1 -InputPath work\compiler-decoder\thumb.elf `
  -FileOffset 252 -Address 0x200FC -InstructionCount 24 `
  -Architecture arm32-thumb -StrictCount -ArtifactLabel clang-thumb
```

Check the offsets against GNU `objdump -h` after changing toolchains. The
Thumb regression test also checks the operands of high-register operations,
indexed and post-indexed loads, and compare-and-branch. TigrIL models the
zero/nonzero branches. The new wide memory and XOR forms currently have
disassembly coverage only. Unsupported complete Thumb-2 encodings advance
four bytes, and a truncated Thumb-2 instruction stops decoding.

## Compiler-generated RV64GC ELF

The same C source compiled with Clang 21.0.0 for RV64GC matched GNU Binutils
2.44 on all 37 instructions in the linked ELF's `.text` section. TigrRev
resolved the direct call from `sum_calls` to `mix`. The compiled ELF had
SHA-256 `5BE183DC01F432330A7DFB2A20505767CE12C4B12068DCF821AEE6D0176C8F41`.

```sh
mkdir -p work/compiler-decoder
"$clang" --target=riscv64-linux-gnu -march=rv64gc -O2 -ffreestanding \
  -nostdlib -static -fuse-ld=lld -Wl,-e,arithmetic \
  tests/fixtures/acceptance-compiler.c -o work/compiler-decoder/rv64.elf
riscv64-linux-gnu-objdump -dh work/compiler-decoder/rv64.elf
```

```powershell
.\tools\compare-objdump.ps1 -InputPath work\compiler-decoder\rv64.elf `
  -FileOffset 344 -Address 0x11158 -InstructionCount 37 `
  -Architecture riscv -StrictCount -ArtifactLabel clang-rv64
.\out\tigrrev.exe callgraph work\compiler-decoder\rv64.elf 84
```

ELF analysis selects RV32 or RV64 from the header. Raw RISC-V commands
default to RV64. TigrIL covers compressed branches, full-width logical
operations, stack adjustments and doubleword spills. Word arithmetic,
including the compressed forms, truncates the result to 32 bits and
sign-extends it to 64 bits. XOR-immediate and immediate shifts also lift to
TigrIL. Shifts distinguish RV32, RV64 and RV64 word forms. `LW`, `C.LW`
and `C.LWSP` emit an address-based, four-byte little-endian read with RV64
sign extension. The emitted code reports a runtime adapter requirement
until the caller supplies the reader. Narrow compressed stores currently
have decoder coverage only.

The exported `arithmetic` function returns the same signed 64-bit value as
the original RV64GC function on all 1,073 input pairs. The reference runner
captures the whole `a0` register, including bits 63 through 32.

```powershell
.\out\tigrrev.exe decompile-name work\compiler-decoder\rv64.elf arithmetic work\compiler-decoder\rv64-arithmetic.tg
.\tools\package-tigr-candidate.ps1 -CandidatePath work\compiler-decoder\rv64-arithmetic.tg `
  -FunctionName arithmetic -Arity 2 -ProjectDir work\compiler-decoder\rv64-candidate `
  -OutputPath work\compiler-decoder\rv64-arithmetic.so
```

```sh
"$clang" --target=riscv64-linux-gnu -march=rv64gc -O2 -ffreestanding \
  -nostdlib -static -fuse-ld=lld tests/fixtures/acceptance-compiler.c \
  tests/fixtures/acceptance-compiler-runner.c -o work/compiler-decoder/rv64-original
qemu-riscv64 work/compiler-decoder/rv64-original > work/compiler-decoder/rv64-results.bin
daomai build tests/fixtures/verify-compiler-arithmetic.tg --path modules/tigr_process --path modules/tigr_posix -o /tmp/verify-compiler-arithmetic
/tmp/verify-compiler-arithmetic rv64 work/compiler-decoder/rv64-results.bin \
  work/compiler-decoder/rv64-arithmetic.so
```

### Verify the RV64 indexed load with fixture memory

`indexed_load` from the same compiler fixture uses `C.LW` after two
compressed shifts and an address addition. Its generated Tigr code passes
the current SSA base value, displacement and address width to
`memory_read_u32_at`. Compare the generated candidate to the RV64
original with a bounded reader over a fixture-owned buffer.

Note: the `bind` action is not yet ported — it still runs the Python
`verify-rv64-memory.py` (it needs a Python AST parser/unparser). The
`verify` action uses the ported `verify-rv64-memory.tg`.

```powershell
.\out\tigrrev.exe decompile-name work\compiler-decoder\rv64.elf indexed_load work\compiler-decoder\rv64-indexed-load.tg
wsl.exe -- python3 tests/fixtures/verify-rv64-memory.py bind `
  work/compiler-decoder/rv64-indexed-load.tg work/compiler-decoder/rv64-indexed-bound.tg
.\tools\package-tigr-candidate.ps1 -CandidatePath work\compiler-decoder\rv64-indexed-bound.tg `
  -FunctionName indexed_load -Arity 2 -ProjectDir work\compiler-decoder\rv64-indexed-project `
  -OutputPath work\compiler-decoder\rv64-indexed.so
```

```sh
"$clang" --target=riscv64-linux-gnu -march=rv64gc -O2 -ffreestanding \
  -nostdlib -static -fuse-ld=lld -DTEST_INDEXED_LOAD tests/fixtures/acceptance-compiler.c \
  tests/fixtures/acceptance-compiler-runner.c -o work/compiler-decoder/rv64-indexed-original
qemu-riscv64 work/compiler-decoder/rv64-indexed-original > work/compiler-decoder/rv64-indexed-results.bin
daomai build tests/fixtures/verify-rv64-memory.tg --path modules/tigr_process --path modules/tigr_posix -o /tmp/verify-rv64-memory
/tmp/verify-rv64-memory verify work/compiler-decoder/rv64-indexed-results.bin \
  work/compiler-decoder/rv64-indexed.so
```

The Tigr library matched the original's full return register for all 256
base/index pairs, including values that exercise sign extension and
overflow. The bound adapter also rejected a read past its buffer.

## RISC-V reconstruction

### Upper immediates and PC-relative addresses

`LUI` sign-extends its 32-bit result in RV64. `C.LUI` sign-extends from
bit 17 after placing its immediate in bits 17–12. In TigrIL, `AUIPC`
forms a static address from the instruction's own PC plus the signed
displacement with XLEN wrapping. Indirect-flow analysis uses that address
when following a later load. [RV64I](https://docs.riscv.org/reference/isa/unpriv/rv64.html),
[Compressed instructions](https://docs.riscv.org/reference/isa/unpriv/c-st-ext.html)

The [upper-immediate fixture](../tests/fixtures/acceptance-riscv-upper.s)
checks both negative constants and a backward PC-relative address under
QEMU. `tools\test-riscv-reconstruction.ps1` also packages the two
generated Tigr constant functions and calls them through the Linux x64 ABI.
The full-width return values are `-2147483648` and `-131072`.

### Integer multiplication

TigrRev reconstructs the low product (`MUL`), signed high product (`MULH`),
mixed signed-by-unsigned high product (`MULHSU`), unsigned high product
(`MULHU`), and sign-extended low word on RV64 (`MULW`). Generated RV64
code uses 32-bit partial products and propagates their carries so each
intermediate fits in 64 bits. [RISC-V M extension](https://docs.riscv.org/reference/isa/unpriv/m-st-ext.html)

Build both versions of the same fixture in WSL:

```sh
mkdir -p work/rv32-multiply work/rv64-multiply
riscv64-linux-gnu-as -march=rv32g --defsym RV32=1 -o work/rv32-multiply/fixture.o tests/fixtures/acceptance-riscv-multiply.s
riscv64-linux-gnu-ld -m elf32lriscv -static -o work/rv32-multiply/fixture work/rv32-multiply/fixture.o
riscv64-linux-gnu-as -march=rv64g -o work/rv64-multiply/fixture.o tests/fixtures/acceptance-riscv-multiply.s
riscv64-linux-gnu-ld -m elf64lriscv -static -o work/rv64-multiply/fixture work/rv64-multiply/fixture.o
```

Run the Windows CLI and package the exported scalar functions for Linux x64:

```powershell
.\tools\compare-objdump.ps1 -InputPath work/rv32-multiply/fixture.o -FileOffset 52 `
  -Address 0 -InstructionCount 8 -Architecture riscv -StrictCount
.\tools\compare-objdump.ps1 -InputPath work/rv64-multiply/fixture.o -FileOffset 64 `
  -Address 0 -InstructionCount 10 -Architecture riscv -StrictCount
foreach ($width in 32, 64) {
    $dir = "work/rv$width-multiply"
    $suffixes = @('mul', 'mulh', 'mulhsu', 'mulhu')
    if ($width -eq 64) { $suffixes += 'mulw' }
    foreach ($suffix in $suffixes) {
        $name = "rv_$suffix"
        .\out\tigrrev.exe decompile-name "$dir/fixture" $name "$dir/$name.tg"
        if ($LASTEXITCODE -ne 0) { throw "Export failed for $name" }
        .\tools\package-tigr-candidate.ps1 -CandidatePath "$dir/$name.tg" `
          -FunctionName $name -Arity 2 -ProjectDir "$dir/$name-project" -OutputPath "$dir/$name.so"
        if ($LASTEXITCODE -ne 0) { throw "Packaging failed for $name" }
    }
    wsl.exe -- sh -c "daomai build tests/fixtures/verify-riscv-multiply.tg --path modules/tigr_process --path modules/tigr_posix -o /tmp/verify-riscv-multiply && /tmp/verify-riscv-multiply $dir/fixture --bits $width --candidate-dir $dir"
    if ($LASTEXITCODE -ne 0) { throw "Multiplication replay failed for RV$width" }
}
```

GNU `objdump` matched all 18 instruction boundaries and mnemonics in the
two windows. QEMU, the Python model and the Tigr shared libraries agreed
on 1,600 results for RV32 and 4,405 results for RV64, including mixed-sign
operands, high-bit unsigned values and low-word overflow. The RV32
candidates return the register bits in the low 32 bits of the host
scalar. The RV64 `MULW` candidate returns a sign-extended 64-bit scalar.

### Integer division and remainder

TigrRev preserves signedness, operand width and both register inputs for
`DIV`, `DIVU`, `REM`, `REMU` and the four RV64 word forms. The generated
Tigr handles division by zero and signed overflow, rounds signed quotients
toward zero, and sign-extends word results even for unsigned operations.
[RISC-V M extension](https://docs.riscv.org/reference/isa/unpriv/m-st-ext.html)

Build the original fixture in WSL with GNU RISC-V binutils:

```sh
mkdir -p work/rv64-division
riscv64-linux-gnu-as -march=rv64g -o work/rv64-division/fixture.o tests/fixtures/acceptance-riscv-division.s
riscv64-linux-gnu-ld -static -o work/rv64-division/fixture work/rv64-division/fixture.o
```

From PowerShell, compare the decoder window and export and package each
function under the two-scalar argument ABI:

```powershell
$divisionDir = 'work/rv64-division'
.\tools\compare-objdump.ps1 -InputPath "$divisionDir/fixture.o" -FileOffset 64 `
  -Address 0 -InstructionCount 16 -Architecture riscv -StrictCount
foreach ($suffix in 'div', 'divu', 'rem', 'remu', 'divw', 'divuw', 'remw', 'remuw') {
    $name = "rv_$suffix"
    .\out\tigrrev.exe decompile-name "$divisionDir/fixture" $name "$divisionDir/$name.tg"
    if ($LASTEXITCODE -ne 0) { throw "Export failed for $name" }
    .\tools\package-tigr-candidate.ps1 -CandidatePath "$divisionDir/$name.tg" `
      -FunctionName $name -Arity 2 -ProjectDir "$divisionDir/$name-project" `
      -OutputPath "$divisionDir/$name.so"
    if ($LASTEXITCODE -ne 0) { throw "Packaging failed for $name" }
}
wsl.exe -- sh -c "daomai build tests/fixtures/verify-rv64-division.tg --path modules/tigr_process --path modules/tigr_posix -o /tmp/verify-rv64-division && /tmp/verify-rv64-division work/rv64-division/fixture --candidate-dir work/rv64-division"
```

The strict comparison matched GNU `objdump` on all 16 instructions in the
eight functions. QEMU RV64, the independent Python model and the generated Linux x64 shared
libraries agreed on 697 operand pairs, for 5,576 results. The corpus
includes signed minima divided by `-1`, zero divisors after 32-bit
truncation, high unsigned bits and seeded full-width operands. The generated
library comparison covers the eight isolated RV64 fixture functions.

### Arithmetic and ABI fixtures

`tools\test-riscv-reconstruction.ps1` includes a compressed conditional
branch and checks both outcomes against the original under QEMU and the
generated Tigr library on Linux x86-64. The full-width arithmetic cases
exercise `ADD`, `ADDI` and `SUB` across both signed 64-bit limits.
The generated helpers preserve the low 64 bits without requiring the host
to evaluate an overflowing signed expression. See
[the RISC-V integer computational instructions](https://github.com/riscv/riscv-isa-manual/blob/main/src/unpriv/rv32.adoc).
The word-arithmetic and shift
fixtures check both compressed and four-byte forms with full-width boundary
inputs. The shift fixture exercises left, logical-right, and
arithmetic-right shifts at 63 bits and their RV64 word counterparts at
31 bits. Its nine ABI calls matched the original on QEMU.

The register-shift fixture covers `SLL`, `SRL`, `SRA`, `SLLW`, `SRLW`,
and `SRAW`. The Tigr helper masks the shift count to six bits for RV64
register shifts and five bits for word shifts. Word results are
sign-extended after the shift. The replay checks counts 0, 31, 32, 63,
64, and −1, plus inputs whose low word and full register have opposite
signs. [RISC-V RV64I specification](https://docs.riscv.org/reference/isa/unpriv/rv64.html)

The RV64 loop fixtures cover a trailing condition in the loop body and a
leading condition in a separate header. They check empty entry, one
iteration, and repeated updates. After register SSA resolves the inputs,
the structured renderer initializes the live phi values from the entry
edge and stages all back-edge assignments before updating them. Extra
incoming edges or undefined phi inputs keep the control flow unresolved.

The guarded-loop fixture adds a bypass for an empty input. The renderer
checks the entry, back edge, bypass and join before nesting the loop, then
assigns the join's phi values from the exit edge of each arm. The fixture
matched the original under QEMU for five calls, including no iterations,
128 iterations and signed 32-bit overflow.

For the compiler-generated `sum_calls`, both the outer branch and loop now
use structured Tigr control flow. For the shared-library fixture in an APK,
a digest-bound direct call contract preserves the argument to `mix` and
links its register-only body from the same ELF. The fixture adapter supplies
a bounded guest buffer and removes saves and restores only for the verified
private frame. All 256 input pairs matched the full return register of the
RV64 reference under QEMU. The raw export reports its unresolved memory
effects. See [the APK fixture procedure](architecture/apk-context.md#verify-the-rv64-apk-fixture).

The mixed-width window also exercises reconstruction. Link
`acceptance-riscv-runner.s` with `rv.o` and run the result with
`qemu-riscv64`. The runner checks the full RV64 return register equals 40.

```sh
riscv64-linux-gnu-as -march=rv64gc -o work/cross-binutils/rv-runner.o tests/fixtures/acceptance-riscv-runner.s
riscv64-linux-gnu-ld -static -o work/cross-binutils/rv-original work/cross-binutils/rv-runner.o work/cross-binutils/rv.o
qemu-riscv64 work/cross-binutils/rv-original
```

Export the same six instructions and test the generated source in the
Linux x86-64 shared-library ABI harness:

```powershell
.\out\tigrrev.exe decompile-region work\cross-binutils\rv.o 82 6 work\cross-binutils\rv-mixed.tg 18
.\tools\test-tigr-candidate-abi.ps1 -CandidatePath work\cross-binutils\rv-mixed.tg `
  -FunctionName runtime_18 -Arity 0 -ExpectedValue 40 `
  -ProjectDir work\cross-binutils\rv-candidate-project -OutputPath work\cross-binutils\rv-candidate.so
```

The harness verified the exported zero-argument function returned 40.
