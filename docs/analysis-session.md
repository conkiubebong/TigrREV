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

The `validate-reconstruction` CLI combines this static evidence with two
metadata-only runtime traces. It refuses to pass with empty runtime evidence
and requires matching format/architecture/word size plus exact call, effect,
register, and code-digest sequences/sets. This is a reproducibility grade, not
a claim that source names or comments were recovered.
When traces carry proven image bounds, it also reports how many observed
call/execute sites map into executable static sections; unmapped sites remain
explicit evidence for runtime-generated or not-yet-reconstructed code.

For ELF inputs, it reports each image's declared SONAME and ordered
`DT_NEEDED` entries alongside the trace result. The linkage comparison
reports `match`, `different` or `unavailable`. With
`--require-elf-linkage`, a difference or unavailable evidence fails the
gate. Use `compare-elf-linkage ORIGINAL REBUILT` for the static comparison
before collecting traces.

For the named dynamic interface, use `elf-exports FILE` and
`compare-elf-exports ORIGINAL REBUILT`. These commands read visible global,
weak and GNU-unique definitions and compare distinct names case-sensitively.
The Linux and Android filter accepts default and protected visibility.
An unreadable table or a scan that exceeds the symbol budget produces
`unavailable` in the comparison. Use the linkage and runtime gates to
verify the machine and actual calls separately.
[ELF symbol binding and visibility](https://gabi.xinuos.com/elf/05-symtab.html)

`tigrrev diff LEFT RIGHT` complements the session with section fingerprints.
This is important for stripped ELF/PE inputs where named-symbol diff has little
coverage. Section entries report address, mapped size, file-backed size, and a
bounded hash; the result is static evidence only and must be corroborated by
runtime call, register, effect, and code-digest comparisons.
