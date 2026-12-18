---
name: instruction-semantics
description: Check decoder and lifter semantics for machine instructions against bounded source-backed fixtures.
---

Record operands, widths, signedness and state effects, including implicit writes. Use an independent assembler/disassembler for encodings and execution for behavior. Keep unknown variants explicit. Check a nearby encoding that would defeat the proposed rule.

For RV64 integer addition and subtraction, replay both signed 64-bit
boundaries against the original. Check the word forms separately because
they sign-extend the low 32 bits. See the
[RISC-V reconstruction gate](../../docs/objdump-comparison.md#risc-v-reconstruction).

For RISC-V upper immediates, check the sign bit of `LUI` and `C.LUI` at
their respective widths. Resolve `AUIPC` from the instruction's own PC
and test a negative displacement at a nonzero PC. Compare the scalar
returns through the [upper-immediate fixture](../../docs/objdump-comparison.md#upper-immediates-and-pc-relative-addresses).

For RV64 shifts with a register count, preserve both operands in SSA.
Mask the count to five bits for word forms and six bits for full-width
forms. For `SRAW`, take the sign from bit 31 before shifting. Sign-extend
all word results, including `SRLW` with a masked count of zero.

For RISC-V division and remainder, narrow word operands before testing
for zero. Preserve the dividend on remainder by zero and handle signed
minimum divided by minus one before host division. Adjust floor division
to truncate towards zero and sign-extend all RV64 word results. Check
high-bit unsigned operands against the
[RV64 replay fixture](../../docs/objdump-comparison.md#integer-division-and-remainder).

For RISC-V multiplication, select the result half and preserve each
operand's signedness. Replay `MULHSU` with a negative left operand and a
right operand with its high bit set. Check low-word overflow and RV64
sign extension separately with the
[RV32 and RV64 fixtures](../../docs/objdump-comparison.md#integer-multiplication).

For AArch64 logical register operations, keep the shift kind, amount,
operand inversion and register width together in the lift. Verify the
W-register result as a full-width scalar return to catch sign-extension
errors. See the [ARM64 APK replay](../../docs/architecture/apk-context.md#declare-the-abi-of-a-direct-elf-call).

For AArch64 ADD and SUB, distinguish the immediate, shifted-register and
extended-register encodings before lowering. Include signed 64-bit
wraparound and unsigned 32-bit zero-extension cases in the native replay.
For extended operands, check narrowing and signedness before the
encoded left shift. Include a high-bit result that distinguishes an X
operation from a W operation.

For x86-64 `LEA`, use the ModR/M and SIB address decoder for both 32-bit
and 64-bit destinations. Keep the base and scaled index as register
dependencies and leave memory reads empty. A 32-bit destination writes
the full register with the computed address truncated to its low word.
Check a no-base SIB and a REX-extended index as well as a compiler fixture.

For WebAssembly `call_indirect`, decode bounded type and table indices
independently. Count imported tables before defined tables and take the
selector from the stack above the signature's parameters. Preserve runtime
table checks in pseudocode. Check a nonzero table index and verify dispatch
and traps with the [WAT fixture](../../docs/wasm-desktop.md#check-an-indirect-call).

For WebAssembly locals, keep declaration runs compact and apply type-specific
defaults. Snapshot reads of writable locals at the instruction address.
Keep the value consumed by `local.tee` on the stack even when a later
instruction overwrites the local. Include a
[straight-line fixture](../../docs/wasm-desktop.md#check-local-values-across-writes).

For WebAssembly integer memory access, validate the encoded alignment against
the access width and preserve the unsigned displacement. Materialize each
load before later stores. Verify sign and zero extension, store truncation,
and the last valid address with the [memory fixture](../../docs/wasm-desktop.md#check-integer-memory-access).

For AArch64 authenticated returns, keep `RETAA` and `RETAB` as return
terminators with an explicit authentication effect. Track the incoming link
and stack pointer, and preserve the selected instruction in pseudocode.
Verify the inferred range excludes alignment padding with the
[Mach-O fixture](../../docs/macho.md#arm64-authenticated-returns).
