# DaoMaiUI debug workflow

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
and accessibility tree. Validate the MCP tool advertisement separately with:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/test-daomaiui-mcp-contract.ps1
```

The live HTTP/MCP adapter can be exercised with `-IncludeMcpServer`. Its strict
build now succeeds with the pinned sources, but the current Windows native
runtime still crashes inside the non-blocking `tigr_net` socket path before a
request is served. This remains an explicit compatibility gate; the failure is
not treated as a passing live test.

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
