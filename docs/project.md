# TigrRev project manifest

`engine/project.tg` stores the minimum state needed to reopen an analysis:
the binary path, selected virtual address/name, section, optional bounded
analysis byte limit, and an optional SHA-256 fingerprint of the input.
Version 3 is plain text (`TIGRREV_PROJECT 3`), accepts version 1 and 2
manifests for migration, and does not cache executable bytes, RAM
dumps, process IDs, or execute the target.

Commands:

```text
tigrrev project-save FILE PROJECT ADDRESS NAME [SECTION] [MAX_BYTES] [SHA256]
tigrrev project-show PROJECT
tigrrev cache-build FILE CACHE [SHA256]
tigrrev cache-show CACHE
```

The helper computes the fingerprint without copying the input:

```powershell
.\scripts\save-project.ps1 `
  -InputPath E:\path\to\authorized\lib.so `
  -ProjectPath E:\github\TigrREV\work\external\lib.tigrproj `
  -Address 1394216 -Name JNI_OnLoad -Section .text -MaxBytes 4096
```

The native desktop entry point also accepts a `.tigrproj` path. It resolves the
manifest's binary, section, selected virtual address, and byte limit before
populating the Assembly, Pseudocode, CFG, Call Graph, and Hex panes. A limit
only bounds the reopened analysis window; it never copies binary data into the
project manifest.

`cache-build` writes a metadata-only index containing format, sections, and
bounded defined-function records. It stores the input path and optional
SHA-256, but never executable bytes, memory snapshots, or pseudocode. Keep the
cache under `work/`, `analysis/`, or another ignored local-work directory.
