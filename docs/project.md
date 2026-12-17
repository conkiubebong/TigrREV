# TigrRev project manifest

`engine/project.tg` stores the minimum state needed to reopen an analysis:
the binary path, selected virtual address/name, section, and optional bounded
analysis byte limit. Version 2 is plain text (`TIGRREV_PROJECT 2`), accepts
version 1 manifests for migration, and does not cache executable bytes, RAM
dumps, process IDs, or execute the target.

Commands:

```text
tigrrev project-save FILE PROJECT ADDRESS NAME [SECTION] [MAX_BYTES]
tigrrev project-show PROJECT
```

The native desktop entry point also accepts a `.tigrproj` path. It resolves the
manifest's binary, section, selected virtual address, and byte limit before
populating the Assembly, Pseudocode, CFG, Call Graph, and Hex panes. A limit
only bounds the reopened analysis window; it never copies binary data into the
project manifest.
