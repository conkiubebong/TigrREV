# SSA baseline

`engine/ssa.tg` versions register values over the CFG. A write creates a
deterministic name such as `eax#1`; reads refer to the current version. At a
block with predecessor values that differ, TigrRev emits a `PhiNode` and keeps
the incoming SSA names in predecessor order.

The current pass covers register values. Stack slots, memory regions, flags,
loops requiring fixed-point iteration, and indirect-flow joins are explicit
follow-up work. No value is guessed when a predecessor is outside the decoded
evidence window; it remains `undef`.
