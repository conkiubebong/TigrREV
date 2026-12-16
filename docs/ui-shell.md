# TigrRev DaoMaiUI shell

The first desktop UI slice is an immediate-mode DaoMaiUI workspace. The
source mapping is direct because DaoMaiUI and this shell both rebuild the view
each frame:

| TigrRev view | Current shell primitive |
| --- | --- |
| toolbar | row + buttons |
| Function Explorer | labeled analysis panel |
| Assembly | labeled instruction panel |
| Pseudocode | semantic SSA sample panel |
| Hex | byte panel |
| status bar | labels at the frame bottom |

`apps/desktop/ui_smoke.tg` is the headless render check. `apps/desktop/main.tg`
is the native Win32 entry point. Panels currently use fixture text; the next UI
wave binds the file/machine/section/function panels to
`apps/desktop/model.tg`, which uses the real loader and ELF symbol parser. The
Assembly and Pseudocode panes now decode the first sized function through
TigrIL, CFG, SSA, and semantic rendering; CFG/call-graph visualization remains
the next UI binding wave.

Asset triage for this shell is intentionally conservative: no proprietary
brand images or fonts are vendored. DaoMaiUI's system/fallback font path is
used, and icons will use the bundled permissive Lucide path when toolbar icons
are wired.
