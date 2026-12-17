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
| Runtime Evidence | metadata-only trace panel |
| RE Skills | evidence-driven playbook recommendations |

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
When symbols are absent, the model exposes an explicitly marked
`low-confidence seed` from the ELF entry point or executable-section start,
limited to a bounded decode window.
The model also derives a bounded RE-skill profile from observed JNI, indirect
dispatch, init-array and symbol evidence. The shell shows a visible summary
near the file header and a detailed `RE Skills` panel; absent evidence does
not produce a specialized recommendation.
Launching the shell with `--trace TRACE` adds the trace's image range,
call/execute events, normalized edges, and behavioral effects to the Runtime
Evidence panel. Adding `--maps MAPS` also joins observed calls to static
symbols and reports confidence. It only consumes stable metadata formats and
never stores captured RAM bytes.

Asset triage for this shell is intentionally conservative: no proprietary
brand images or fonts are vendored. DaoMaiUI's system/fallback font path is
used, and icons will use the bundled permissive Lucide path when toolbar icons
are wired.
