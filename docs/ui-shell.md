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
is the native Win32 entry point. The file/machine/section/function panels bind
to `apps/desktop/model.tg`, which uses the real loader and ELF symbol parser.
The Assembly and Pseudocode panes decode the selected sized function through
TigrIL, CFG, SSA, and semantic rendering. CFG and Call Graph rows are now
rendered into bounded DaoMaiUI graph canvases with deterministic node
positions and edge lines; the original text rows remain the model contract and
fallback. Clicking a function in
Function Explorer rebuilds the same model for that symbol. The Hex pane shows
the first 64 bytes of the selected function range with virtual addresses.

Asset triage for this shell is intentionally conservative: no proprietary
brand images or fonts are vendored. DaoMaiUI's system/fallback font path is
used, and icons will use the bundled permissive Lucide path when toolbar icons
are wired.
