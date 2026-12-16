# TigrIL

TigrIL is the architecture-neutral machine-level IR between instruction
decoders and later CFG/SSA passes.

Each `IrInstruction` retains:

- source address and instruction size;
- normalized opcode;
- logical registers read and written;
- immediate and branch target when known;
- side effects such as memory read/write, call, branch, or return.

The first lifting pass covers the current x86-64 decoder baseline. Unknown
instructions remain explicit `unknown` or `data.byte` operations; the lifter
does not invent semantics. Later architecture decoders must produce the same
IR contract, adding architecture-specific effects only when the semantics are
proven by the decoder/reference tests.

CFG construction will use `control.*` operations and instruction addresses;
SSA will then version registers, stack slots, and memory regions while keeping
the original address as provenance for semantic reconstruction.
