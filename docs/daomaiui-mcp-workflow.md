# DaoMaiUI debug workflow

TigrREV uses DaoMaiUI `v0.3.7`'s opt-in, read-only inspector. The production
desktop entry point does not import `daomaiui.debug`; debug builds use the
separate `apps/desktop/ui_debug_smoke.tg` harness.

Check the compiler capability contract with:

```powershell
daomai mcp --json
```

Run the inspector and MCP integration check with:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/test-daomaiui-debug.ps1
```

That default check is compiler-compatible and validates the headless snapshot.
To exercise the live HTTP/MCP server as well, add
`-IncludeMcpServer`. The current installed compiler reports ownership errors
in the published `tigr_net`/`daomaiui.debug.server` sources for that optional
step; keep this as a tracked compatibility gate until the compiler/module
pair is refreshed.

The check renders a real TigrRev shell frame, serves an authenticated local
snapshot, and verifies that the DaoMaiUI MCP stdio server advertises the
read-only `ui_snapshot` tool. `--features mcp` is used for this debug build;
the compiler maps it to the `ui-debug` capability.

The inspector is loopback-only and read-only. It does not read process memory,
mutate binaries, or belong in the production desktop binary. External `.so`,
`.dat`, dumps and generated work products remain under `work/` and are not
part of the repository.
