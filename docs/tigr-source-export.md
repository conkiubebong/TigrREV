# Tigr source export

The CLI can emit a reconstruction candidate for a native function:

```text
tigrrev export-tigr FILE ADDRESS OUTPUT.tg
```

The output is Tigr-shaped source with SSA names normalized to valid local
identifiers such as `x0_v1`. It retains type/operation provenance and writes
explicit warning comments for unresolved control flow or unsupported machine
operations. `complete=false` is expected for functions whose CFG still needs
manual or future structured reconstruction; the exporter must not silently
claim that such a file is ready to build. Proven simple CFG diamonds and
back-edges are now emitted as Tigr `if`/`else`/`while` blocks using the same
conservative structured pass as the pseudocode view. Irreducible or unresolved
edges remain evidence comments with warnings.

Conflicting memory values at a CFG join remain an explicit semantic warning.
The generated candidate uses the bounded `memory_read` adapter for that access
so the source remains syntactically buildable without pretending that one
predecessor value was recovered.

The emitted candidate includes small Tigr adapter stubs for bounded runtime
operations such as `memory_read`, `memory_write`, register access, and indirect
calls, so the generated file remains syntactically compilable. These stubs do
not reproduce the target process; the corresponding warnings remain evidence
that a real runtime adapter is required for behavioral equivalence.

Stack-relative and register-derived memory slots are preserved as string
evidence through `memory_read_slot("...")` and
`memory_write_slot("...", value)` instead of being collapsed to address `0`.
These helpers are still stubs until a runtime adapter supplies the corresponding
address/value semantics.

Proven entry arguments such as `arg_x0` and `arg_rdi` are emitted as typed
parameters in the generated function signature. Their names are ABI evidence,
not recovered source-level names.

Use a path under `work/`, `analysis/`, or `artifacts/` for generated output.
These paths, together with common native binary and memory-dump extensions,
are ignored by Git. Original `.so`, APK, dump, and similar inputs must remain
outside the repository or under the ignored local-work paths.

The CLI rejects a relative output path outside the ignored work directories.
An absolute path is accepted when the result is intentionally stored outside
the repository.

For a bounded multi-function export, `export-tigr-index` writes one candidate
per selected native symbol and, for ELF files, per additional `.eh_frame_hdr`
function start when the symbol list does not fill the bound. The text
manifest maps each address and symbol to its candidate file and records the
evidence source. It is an evidence index, not a claim that all functions were
recovered or that the generated candidates are behaviorally equivalent. The
default batch limit is 256 functions (maximum 2048), and output stays beside
the caller-provided index path. Passing a bounded `MAX_BYTES` argument enables
additional direct-call/prologue seeds from decoded executable sections; the
manifest labels these `source=callgraph-seed` and records the byte budget.
When decoded instructions cover a candidate, the same manifest records
conservative ABI register/type evidence and its confidence; it is absent or
`unknown` outside the bounded analysis window.
