# SSA baseline

`engine/ssa.tg` versions register values over the CFG. A write creates a
deterministic name such as `eax#1`; reads refer to the current version. At a
block with predecessor values that differ, TigrRev emits a `PhiNode` and keeps
the incoming SSA names in predecessor order.

Each SSA build indexes instruction addresses, native register slots, and
predecessor blocks once. If two input instructions share an address, it uses
the first one, as in the CFG lookup. Missing instructions retain an explicit
`unknown` operation. A missing predecessor stays in its original position
and contributes `undef` to the phi. The canonical register order still
determines version and phi order, and Dalvik still uses numeric word slots.

The register universe includes both the original x86 names and AArch64
`x0`-`x30`/`sp` names. Memory reads and writes are carried through SSA
instructions as address-based facts. Exact slot stores can now resolve later
loads to the stored SSA value; conflicting predecessor values produce an
explicit `memory_phi_<slot>` marker. The pseudocode renderer turns that marker
into an explicit uncertain-memory read, and Tigr source export reports a
semantic-gap warning instead of emitting the slot expression as if it were a
known value.

For little-endian AArch64 scalar stack spills, an integer store can supply
a later load when both use the same incoming `SP` version and the store
contains the entire load range. SSA retains the stored value and the
load's bit shift from the start of the store. For 8-, 16-, and 32-bit
loads, the renderer shifts before masking to the transfer width and
applying the encoded sign extension. A W destination clears the upper half
of the corresponding X register. Private-frame promotion carries the same
shift into exported Tigr source.
When `X29` is assigned from `SP` with an immediate displacement, SSA
combines that displacement with each signed frame-relative offset. A
frame-relative access can therefore alias an SP-relative access in the same
stack version. Loop overlap checks use the same byte ranges. A changed
frame-register value needs its own proven relationship, and opaque calls
still invalidate memory facts.
Disjoint immediate stack stores preserve the fact. Overlapping stores
invalidate it. The resolver needs a single containing store and leaves
loads that span separate stores unresolved. At a join, a contained load
can reuse the fact when all predecessors carry the same covering value.
Conflicting covering values keep the memory-join warning.
A store through an unmodeled address, an opaque call, or an unknown encoding
can invalidate prior memory evidence. Pair loads and stores preserve their
pre- or post-index writeback in TigrIL. A pre-index pair store can establish
its two facts relative to the new SP, while a post-index pair load reads
its two facts relative to the incoming SP before the update.

Regression cases cover a disjoint halfword store, an overlapping halfword
store, and stack changes by arithmetic and by `ldp` writeback. The
source-backed fixture is runnable independently under QEMU AArch64. It checks
five machine-code return values before the SSA and export tests check which
loads have sufficient evidence for forwarding. See [CLI export](decompile-cli.md)
for the private-frame elimination rule.

```sh
mkdir -p work/arm64-stack-memory
aarch64-linux-gnu-as tests/fixtures/arm64-stack-memory.s -o work/arm64-stack-memory/fixture.o
aarch64-linux-gnu-ld work/arm64-stack-memory/fixture.o -o work/arm64-stack-memory/fixture.elf
qemu-aarch64 work/arm64-stack-memory/fixture.elf
daomai run --strict --path . tests/memory_ssa_test.tg
daomai run --strict --path . tests/arm64_stack_export_test.tg
```

The narrow-stack fixture contains `narrow_byte`, `narrow_half`, and
`narrow_word`. Its runner consumes binary little-endian signed 64-bit inputs
and writes one three-result record per input in that order. Build and run it
with GNU Binutils and QEMU:

```sh
mkdir -p work/arm64-stack-narrow
aarch64-linux-gnu-as tests/fixtures/arm64-stack-narrow.s -o work/arm64-stack-narrow/fixture.o
aarch64-linux-gnu-ld work/arm64-stack-narrow/fixture.o -o work/arm64-stack-narrow/fixture
qemu-aarch64 work/arm64-stack-narrow/fixture < work/arm64-stack-narrow/samples.i64le \
    > work/arm64-stack-narrow/results.i64le
```

