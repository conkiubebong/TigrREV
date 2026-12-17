# ARM32 Thumb baseline

`architectures/arm32_thumb.tg` decodes a bounded subset of ARMv7 Thumb-1 and
Thumb-2 instructions while reusing the common ARM32 `Instruction` record and
ARM32 TigrIL lifter. It covers the common prologue/data-flow/control forms:

- immediate moves, adds, subtracts, and compares;
- register shifts and high-register operations;
- literal, stack-relative, register-offset, byte, and word loads/stores;
- push/pop, `svc`, `bx`/`blx`, conditional/unconditional branches, and `cbz`/`cbnz`;
- the two-halfword Thumb-2 `bl` encoding, selected indexed word loads, and
  selected immediate XOR instructions.

Unknown encodings remain explicit `word` records of the encoded width.
Decoding stops when a Thumb-2 instruction has an incomplete second halfword.

Use the mode-explicit CLI command:

```text
tigrrev disasm-thumb FILE OFFSET COUNT [ADDRESS]
```

For the same mode, use `analyze-thumb` to build function seeds and
`decompile-thumb` to run the shared CFG/SSA/pseudocode pipeline. The optional
output argument to `decompile-thumb` follows the same ignored-work export
policy as `export-tigr`.

`decompile-name` can select this mode automatically when an ARM function
symbol has bit zero set. Thumb analysis uses aligned code addresses for the
image entry point, function symbols, and decoded call targets.

The explicit command is intentional: an ELF/PE ARM image identifies the CPU,
but does not reliably identify the instruction mode for every function. The
caller should select Thumb from symbol metadata, a function address bit, or
the surrounding code evidence. The ordinary `disasm` command continues to
mean A32 for `machine=arm`.

This is a decoder/lifter baseline, not a claim of complete Thumb-2 or NEON
coverage. Unsupported encodings remain visible for later analysis passes.
