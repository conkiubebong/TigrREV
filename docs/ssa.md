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
known value.

For AArch64 scalar stack spills, a 64-bit integer store can supply a later
64-bit load only when the same incoming `SP` version and displacement
identify both ranges. Disjoint immediate stack stores preserve the fact.
Overlapping stores invalidate it, including writes of 8, 16, or 32 bits.
A store through an unmodeled address, an opaque call, or an unknown encoding
can invalidate prior memory evidence. Pair loads and stores preserve their
pre- or post-index writeback in TigrIL, so an identical displacement after
writeback refers to a different stack version.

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

Register phi inputs from completed
back-edges are refreshed after the forward pass, so loop-carried values are
not left as provisional `undef` markers. General pointer alias analysis, flags,
full fixed-point iteration, and indirect-flow joins remain explicit follow-up
work. No value is guessed when a predecessor is outside the decoded evidence
window; it remains `undef`. At the entry block, reads from SysV
x86-64 argument registers and AAPCS64 `x0`-`x7` are seeded as
`arg_<register>` values, preserving ABI provenance without inventing a source
variable name or high-level type.
