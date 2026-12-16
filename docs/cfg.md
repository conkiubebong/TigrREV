# Control-flow graph

`engine/cfg.tg` builds a CFG from TigrIL while preserving original instruction
addresses. Leaders are created for the entry, direct branch targets, and the
fall-through instruction after conditional branches and returns.

Each `BasicBlock` contains TigrIL instructions plus block-start addresses for
successors and predecessors. Direct targets not present in the decoded range
are not fabricated as blocks; this keeps partial disassembly explicit instead
of inventing code outside the evidence window.

The next CFG wave will add function boundary discovery, indirect-call/jump
uncertainty, exception/unwind edges, and section-aware address mapping.
