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
claim that such a file is ready to build.

Use a path under `work/`, `analysis/`, or `artifacts/` for generated output.
These paths, together with common native binary and memory-dump extensions,
are ignored by Git. Original `.so`, APK, dump, and similar inputs must remain
outside the repository or under the ignored local-work paths.
