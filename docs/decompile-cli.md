# Decompile CLI baseline

```text
tigrrev decompile FILE ADDRESS
```

The command resolves the requested virtual address against defined ELF
function symbols, maps it to a file offset through executable sections, and
runs the architecture decoder, TigrIL lifter, CFG, SSA, and pseudocode
renderer. A symbol `st_size` is used as the exact byte range; inferred ranges
retain their confidence in the output.

When a symbol name is available, the pseudocode header retains a sanitized
version of that name; generated names are used only when no usable symbol is
present.

The output is semantic pseudocode, not a claim that original names, comments,
macros, templates, or source structure were recovered.
