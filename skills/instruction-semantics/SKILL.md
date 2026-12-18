---
name: instruction-semantics
description: Check decoder and lifter semantics for machine instructions against bounded source-backed fixtures.
---

Record operands, widths, signedness and state effects, including implicit writes. Use an independent assembler/disassembler for encodings and execution for behavior. Keep unknown variants explicit. Check a nearby encoding that would defeat the proposed rule.

For RV64 integer addition and subtraction, replay both signed 64-bit
boundaries against the original. Check the word forms separately because
they sign-extend the low 32 bits. See the
[RISC-V reconstruction gate](../../docs/objdump-comparison.md#risc-v-reconstruction).
