# TigrRev project manifest

`engine/project.tg` stores the minimum state needed to reopen an analysis:
the binary path, selected virtual address, and selected symbol name. The
manifest is plain text, versioned with `TIGRREV_PROJECT 1`, bounded by the
parser, and does not cache executable bytes or execute the target.

Commands:

```text
tigrrev project-save FILE PROJECT ADDRESS NAME
tigrrev project-show PROJECT
```

The native desktop entry point also accepts a `.tigrproj` path. It resolves the
manifest's binary and restores its selected virtual address before populating
the Assembly, Pseudocode, CFG, Call Graph, and Hex panes.
