# Candidate shared-library packaging

## Package a reconstructed Dalvik method

```powershell
.\tools\package-dex-scalar.ps1 -InputPath work\app.apk -DexMember classes2.dex -CodeOffset 400 -ProjectDir work\dex-package -OutputPath work\libscalar.so
```

Omit `-DexMember` for a standalone DEX. Get the decimal method offset from
`symbols` or the member's `dex-symbols` report. The script exports the
method, derives its function name and arity from the validated DEX
prototype, and packages it with the Linux x86-64 library builder.
[Dalvik export subset](dex.md#export-a-scalar-method-to-tigr)

The C-facing contract is `tigrrev-i64/1`, with zero to four `int64_t`
arguments and one `int64_t` result. A Dalvik `int` argument uses the low
32 bits and an `int` result is sign-extended. A Dalvik `long` uses all
64 bits. A Dalvik `byte` or `short` uses the low 8 or 16 bits as a signed
value. A Dalvik `char` uses the low 16 bits as an unsigned value. The
origin manifest also records the exact DEX prototype. The
artifact includes the function symbol, `tigr_i64_contract`, and
`tigr_i64_call_0`. The `.dex-origin.txt` sidecar records the input and
DEX member digests, method offset, source hash and library hash. The
`.abi-manifest.txt` sidecar records the ELF and symbol verification.

Use the function name and contract from the origin manifest to replay a
CSV in WSL. Each row contains the integer arguments followed by the
expected result. Both the direct export and checked callback are called
for every numeric row, including results returned by a Dalvik handler.
Use `ArithmeticException` as the expected value for an uncaught zero divisor. The
harness then calls the checked callback, which must return status `1`
and leave the result buffer unchanged.

```text
daomai build tools/candidate_abi_harness.tg --path modules/tigr_process --path modules/tigr_posix -o /tmp/candidate_abi_harness
/tmp/candidate_abi_harness --cases SO FUNCTION CONTRACT ARITY CSV
```

This packaging path uses the Linux x86-64 ELF target. The installed
DaoMai 0.2.29 rejects Android shared-library emission.

## Compare reconstructed code on Android ARM64

```powershell
.\tools\test-android-arm64-reconstruction.ps1 -DeviceSerial SERIAL
```

The replay uses an ARM64 Android device, DaoMai, ADB and the WSL AArch64 GNU
assembler and linker. It builds a source-backed ELF shared library with five
scalar stack-pair functions and exports their Tigr candidates from that
library. An Android reference executable loads the original library through
the Android linker. A second Android executable calls the five generated
Tigr functions with the same binary input.

Run the script with `-HostOnly` to build both programs and exercise the
positive and negative ELF checks without an ADB device. Run with a device
serial to compare results at runtime.

On Android ARM64 API 36 with DaoMai 0.2.29, both executables produced the same
1,685 signed 64-bit results over 81 boundary pairs and 256 seeded operand
pairs. The five functions exercise register aliasing, wrapping subtraction
and zero extension of word loads. The test checks the static exports and the
digests of staged files, and compares full result files. The output and
candidates stay under ignored `work/`. The verified Tigr artifact is an
executable. Android shared-library emission and arbitrary JNI behavior
require separate verification.

## Package existing Tigr source

TigrRev now has a deliberately narrow packaging contract for reconstructed
functions:

```text
tigrrev package-candidate CANDIDATE FUNCTION ARITY PROJECT_DIR
tools\package-tigr-candidate.ps1 \
  -CandidatePath work\candidate.tg \
  -FunctionName identity -Arity 0 \
  -ProjectDir work\pack-identity \
  -OutputPath work\identity.so -Target linux-x64
```

The generated scratch project contains `tigr.toml`, `port.tg` and
`bridge.tg`; it is never created in the repository root. The current ABI is
`tigrrev-i64/1`: zero to four signed integer arguments and one signed integer
result. The bridge exports the contract callbacks and also exports the
requested candidate function name with that integer ABI. It is useful for
proving packaging and call boundaries, not for pretending that arbitrary
JNI/native signatures are equivalent.

### Replay a native x86-64 scalar candidate

Compile `tests/fixtures/acceptance-compiler.c` as a Linux x86-64 shared
library with `gcc -O2 -fPIC -shared`, then locate its `arithmetic` symbol.
The measured build used address `4368`. Export that bounded function and
package the resulting Tigr with the declared arity of two.

```powershell
.\out\tigrrev.exe export-tigr work\reference-x64.so 4368 work\arithmetic.tg
.\tools\package-tigr-candidate.ps1 -CandidatePath work\arithmetic.tg `
  -FunctionName arithmetic -Arity 2 -ProjectDir work\arithmetic-package `
  -OutputPath work\arithmetic.so
```

To check the result, build a CSV with a direct call to the original C
function for each pair of inputs. Its arguments and result use `uint32_t`.
The Tigr library uses `tigrrev-i64/1`, consumes the low 32 bits of each
argument and returns the zero-extended result. In WSL, replay the same
CSV with `candidate_abi_harness.tg --cases` and contract
`tigrrev-i64/1:arithmetic:2`. Include signed host inputs and inputs with
bits set above bit 31 to exercise truncation and wraparound.

The packaging helper now rejects output paths outside ignored local-work
directories and runs `verify-shared-library-abi.ps1` after the compiler. The
DaoMai toolchain currently reports that shared libraries are unsupported
for `android-arm64`; the helper therefore defaults to `linux-x64`. Android
candidate source can still be compiled as an executable, or packaged later
when the toolchain gains Android shared-library support.

For a Linux artifact, verify both the ABI symbol and an actual call from WSL:

```text
wsl nm -D /mnt/e/path/to/candidate.so
wsl python3 <authorized-contract-harness>
```

The harness must check the contract string, return status, result value,
errors and representative inputs. A successful `DYN` ELF or one passing call
does not prove equivalence to the original `.so`; compare the original and
candidate call/memory traces as described in
[`llm-runtime-analysis.md`](llm-runtime-analysis.md).

For the narrow `tigrrev-i64/1` smoke contract, the repository helper performs
packaging plus a real WSL `ctypes` call. It supports arity 0–4 when integer
arguments are supplied as a comma-separated list:

```powershell
.\tools\test-tigr-candidate-abi.ps1 `
  -CandidatePath work\identity.tg `
  -FunctionName identity -Arity 0 `
  -ProjectDir work\pack-identity-current `
  -OutputPath work\identity-current.so `
  -ExpectedValue 7
```

It checks the exported function, contract string and callback result. This is
an ABI smoke test, not a claim that the candidate matches an arbitrary
original library. For example, `-Arity 1 -Arguments 41 -ExpectedValue 42`
checks an `add_one(arg0)` candidate.

The RV64 fixture `tests/fixtures/acceptance-riscv-abi.s` reads `a2` before
`a0` and skips `a1`. The Tigr export still takes three parameters in ABI
order. QEMU's original and both Linux x86-64 candidate entry points agreed
on these full-width return values:

| Inputs | Result |
| --- | ---: |
| `7,777,40` | 33 |
| `-7,8,19` | 26 |
| `100,-12,-5` | -105 |

Assemble the fixture with `riscv64-linux-gnu-as -march=rv64g` and link it
statically with `riscv64-linux-gnu-ld`. Run the executable with
`qemu-riscv64` to check the three cases. Export two instructions from file
offset 64 and address 0 of the relocatable object using `decompile-region`,
then call the resulting `runtime_0` with arity 3. The harness also verifies
that the callback rejects a result buffer capacity below eight bytes.

The RV64 `tests/fixtures/acceptance-riscv-branch.s` fixture uses `beq`
to choose two distinct return blocks. Assemble and link it as above, then
use `decompile-region` with file offset 64, count 5 and address 0 of the
relocatable object. The Linux x86-64 `runtime_0` export takes two signed
integer arguments. QEMU's original and the candidate agreed on both
paths: `-12,-12` returned `-5` and `41,42` returned `36`.

The RV64 `tests/fixtures/acceptance-riscv-join.s` fixture merges register
values from two branches and uses the merged value in a final addition.
Assemble for `rv64g`, link statically and run the original with QEMU.
Export seven instructions at file offset 64 and address 0 of the
relocatable object. The two-argument Linux x86-64 candidate agreed with
the original for `-12,-12` (result `-17`) and `41,42` (result `78`).
TigrRev emits assignments on the incoming edges of a verified two-arm
join. Joins that cannot be resolved retain a reconstruction warning.

The RV64 `tests/fixtures/acceptance-riscv-stack.s` fixture stores an
intermediate value on its stack and reloads it after updating the source
register. Assemble for `rv64g`, link statically and run the original with
`qemu-riscv64`. Export `rv_spill` by name from the linked ELF, or export
eight instructions at file offset 64 and address 0 of the relocatable
object. The Linux x86-64 candidate agreed with the original for `41,42`
(result `9`) and `27,-2` (result `-51`).

This promotion applies to a single-block RV64 candidate with a balanced
stack frame and initialized, aligned 64-bit slots wholly inside the frame.
The reconstruction keeps memory warnings for unproven cases, including
mixed-width stores and frame-external accesses.

Run the five source-backed RV64 reconstruction fixtures from Windows with:

```powershell
.\tools\test-riscv-reconstruction.ps1
```

The gate requires DaoMai on Windows and GNU RISC-V Binutils, QEMU user mode
(`qemu-riscv64`) and Python 3 in WSL. With an extracted Binutils toolchain,
pass `-WslBinutilsDirectory /path/to/bin` and use the toolchain's library
environment if required. The gate builds the strict CLI, runs each original
under QEMU, compares instruction boundaries and mnemonics, exports by symbol
name with zero warnings, packages each candidate once, and checks ten ABI
input/output cases through the direct export and callback. Per-run artifacts
are saved under `work/reconstruction/` with labeled disassembly logs under
`work/external/`.

The AArch64 fixture `tests/fixtures/acceptance-aarch64-branch.s` reads
`x2` before `x0` and leaves `x1` unused. Assemble with
`aarch64-linux-gnu-as`, link statically with `aarch64-linux-gnu-ld`,
and run the original with `qemu-aarch64`. Export `arm64_difference` by
name from the linked ELF and package it with arity 3. The Linux x86-64
candidate retained the three argument positions and matched both
`cbz` paths: `-11,77,-11` returned `7` and `22,1,2` returned `-15`.
The companion `tests/fixtures/acceptance-aarch64-word-branch.s` checks
`CBZ Wn` and `CBNZ Wn`. Build and run it with the same AArch64 toolchain.
Export `arm64_cbz_word` and `arm64_cbnz_word` by name and package each
with arity 1. QEMU and both Linux x86-64 candidates returned `1` for
`0x100000000` and `2` for `0x100000001`. The reconstructed tests mask
the SSA value to its low 32 bits. A W-register definition without modeled
zero extension invalidates the older X value and can still cause a warning.

The `tests/fixtures/acceptance-aarch64-move-wide.s` fixture checks
`MOVZ`, `MOVN` and `MOVK` lane semantics. The AArch64 original ran under
QEMU. The Linux x86-64 candidates agreed for four ABI cases:
`arm64_word_insert(4294967296)` returned `7`,
`arm64_word_insert(4294967297)` returned `1`,
`arm64_word_constant()` returned `3989534874`, and
`arm64_wide_constant()` returned `-9223372036854775807`.
The result of a W-form move updates the full X register with zero extension.
The X-form high lane uses signed bit patterns to preserve bit 63.

The combined helper performs packaging and, when both traces are provided,
fails unless `trace-compare` reports matching calls, effects and ABI register
checkpoints:

```powershell
.\tools\validate-tigr-candidate.ps1 `
  -CandidatePath work\candidate.tg `
  -FunctionName identity -Arity 0 `
  -ProjectDir work\pack-identity `
  -OutputPath work\identity.so `
  -OriginalBinary work\original.so `
  -OriginalTrace work\trace-original.txt `
  -RebuiltTrace work\trace-rebuilt.txt `
  -RequireTrace
```

The validator also inspects the produced artifact as ELF, prints its SHA-256,
and writes a sidecar `<output>.manifest.txt`. This proves artifact identity
and format. `-RequireTrace` makes omission of the original/rebuilt trace a
hard failure; matching metadata still does not prove source-level or semantic
equivalence.

For an independent post-build ABI check, run:

```powershell
.\tools\verify-shared-library-abi.ps1 `
  -ArtifactPath work\identity.so `
  -Target linux-x64 `
  -ExpectedExport identity,tigr_i64_contract,tigr_i64_call_0
```

The verifier requires a non-empty `ET_DYN` artifact with `PT_LOAD` and
`PT_DYNAMIC`. It checks the expected little-endian ELF class and machine
with WSL `readelf` and rejects executables flagged `DF_1_PIE`. It checks
case-sensitive export names with `nm -D`, records the SHA-256 and writes a
local `*.abi-manifest.txt`. Android loader, JNI and runtime call validation
use a separate on-device gate. [ELF dynamic linking specification](https://gabi.xinuos.com/elf/09-dynamic.html)

Add `-RunAbiSmoke` to the validator to run the WSL export/callback check in the
same workflow. Supply `-AbiArguments "41" -ExpectedValue 42` for the
one-argument `add_one` example. The ABI smoke is intentionally separate from
the trace-equivalence gate.

Pass `-RequireElfLinkage` to `validate-tigr-candidate.ps1` when the rebuilt
ELF must retain the same declared SONAME and dependency order as the
original. Both trace files and `-OriginalBinary` are required with this
option. For a static preflight, use `tigrrev compare-elf-linkage ORIGINAL REBUILT`.

## Latest local ABI smoke

On 2026-12-18, `work\identity.tg` was packaged as a local Linux x86-64
`ET_DYN` artifact and verified with the zero-argument `tigrrev-i64/1` contract.
The artifact SHA-256 was
`17C8C951A847C168019520C9E6520EDDAB0DE16AA2875F19A0C7D79BEAD509B1`, and the
WSL call returned `7`. This proves the narrow packaging/call boundary only;
it does not validate an arbitrary recovered JNI or ARM64 function.
