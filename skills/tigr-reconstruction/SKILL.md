---
name: tigr-reconstruction
description: Export and build Tigr candidates while preserving argument positions, branch behavior and unresolved dependencies.
---

Generate source from explicit IR evidence. Preserve checked-versus-wrapping arithmetic behavior and the supported ABI. Build the candidate and record warnings. A successful build advances the candidate to runtime verification.

For Dalvik scalar calls into another class in the same DEX, check access
and prove that the target and its superclass chain have no initialization
code, encoded static values or unmodeled interfaces. Preserve the
assumption that the root method's owner is already initialized.
Across APK splits, bind static targets by exact method identity and
verified class ownership. Use the member index and method ID for
recursion checks, and include archive, member and digest in generated source.
For narrow Dalvik integers, sign-extend the low 8 or 16 bits for `byte` and
`short` and zero-extend the low 16 bits for `char`. Reuse this rule for
casts, input parameters and return values. Replay both the cast instructions
and the exact narrow prototypes against the JVM.

For an AArch64 private stack frame, verify the complete executable symbol,
balanced stack adjustment, and each encoded access before rewriting memory
as SSA values. Keep the incoming argument positions observed in eliminated
stores. For byte, halfword, and word spills, match the same stack version,
displacement, and width. Extend the narrowed value with the encoded
signedness to the destination width. Clear the upper 32 bits for a W
destination, including a sign-extending byte or halfword load. Replay both
boundary and random inputs against the original before claiming equivalent
behavior on the tested cases.

When an AArch64 frame pointer is bound with `add/sub x29, sp, #imm`, include
that displacement when comparing X29-relative and SP-relative memory
ranges. Check overlapping writes and loop back edges. A recovered local
load before an opaque call leaves the call's memory effects unresolved.
For a separate SP allocation and offset frame-record save, verify that X29
points to the saved pair, local accesses avoid both linkage slots, and all
returning paths restore the same pair before releasing SP.

For TPIDR_EL0 replay, bind the value observed in the reference invocation
as an explicit final parameter. Use the option on a verified straight-line
leaf with one register read. Keep the replay signature separate from the
original ABI and retain unresolved TLS memory effects.

For x86-64 SysV scalar `LEA` into a dword register, render the base and
index from SSA and reduce the result modulo 2^32. Use the ABI order even
when only a later argument is live. Keep stack and RIP-relative addresses,
mixed subregister aliases, and stack arguments explicit as unresolved when
the required model is absent. For PE x86-64, use the Windows register order
with a bounded function and a declared scalar integer contract.
