---
name: semantic-ir
description: Represent instruction effects, value joins and uncertainty in TigrIL and analysis SSA.
---

Keep machine-level evidence traceable from SSA values to the bounded instruction range. Preserve widths, memory effects and unresolved dependencies. Resolve a join only when the incoming value is associated with the correct predecessor.

When indexing SSA input, preserve the first instruction at an address and
the order of predecessor slots, including missing predecessors. Keep native
register aliases and Dalvik numeric slots on their existing paths. Compare
complete IR and pseudocode reports before and after changing lookup code.

For an AArch64 stack spill, key the byte range by the incoming `SP` version.
Limit forwarding to an exact or entirely contained load from a single
known integer store. For a little-endian contained load, shift by the byte
displacement before masking or sign extension. Invalidate an overlapping
store even when it is narrower or has a different displacement.
Apply pre- and post-index writeback after capturing the address base. Treat
unmodeled stores and unknown encodings conservatively. Replay the source-backed
[stack fixture](../../docs/ssa.md#reloads-inside-a-wider-store) to exercise these cases.

For an offset-only AArch64 `STP` relative to SP, retain the two scalar
register values in consecutive ranges of the encoded lane width. Before
eliminating the store from Tigr source, verify that both lanes fit inside
the same private frame. Check both lanes, a disjoint spill and a store that
extends past the frame in the
[pair-store fixture](../../docs/ssa.md#scalar-pair-stores-in-private-aarch64-frames).

For scalar `LDP`, capture both values from the same incoming memory state
and retain a separate byte shift for each lane. Before eliminating the
load, verify two distinct registers and two initialized ranges wholly
inside the private frame. Replay exchanged destinations and an X spill
read as two W lanes with the
[pair-load fixture](../../docs/ssa.md#scalar-pair-loads-in-private-aarch64-frames).

For pair writeback at frame boundaries, key a pre-index store by the
updated SP and resolve a post-index load before updating SP. Check the
encoded allocation and release sizes and preserve register-only work
after the release. Replay the balanced frame and verify SP at the call
boundary with the
[writeback fixture](../../docs/ssa.md#pair-writeback-at-private-frame-boundaries).

For the AArch64 frame-pointer form, attach the SP provenance to the
particular SSA version created by `MOV x29, SP`. Before frame elimination,
prove that the epilogue restores both saved linkage values and keep local
accesses outside their two slots. Check SP, FP and LR at the call boundary
with the [frame-pointer fixture](../../docs/ssa.md#aarch64-private-frames-with-a-frame-pointer).

For an AArch64 private frame with direct forward branches, verify the
encoded targets, CFG predecessors and the common frame release before
promoting stack accesses. Lower each register phi on its matching edge
and check both branch widths and both arms with the
[stack branch fixture](../../docs/ssa.md#private-frames-across-forward-branches).

For a frame containing `B.cond`, resolve the predicate against the SSA
values at the encoded `CMP`. A flag-preserving load can replace a register
before the branch, so retain the earlier comparison's operands. Replay
signed word conditions and unsigned high-bit inputs in the stack branch
fixture.

For a simple AArch64 loop, check the guard and body for calls and unmodeled
instructions before carrying stack facts across the back edge. For a loop
with stores, require a stable SP and a known byte range for every store.
For x29-relative stores, also require an unchanged x29 whose incoming SSA
value aliases that exact SP version. Carry a stack fact across iterations
only if its range is disjoint from every store. Derive invariant registers
from the loop's writes and carry changed registers through their phis.
Replay empty and repeated iterations with the
[stack loop fixture](../../docs/ssa.md#private-frames-across-loops-with-stack-stores).
For a `CMP` and `B.cond` loop guard, evaluate the predicate inside the
loop with the header's comparison operands. Replay a signed W counter and
an unsigned comparison across a reload. Keep a guard with clobbered flags
or an unsupported condition unresolved.
For an end-tested loop, verify the signed branch displacement and single
block self-edge. Keep the first body execution unconditional. Test the
latch against the values produced in that iteration before copying the
next phi inputs, and replay both the first exit and repeated iterations.
For offset-only `STP` inside a loop, include both lane ranges in the
back-edge clobber check. Replay W and X pairs with `LDP` and check that
overlap confined to the second lane still invalidates the incoming spill.

At an opaque call, capture operand values before applying ABI clobbers.
For a computed AArch64 dispatch, retain the indirect opcode even when
local SSA proves its address. Check operand identity, width and shift
before canceling inverse carry arithmetic. Verify executable file bytes
at the resulting address and keep this evidence separate from runtime
observations and ABI declarations.

For the RISC-V scalar path, define the result in `a0` and invalidate the
other caller-saved integer registers. Track undefined inputs through
phis and scalar register operations before binding a call argument. The
[RV64 APK replay](../../docs/architecture/apk-context.md#verify-the-rv64-apk-fixture)
checks both the accepted scalar contract and rejection of arguments
that depend on a stale `a1`.

Before omitting an AArch64 private frame from scalar source export, verify
the complete file-backed symbol range, the balanced encoded save and
restore, and every linked callee. Keep the frame visible when the body
can access it or reaches an unresolved callee. See the
[ARM64 APK replay](../../docs/architecture/apk-context.md#declare-the-abi-of-a-direct-elf-call).

For an AArch64 branch that consumes NZCV, locate the flag producer in its
basic block and keep the SSA values read there. Pass only instructions
known to preserve flags when tracing backward. Check the taken and
fall-through edges and each join operand before lowering the branch.

Keep an AArch64 system-register read's name or numeric selector in IR
and SSA, including reads that discard the destination. A source export
without a system-register adapter must report the unresolved operation
and fail if execution reaches it.

For AArch64 integer selects, reuse the same local flag-producer evidence.
Track the two selected values separately, including the inverted condition
on aliases such as `CINC` and `CNEG`. Treat a select with unknown flags
as an unresolved input to a later scalar call.

For WebAssembly `if`, use its block signature to partition the incoming
operand stack. Restore the same parameters for each arm. Assign merge
results only on reachable paths and keep local writes in the arm that
executes them. An early return terminates that arm. Reject a branch stack
height that disagrees with the declared results. Replay both arms against
the source-backed [WebAssembly fixture](../../docs/wasm-desktop.md).

For WebAssembly label branches, resolve depth in the active region stack.
Carry the target's result operands on a block exit and its input operands
on a loop back-edge. Assign loop operands in parallel. On the false edge
of `br_if`, remove only the condition. Record exits so that a region can
remain reachable after its body ends in an unconditional branch.

For Dalvik scalar SSA, define incoming words in the highest-numbered
registers on a synthetic entry. Verify 32-bit result width, shift-count
mask, and signed ordered comparisons against `dexdump`. At each phi,
retain the predecessor that supplies the value, including a backward
edge to the first instruction.

For Dalvik Tigr export, check the exact static integer prototype and all SSA
operands before writing a candidate. Copy phi operands into temporaries on
each predecessor edge. Replay signed overflow, masked shifts, and loops
whose phis exchange values against the original Java fixture.

For bundled Dalvik static calls, bind the encoded method ID and ordered
register words to the exact same-class definition and scalar prototype.
Keep the invocation result in one or two synthetic SSA words until its
adjacent `move-result` or `move-result-wide`. Verify adjacent encoded
registers for every long argument. Reject branches into a result
instruction, result-width mismatches, and cycles before emitting source.

For Dalvik switches, reuse the decoder's signed case keys and validated
instruction targets. Keep payload bytes outside SSA, and remove
unreachable alignment blocks before the phi pass. Multiple case keys
from the same block to the same target share one phi predecessor.

For wide Dalvik operations, record both physical register words in
low-to-high order and read both before writing either destination word.
Cover overlapping pairs, signed 64-bit overflow, conversions, and masked
shift counts with Java replay.

For Dalvik division and remainder, verify truncation toward zero before
lowering to host arithmetic. Preserve the minimum divided by minus one
and keep the zero-divisor exception before any destination write. A
checked ABI call that observes the exception must leave its result
buffer unchanged.

When one arithmetic handler is proven, branch on the divisor before
defining its result registers. Only the normal edge executes the write.
Verify that a shared handler's phis receive the register state preceding
each possible failure. Preserve the original offset for relocated
operations. Export a handler when its reachable instructions fit the scalar
model and its exception value is unused or rethrown. Before lowering `throw`,
require SSA provenance from a `move-exception` bound to an arithmetic
handler. Transfer the pre-throw register state to a proven local handler.
Replay a local rethrow, an uncaught rethrow through the checked ABI, and an
outer recovery through a bundled caller.

For an arithmetic handler around a bundled call, validate the callee body
before exporting the caller. Catch the modeled arithmetic exception at the
invoke. Define the synthetic result words on the normal edge, then consume
them with the original `move-result`. Replay both paths with an overlapping
wide destination so the exception path cannot accidentally read the result.