Export each symbol by address with `export-tigr` and package it with the
one-argument `tigrrev-i64/1` contract. Pair each input with the corresponding
result column as a CSV for `tools/candidate_abi_harness.tg --cases`.
The direct Linux x86-64 exports and checked ABI callbacks each matched QEMU
on 4,137 inputs per function, including signed 64-bit boundaries and values
around the 8-, 16-, and 32-bit truncation boundaries.
[Candidate packaging and replay](repackaging.md#replay-a-native-x86-64-scalar-candidate)

The signed-stack fixture uses the same build and input protocol in
`work/arm64-stack-signed` with `tests/fixtures/arm64-stack-signed.s`. It emits
five results per input in this order: `signed_byte_x`, `signed_byte_w`,
`signed_half_x`, `signed_half_w`, and `signed_word_x`. GNU `objdump` agreed
with TigrRev on the instruction boundaries and all five signed-load
operands. Each generated Linux x86-64 export and checked ABI callback
matched QEMU on 4,137 inputs per function. The inputs include sign-bit
boundaries for all three transfer widths.

### Reloads inside a wider store

The slice fixture stores a doubleword and reloads an unsigned byte, a
signed halfword, or an unsigned word at offsets 1, 2, and 4 inside it.
QEMU AArch64, the Python byte model and the three generated Linux x64
shared libraries agreed on 822 results from 274 inputs. Regression tests
also cover a load that crosses the store boundary, an intervening
overwrite, an opaque call and a join with conflicting incoming values.

```sh
mkdir -p work/arm64-stack-slice
aarch64-linux-gnu-as tests/fixtures/arm64-stack-slice.s -o work/arm64-stack-slice/fixture.o
aarch64-linux-gnu-ld -static work/arm64-stack-slice/fixture.o -o work/arm64-stack-slice/fixture
```

```powershell
$dir = 'work/arm64-stack-slice'
.\tools\compare-objdump.ps1 -InputPath "$dir/fixture" -FileOffset 0xb0 `
  -Address 0x4000b0 -InstructionCount 15 -Architecture arm64 -StrictCount
foreach ($name in 'slice_byte', 'slice_half', 'slice_word') {
    .\out\tigrrev.exe decompile-name "$dir/fixture" $name "$dir/$name.tg"
    if ($LASTEXITCODE -ne 0) { throw "Export failed for $name" }
    .\tools\package-tigr-candidate.ps1 -CandidatePath "$dir/$name.tg" `
      -FunctionName $name -Arity 1 -ProjectDir "$dir/$name-project" -OutputPath "$dir/$name.so"
    if ($LASTEXITCODE -ne 0) { throw "Packaging failed for $name" }
}
wsl.exe -- sh -c "daomai build tests/fixtures/verify-arm64-stack-slice.tg --path modules/tigr_process --path modules/tigr_posix -o /tmp/verify-arm64-stack-slice && /tmp/verify-arm64-stack-slice $dir/fixture --candidate-dir $dir"
```

### Computed AArch64 indirect targets

`dispatch` can use the local AArch64 SSA definitions in a file-backed
window of up to 4,096 instructions. It follows nonnegative constants,
image-relative addresses, register copies and proven 64-bit reloads.
For the exact 64-bit form `(x XOR -x) + ((x AND -x) << 1)`, modular
carry addition proves a zero contribution. The matcher verifies both
operand pairs, the negation and the shift before preserving any remaining
address term.

The report labels the result `ssa-computed-register` only when the
resulting address is aligned and maps to executable file bytes. It
preserves the indirect branch or call. The proof stays within a single
SSA block and stops at opaque calls or unknown instructions. Runtime
execution and the target's ABI require separate evidence.

```sh
mkdir -p work/arm64-computed-dispatch
aarch64-linux-gnu-as tests/fixtures/arm64-computed-dispatch.s -o work/arm64-computed-dispatch/fixture.o
aarch64-linux-gnu-ld -static work/arm64-computed-dispatch/fixture.o -o work/arm64-computed-dispatch/fixture
qemu-aarch64 work/arm64-computed-dispatch/fixture
```

The reference fixture compares the branch result with an inline
calculation on six inputs, including signed boundaries. With the tested
GNU linker layout, `tigrrev dispatch work/arm64-computed-dispatch/fixture
176 7 4194480` reports `dispatch_target` at decimal address `4194508`.

### Scalar pair stores in private AArch64 frames

An offset-only `STP` of two W or two X registers relative to `SP` records
two consecutive stack ranges. Each range keeps its own source value, and
a later scalar load can read one lane or a contained slice of that lane.
A disjoint pair store preserves earlier spill facts. An overlapping write
invalidates the affected fact. Tigr export can eliminate the store when
the raw encoding proves that both lanes fit in an isolated, balanced
private frame. Vector pairs and loads that would combine two independent
facts remain conservative.
[Arm STP instruction reference](https://support.arm.com/documentation/100076/0100/A64-Instruction-Set-Reference/A64-Data-Transfer-Instructions/STP)

The source-backed fixture reloads each X lane, each W lane, and a signed
halfword inside the second W lane. QEMU AArch64, a Python model and the
generated Linux x64 shared libraries agreed on 2,725 results over 545
operand pairs. The checked ABI callbacks agreed on the same cases. SSA
and export tests also cover a disjoint spill, a write overlapping just
one lane, and a pair whose second lane extends past the frame.

```sh
mkdir -p work/arm64-stack-pair
aarch64-linux-gnu-as tests/fixtures/arm64-stack-pair.s -o work/arm64-stack-pair/fixture.o
aarch64-linux-gnu-ld -static work/arm64-stack-pair/fixture.o -o work/arm64-stack-pair/fixture
```

```powershell
$dir = 'work/arm64-stack-pair'
.\tools\compare-objdump.ps1 -InputPath "$dir/fixture" -FileOffset 0xb0 `
  -Address 0x4000b0 -InstructionCount 25 -Architecture arm64 -StrictCount
foreach ($name in 'pair_x_first', 'pair_x_second', 'pair_w_first', 'pair_w_second', 'pair_w_second_signed_half') {
    .\out\tigrrev.exe decompile-name "$dir/fixture" $name "$dir/$name.tg"
    if ($LASTEXITCODE -ne 0) { throw "Export failed for $name" }
    .\tools\package-tigr-candidate.ps1 -CandidatePath "$dir/$name.tg" `
      -FunctionName $name -Arity 2 -ProjectDir "$dir/$name-project" -OutputPath "$dir/$name.so"
    if ($LASTEXITCODE -ne 0) { throw "Packaging failed for $name" }
}
wsl.exe -- sh -c "daomai build tests/fixtures/verify-arm64-stack-pair.tg --path modules/tigr_process --path modules/tigr_posix -o /tmp/verify-arm64-stack-pair && /tmp/verify-arm64-stack-pair $dir/fixture --candidate-dir $dir"
```

### Scalar pair loads in private AArch64 frames

An offset-only `LDP` relative to `SP` can resolve each destination
independently. The two source values come from the memory state before the
load. For W destinations each result is masked to 32 bits, clearing the
upper half of the corresponding X register. If the two W lanes read the
low and high halves of one X spill, each carries its own bit shift.
Promotion requires two distinct destinations, two known source values,
and both lane ranges wholly inside the private frame. Vector pairs and
pairs with a zero or repeated destination remain explicit in the analysis.
The writeback case below also checks the frame endpoints.
[Arm LDP instruction reference](https://documentation-service.arm.com/static/6245c734b059dc5ff9a8bdab#page=911)

The fixture covers both X lanes, reversed destination order, and low and
high W results from a single X store. GNU `objdump` matched all 29
instructions in the five leaf functions. QEMU AArch64, a Python model,
and the Linux x64 libraries agreed on 2,405 results across 481 argument pairs.
The checked ABI callbacks matched on the same corpus.

```sh
mkdir -p work/arm64-stack-pair-load
aarch64-linux-gnu-as tests/fixtures/arm64-stack-pair-load.s -o work/arm64-stack-pair-load/fixture.o
aarch64-linux-gnu-ld -static work/arm64-stack-pair-load/fixture.o -o work/arm64-stack-pair-load/fixture
```

```powershell
$dir = 'work/arm64-stack-pair-load'
.\tools\compare-objdump.ps1 -InputPath "$dir/fixture" -FileOffset 0xb0 `
  -Address 0x4000b0 -InstructionCount 29 -Architecture arm64 -StrictCount
foreach ($name in 'pair_load_x_first', 'pair_load_x_second', 'pair_load_x_cross', 'pair_load_w_low', 'pair_load_w_high') {
    $arity = if ($name -like 'pair_load_x_*') { 2 } else { 1 }
    .\out\tigrrev.exe decompile-name "$dir/fixture" $name "$dir/$name.tg"
    if ($LASTEXITCODE -ne 0) { throw "Export failed for $name" }
    .\tools\package-tigr-candidate.ps1 -CandidatePath "$dir/$name.tg" `
      -FunctionName $name -Arity $arity -ProjectDir "$dir/$name-project" -OutputPath "$dir/$name.so"
    if ($LASTEXITCODE -ne 0) { throw "Packaging failed for $name" }
}
wsl.exe -- sh -c "daomai build tests/fixtures/verify-arm64-stack-pair-load.tg --path modules/tigr_process --path modules/tigr_posix -o /tmp/verify-arm64-stack-pair-load && /tmp/verify-arm64-stack-pair-load $dir/fixture --candidate-dir $dir"
```

### Pair writeback at private frame boundaries

A pre-index `STP` can allocate the private frame and a post-index `LDP`
can release it. Either endpoint can instead use the corresponding immediate
`SUB SP` or `ADD SP`. The exporter checks the actual encoded frame size,
16-byte alignment, both lane ranges, and matching allocation and release.
Only register-only instructions can follow the release before `RET`.
Writeback in the body or an unbalanced release keeps the frame warning.

The W and X fixture leaves cover crossed destinations, mixed allocation
and release forms, and arithmetic after the frame is released. The QEMU
runner also checks that each call restores SP. The generated Linux x64
libraries and their checked ABI callbacks matched 1,600 results over
400 operand pairs. GNU `objdump`
agreed across all 18 instructions in the four leaves.

```sh
mkdir -p work/arm64-stack-pair-writeback
aarch64-linux-gnu-as tests/fixtures/arm64-stack-pair-writeback.s -o work/arm64-stack-pair-writeback/fixture.o
aarch64-linux-gnu-ld -static work/arm64-stack-pair-writeback/fixture.o -o work/arm64-stack-pair-writeback/fixture
```

```powershell
$dir = 'work/arm64-stack-pair-writeback'
.\tools\compare-objdump.ps1 -InputPath "$dir/fixture" -FileOffset 0xb0 `
  -Address 0x4000b0 -InstructionCount 18 -Architecture arm64 -StrictCount
foreach ($name in 'pair_wb_cross', 'pair_wb_pre', 'pair_wb_post', 'pair_wb_word') {
    .\out\tigrrev.exe decompile-name "$dir/fixture" $name "$dir/$name.tg"
    if ($LASTEXITCODE -ne 0) { throw "Export failed for $name" }
    .\tools\package-tigr-candidate.ps1 -CandidatePath "$dir/$name.tg" `
      -FunctionName $name -Arity 2 -ProjectDir "$dir/$name-project" -OutputPath "$dir/$name.so"
    if ($LASTEXITCODE -ne 0) { throw "Packaging failed for $name" }
}
wsl.exe -- sh -c "daomai build tests/fixtures/verify-arm64-stack-pair-writeback.tg --path modules/tigr_process --path modules/tigr_posix -o /tmp/verify-arm64-stack-pair-writeback && /tmp/verify-arm64-stack-pair-writeback $dir/fixture --candidate-dir $dir"
```

### AArch64 private frames with a frame pointer

After `MOV x29, SP`, SSA can associate an immediate access through that
version of `x29` with the spill facts for the copied SP. A later write
to `x29` needs new address evidence. This lets a load through one base
reuse a store through the other when both refer to the same bytes.

For source export, TigrRev recognizes the paired save of incoming
`x29` and `x30`, followed by `MOV x29, SP`, and the matching paired
restore and frame release. It verifies both original linkage values at
the restore and reserves their 16 bytes from local spill accesses. The
proof applies to bounded leaf functions with this frame layout. A local
load or store covering the saved linkage keeps the frame warning.
The exporter also recognizes a separate `SUB SP`, an offset `STP X29, X30`,
and `ADD X29, SP, #offset` bound to that saved pair. This form must restore
the pair from the same offset before `ADD SP`. The checked byte ranges
include locals below X29, and returning branches must reach the restore.
[AAPCS64 frame records](https://github.com/ARM-software/abi-aa/blob/main/aapcs64/aapcs64.rst#the-frame-pointer)

The fixture mixes SP and FP accesses and includes a signed halfword read
inside a wider spill. One function overwrites the live link register before
the restore. The AArch64 runner checks SP, FP and LR at return. The Linux
x64 libraries and their checked ABI callbacks matched QEMU and the Python
model on 904 results over 452 input pairs. GNU `objdump` agreed across all
16 instructions.

```sh
mkdir -p work/arm64-frame-pointer
aarch64-linux-gnu-as tests/fixtures/arm64-frame-pointer.s -o work/arm64-frame-pointer/fixture.o
aarch64-linux-gnu-ld -static work/arm64-frame-pointer/fixture.o -o work/arm64-frame-pointer/fixture
```

```powershell
$dir = 'work/arm64-frame-pointer'
.\tools\compare-objdump.ps1 -InputPath "$dir/fixture" -FileOffset 0xb0 `
  -Address 0x4000b0 -InstructionCount 16 -Architecture arm64 -StrictCount
foreach ($name in 'fp_mix', 'fp_narrow_half') {
    $arity = if ($name -eq 'fp_mix') { 2 } else { 1 }
    .\out\tigrrev.exe decompile-name "$dir/fixture" $name "$dir/$name.tg"
    if ($LASTEXITCODE -ne 0) { throw "Export failed for $name" }
    .\tools\package-tigr-candidate.ps1 -CandidatePath "$dir/$name.tg" `
      -FunctionName $name -Arity $arity -ProjectDir "$dir/$name-project" -OutputPath "$dir/$name.so"
    if ($LASTEXITCODE -ne 0) { throw "Packaging failed for $name" }
}
wsl.exe -- sh -c "daomai build tests/fixtures/verify-arm64-frame-pointer.tg --path modules/tigr_process --path modules/tigr_posix -o /tmp/verify-arm64-frame-pointer && /tmp/verify-arm64-frame-pointer $dir/fixture --candidate-dir $dir"
```

To replay the separate-allocation variant, assemble with
`--defsym displaced_frame=1` and use 20 instructions in the strict
disassembly comparison. The same two signatures, export commands and
differential corpus apply. This variant also matched 904 results over
452 input pairs and preserved SP, FP and LR on the AArch64 return path.

### Private frames across forward branches

The exporter can eliminate a private frame across forward `CBZ`, `CBNZ`,
direct `B`, and `B.cond` edges backed by a recognized `CMP`. It checks
instruction coverage, the encoded branch targets and CFG predecessors.
Each returning path must reach the common frame release before the final
return. Exits from the symbol, branches that bypass release, and conflicting
memory at a required reload leave the frame unresolved. A bounded stack loop
can qualify under the separate proof below.

A direct jump to the next emitted block becomes fall-through when the CFG
gives that block exactly one predecessor. An unresolved jump keeps its evidence
and raises a runtime error if the generated candidate reaches it. Calls to
unbound memory adapters also raise a runtime error. Private-frame promotion
accepts scalar `MOVZ`, `MOVN` and `MOVK` writes to argument and scratch
registers when the encoded halfword lane fits the register width.

At a proven diamond, structured rendering assigns each joined register
value in the arm that produced it. For `B.cond`, the predicate uses the
SSA values read by the comparison, even when a later load replaces one of
those registers. The proof supports equality and signed and unsigned
ordered conditions. Conditions that need a separate overflow or sign-flag
model retain the frame warning.
[Arm B.cond instruction reference](https://support.arm.com/documentation/ddi0602/2026-09/Base-Instructions/B-cond--Branch-conditionally-)

The fixture covers a jump to the next block before `CBZ W2`, `CBNZ X2` with a frame pointer, signed
`B.GT` after a 32-bit compare, unsigned `B.HI` with a shifted
immediate, and `B.LT` across a flag-preserving load. The five generated
Linux x64 libraries and their checked ABI callbacks matched QEMU and
Python on 8,200 results over 1,640 input triples. GNU `objdump` matched
all 46 instructions in the five function windows.

```sh
mkdir -p work/arm64-stack-branch
aarch64-linux-gnu-as tests/fixtures/arm64-stack-branch.s -o work/arm64-stack-branch/fixture.o
aarch64-linux-gnu-ld -static work/arm64-stack-branch/fixture.o -o work/arm64-stack-branch/fixture
```

```powershell
$dir = 'work/arm64-stack-branch'
.\tools\compare-objdump.ps1 -InputPath "$dir/fixture" -FileOffset 0xb0 `
  -Address 0x4000b0 -InstructionCount 46 -Architecture arm64 -StrictCount
foreach ($name in 'branch_stack_sp', 'branch_stack_fp', 'branch_stack_signed', 'branch_stack_unsigned', 'branch_stack_cmp_live') {
    .\out\tigrrev.exe decompile-name "$dir/fixture" $name "$dir/$name.tg"
    if ($LASTEXITCODE -ne 0) { throw "Export failed for $name" }
    .\tools\package-tigr-candidate.ps1 -CandidatePath "$dir/$name.tg" `
      -FunctionName $name -Arity 3 -ProjectDir "$dir/$name-project" -OutputPath "$dir/$name.so"
    if ($LASTEXITCODE -ne 0) { throw "Packaging failed for $name" }
}
wsl.exe -- sh -c "daomai build tests/fixtures/verify-arm64-stack-branch.tg --path modules/tigr_process --path modules/tigr_posix -o /tmp/verify-arm64-stack-branch && /tmp/verify-arm64-stack-branch $dir/fixture --candidate-dir $dir"
```

### Private frames across read-only loops

For a loop with an adjacent preheader, a `CBZ`, `CBNZ`, or `CMP` and
`B.cond` guard, one body
block with a direct back edge, and one exit, TigrRev records the registers
written in the loop. Unchanged registers retain their incoming SSA values.
Loop-carried values get phis and the renderer copies the next values
before replacing the current ones.

When the guard and body use modeled instructions and have no memory
writes or calls, SSA can keep the stack facts from the preheader across
the back edge. Private-frame export accepts that back edge after checking
its encoded destination and the common frame release. For `B.cond`, the
structured condition uses the operand versions read at a recognized
`CMP` in the header. The predicate is evaluated each iteration and the
width and signedness follow the encoded comparison and branch. Flag
clobbers after `CMP` and conditions that need unmodeled flags prevent
this structured export.

The condition can also be at the end of a single loop block. TigrRev
checks that the encoded backward branch targets the start of that block
and that the other edge falls through toward frame release. The body runs
before the first test. Values feeding the next iteration are copied only
after the test takes the back edge. The same stack range checks apply.

### Private frames across loops with stack stores

SSA also handles fixed-offset stores of known width and no writeback.
SP must stay unchanged through the loop. For an x29-relative store, x29
must stay unchanged too, and its incoming SSA value must identify the
same SP version. At the header, each incoming stack value survives only
if its byte range is disjoint from every loop store. An overlapping store
can still supply a later load in the same iteration when it covers that
load. Calls and stores with unresolved addresses leave the frame unresolved.
For offset-only `STP` and `LDP` of scalar W or X registers, SSA tracks the
two adjacent ranges separately. A preheader value survives only when
neither store lane overlaps it. The private-frame check verifies the
encoded range of each lane before promoting the pair to Tigr values.

The fixture covers read-only loops, scratch stores through SP and x29,
signed and unsigned header comparisons, loops with `CBNZ` or `B.GT` at
the end, and a loop that stores and reloads W and X pairs next to an
invariant spill. The unsigned test reloads a compared register between
`CMP` and the branch. The runner checks SP and x29 after each call and
sets a high bit outside the W counter's low 32 bits. QEMU, Python, and
the rebuilt Linux x64 shared libraries agreed on 1,467 results across
163 inputs. The checked ABI callbacks matched the same results. GNU
`objdump` matched all 111 instructions in the nine functions.

```sh
mkdir -p work/arm64-stack-loop
aarch64-linux-gnu-as tests/fixtures/arm64-stack-loop.s -o work/arm64-stack-loop/fixture.o
aarch64-linux-gnu-ld -static work/arm64-stack-loop/fixture.o -o work/arm64-stack-loop/fixture
```

```powershell
$dir = 'work/arm64-stack-loop'
.\tools\compare-objdump.ps1 -InputPath "$dir/fixture" -FileOffset 0xb0 `
  -Address 0x4000b0 -InstructionCount 111 -Architecture arm64 -StrictCount
foreach ($name in 'stack_loop_sp', 'stack_loop_fp', 'stack_loop_scratch', 'stack_loop_fp_scratch',
                  'stack_loop_cmp_signed', 'stack_loop_cmp_unsigned', 'stack_loop_tail_cbnz',
                  'stack_loop_tail_cmp', 'stack_loop_pairs') {
    .\out\tigrrev.exe decompile-name "$dir/fixture" $name "$dir/$name.tg"
    if ($LASTEXITCODE -ne 0) { throw "Export failed for $name" }
    .\tools\package-tigr-candidate.ps1 -CandidatePath "$dir/$name.tg" `
      -FunctionName $name -Arity 2 -ProjectDir "$dir/$name-project" -OutputPath "$dir/$name.so"
    if ($LASTEXITCODE -ne 0) { throw "Packaging failed for $name" }
}
wsl.exe -- sh -c "daomai build tests/fixtures/verify-arm64-stack-loop.tg --path modules/tigr_process --path modules/tigr_posix -o /tmp/verify-arm64-stack-loop && /tmp/verify-arm64-stack-loop $dir/fixture --candidate-dir $dir"
```

### Register joins and analysis limits

Register phi inputs from completed
back-edges are refreshed after the forward pass, so loop-carried values are
not left as provisional `undef` markers. General pointer alias analysis, flags,
full fixed-point iteration, and indirect-flow joins remain explicit follow-up
work. No value is guessed when a predecessor is outside the decoded evidence
window; it remains `undef`. At the entry block, reads from SysV
x86-64 argument registers and AAPCS64 `x0`-`x7` are seeded as
`arg_<register>` values, preserving ABI provenance without inventing a source
variable name or high-level type.
