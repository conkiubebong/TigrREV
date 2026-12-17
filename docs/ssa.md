# SSA baseline

`engine/ssa.tg` versions register values over the CFG. A write creates a
deterministic name such as `eax#1`; reads refer to the current version. At a
block with predecessor values that differ, TigrRev emits a `PhiNode` and keeps
the incoming SSA names in predecessor order.

The register universe includes both the original x86 names and AArch64
`x0`-`x30`/`sp` names. Memory reads and writes are carried through SSA
instructions as address-based facts. Exact slot stores can now resolve later
loads to the stored SSA value; conflicting predecessor values produce an
explicit `memory_phi_<slot>` marker. The pseudocode renderer turns that marker
into an explicit uncertain-memory read, and Tigr source export reports a
semantic-gap warning instead of emitting the slot expression as if it were a
known value. Register phi inputs from completed
back-edges are refreshed after the forward pass, so loop-carried values are
not left as provisional `undef` markers. Alias-aware memory versioning, flags,
full fixed-point iteration, and indirect-flow joins remain explicit follow-up
work. No value is guessed when a predecessor is outside the decoded evidence
window; it remains `undef`. At the entry block, reads from SysV
x86-64 argument registers and AAPCS64 `x0`-`x7` are seeded as
`arg_<register>` values, preserving ABI provenance without inventing a source
variable name or high-level type.
