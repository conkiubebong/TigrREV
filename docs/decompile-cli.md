# Decompile CLI baseline

```text
tigrrev decompile FILE ADDRESS
```

When a defined symbol name is available, use:

```text
tigrrev decompile-name FILE SYMBOL [OUTPUT]
```

For example, `decompile-name lib.so JNI_OnLoad work/JNI_OnLoad.tg` resolves
the symbol and writes reconstructed Tigr source to the ignored local work
area. The input binary and generated source remain outside repository content.
Relative export paths must be under `work/`, `analysis/`, `artifacts/`, or
`fixtures-local/`; use an absolute path for an external output location.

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
