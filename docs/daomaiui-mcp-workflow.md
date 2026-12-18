# DaoMaiUI debug workflow

Wave ownership: branch `codex/tigrrev-daomaiui-mcp` owns the TigrREV
DaoMaiUI/MCP transport update. It is intentionally separate from compiler or
upstream module branches; merge it only after the gates below pass.

TigrREV uses DaoMaiUI `v0.3.13`'s opt-in, read-only inspector. The production
desktop entry point does not import `daomaiui.debug`; debug builds use the
separate `apps/desktop/ui_debug_smoke.tg` harness.

Check the compiler capability contract with:

```powershell
daomai mcp --json
```

The paired toolkit MCP contract can also be exercised live:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/test-compiler-mcp.ps1
```

Run the inspector and MCP integration check with:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/test-daomaiui-debug.ps1
```

That default check is compiler-compatible and validates the headless snapshot
and accessibility tree. The snapshot replay includes switching from two open
analysis tabs to the binary comparison view, running the comparison action,
inspecting the result, cancelling, and returning to the original tab.
The same gate builds a native comparison worker smoke test and verifies
completion, a second launch while busy, random access to a large report,
process failure, cancellation, and temporary report cleanup.

The Windows desktop starts binary analysis in a background process when
opening a binary, switching tabs or slices, selecting a function, or
refreshing analysis. The shell polls for completion while it keeps drawing
and handling input. Starting another analysis replaces the queued request.
The previous worker's result is discarded, and the export button remains
disabled until the active request completes. The same debug gate replays
tab selection during a delayed analysis and verifies that only the latest
request updates the view.

The worker exchanges a versioned local snapshot file with a 16 MiB payload
limit. The desktop removes the file after consuming it, after superseding a
request, and after the worker exits on shutdown. The native report test
covers Unicode paths, multiline source and malformed reports.

The reader checks the file length and checksum before decoding from a single
bounded payload buffer. It validates the full UTF-8 byte range of each text
field, including text after an embedded NUL. Reports use `TAR3` for function
pages and typed call-navigation targets. The reader also accepts `TAR1` and
`TAR2` snapshots.
[Windows UTF-8 validation](https://learn.microsoft.com/en-us/windows/win32/api/stringapiset/nf-stringapiset-multibytetowidechar)

The Function Explorer loads up to eight rows per page. **Previous functions**
and **Next functions** request another page through the background worker
while keeping the selected function in view. Selecting a row on a later page
keeps that page open. A newly opened image and a refreshed analysis start
at page one. Returning to an open tab or an inspected slice restores its
last page. The list includes starts from the available
symbol and unwind tables, including PE exception records. Native replay
tests open a function beyond the old 64-entry preview.

In **Function Explorer**, enter a case-insensitive fragment of a function
name or an exact address in decimal or `0x` hexadecimal. Press Enter or
choose **Filter functions** to apply it. The worker returns the first page
of matches. Paging and selecting results preserve the filter, and **Clear
function filter** restores the full list. Each open tab and architecture
slice keeps its own applied filter. PE addresses use the same RVAs as the
function-start report. The native replay types a hexadecimal address through
DaoMaiUI, opens the result, and clears the filter.

Select an enabled row in **Call Graph** or **Cross-references**, or select
a destination node in **Call Graph Diagram**, to open that function through
the background analysis worker. Native direct calls link to file-backed
starts confirmed by symbols or unwind metadata. Local DEX calls can link
to their resolved method bodies. Imports, unresolved indirect targets and
non-call cross-references remain text-only. Replay checks that the row and
diagram actions open the same function.

Use the workspace tabs below **Function Explorer** to switch views within
the selected binary. **Code** shows assembly and pseudocode in independently
scrollable panes. **References** holds the call graph and cross-references,
and **Control flow** shows the CFG. **Bytes**, **Image**, and **Runtime**
contain the hex and string views, file metadata, and runtime observations
respectively. Selecting a function or callee opens **Code**. Switching views
keeps the current analysis snapshot and function filter. The snapshot replay
checks tab selection and confirms that the visible panel changes.

Use **Light theme** or **Dark theme** from either analysis or comparison.
The desktop starts in dark mode. The selected palette stays active throughout
the session as you switch tabs or open a different image. Snapshot replay
checks both the painted background and the retained function filter.

Use **Back to function** and **Forward to function** to revisit analysis
locations in the current tab and slice. Each location keeps the requested
address, section and analysis limit, plus the Function Explorer page and
filter. Changing the filter or page updates the current location. Opening
a different function after going back discards the forward trail. History
is held in memory for the lifetime of the desktop session.

In the desktop analysis view, choose a string in **Hex source** to see
up to 64 bytes of that string. The menu lists up to 64 strings in pages
of eight. **Function bytes** restores the current function preview.
`file+` offsets are relative to the open file. `slice+` offsets are
relative to the selected Mach-O slice. Opening another tab or refreshing
analysis resets the selector. The snapshot replay checks keyboard
selection, the displayed bytes, pagination, and reset on a replacement view.
Validate the MCP tool advertisement separately with:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/test-daomaiui-mcp-contract.ps1
```

The portable desktop model smoke uses an ELF image assembled in memory. It
checks ordinary analysis and exports with disjoint or overlapping stack slots,
an analysis limit, and a short section. Run the same test with the authorized
ARM64 JNI reference file to include the external acceptance assertions:

```powershell
daomai run --strict --path . apps/desktop/model_smoke.tg E:/path/to/libnzxkjmfw.so
```

For the full app-attached gate, including real `tools/call` requests, run:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/test-daomaiui-mcp-live.ps1
```

It starts the debug shell, calls `ui.inspect_tree`, the legacy `ui_snapshot`
alias, and `ui.accessibility_tree` through the native stdio adapter, and checks
the returned snapshot/accessibility payloads and `readOnlyHint` annotations. It
also verifies the HTTP read-only
guards: wrong bearer token (`401`), non-loopback host (`403`), and non-GET
method (`405`). It also rejects unknown tools, malformed JSON-RPC, and a
frame larger than the 64 KiB input budget.

The live HTTP/MCP adapter can be exercised with `-IncludeMcpServer`. The
debug-only adapter uses the verified `tigr_winsock v0.3.0` bytearray ABI; this
keeps the unstable native `tigr_net` socket path out of the inspector while
the rest of TigrREV continues to use `tigr_net` where appropriate. The
upstream `tigr_winsock` native test passed with `70/70` assertions before it
was pinned here.

The native adapter exposes `ui.inspect_tree` (with the legacy `ui_snapshot`
alias) and `ui.accessibility_tree`. The headless check renders a real TigrRev
shell frame and verifies the native accessibility contract; the MCP contract
test verifies the three tool names and their read-only annotations. `--features
mcp` is used for these debug builds;
the compiler maps it to the `ui-debug` capability.

DaoMaiUI `v0.3.13` is the reproducible release pinned by the lockfile. With
DaoMai `0.2.29`, apply
`patches/daomaiui-v0.3.13-compiler-compat.patch` after installing a fresh
module checkout; it only adapts ownership/exception boundaries required by
the current compiler and does not change the inspector contract.

The inspector is loopback-only and read-only. It does not read process memory,
mutate binaries, or belong in the production desktop binary. External `.so`,
`.dat`, dumps and generated work products remain under `work/` and are not
part of the repository.
