# Shared analysis session

`engine/session.tg` is the common post-lifting pipeline used by the CLI and
desktop model. Architecture decoders still produce their own instruction
objects, but after lifting to `IrInstruction` both consumers use the same
steps:

1. discover entry, direct-call and prologue seeds;
2. merge defined function symbols;
3. infer non-overlapping function ranges;
4. build direct and indirect call-graph edges.

This keeps displayed function lists, ranges and call-graph evidence aligned.
The decompile CLI also rebuilds its final selected range through this session
after architecture-specific lifting, while preserving an explicit requested
address when symbol/range evidence is otherwise sparse.
The session contains analysis metadata only. Input binaries, memory captures,
and generated pseudocode remain local work products and are excluded by the
repository hygiene rules.
