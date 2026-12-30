# MODULE_MAP

Subsystem map for TigrRev and its external module dependencies. See
[`docs/repository-layout.md`](docs/repository-layout.md) for the full tree and
[`tigr.modules.lock`](tigr.modules.lock) for pinned dependency versions.

## Core package — `tigrrev/`

One importable analysis core. Frontends import it as `from tigrrev.<pkg>. ...`;
the core never imports a frontend.

| Subsystem | Path | Responsibility |
| --- | --- | --- |
| engine | `tigrrev/engine/` | Binary model, TigrIL lifter, CFG, SSA, decompiler, type/ABI inference, project state, cache, diff, call graph |
| architectures | `tigrrev/architectures/` | Instruction decoders: x86-64, ARM32, ARM64 (+Thumb), RISC-V, DEX, WASM |
| formats | `tigrrev/formats/` | Container facades: PE, ELF, Mach-O (incl. universal), DEX, WASM |
| platform | `tigrrev/platform/` | OS memory/register backends: Windows, Linux, Android |
| sdk | `tigrrev/sdk/` | Versioned read-only plugin + host integration contracts |
| plugins | `tigrrev/plugins/` | Built-in read-only analysis plugins |

Internal direction: `architectures` and `formats` feed `engine`; `engine`
consumes `sdk` contracts; `plugins` and `platform` build on `engine`. No cycles.

## Frontends

| Frontend | Path | Entrypoint | Imports |
| --- | --- | --- | --- |
| CLI | `cli/` | `cli/main.tg` | `tigrrev.*`, `daomaiui` (timing in `engine_benchmark.tg`) |
| MCP | `mcp/` | `mcp/main.tg` | `tigrrev.*`, `desktop.*`, `daomaiui`, `tigr_json` |
| Desktop | `desktop/` | `desktop/main.tg` | `tigrrev.*`, `daomaiui`, `win32` (tigr_win32) |

## External module dependencies (direct)

Installed into `modules/` (git-ignored) via `daomai install`; versions pinned
in `tigr.modules.lock`.

| Module | Used by | Notes |
| --- | --- | --- |
| tigr_daomaiui (`daomaiui`) | cli, desktop, mcp | UI shell + MCP + native timing. Transitively pulls tigr_dialog, tigr_image, tigr_posix |
| tigr_win32 (`win32`) | desktop | Native Win32 window/input |
| tigr_json | mcp | MCP message encoding |

`fs` and `sys` are Tigr built-ins (no module). tigr_dialog, tigr_image,
tigr_net, tigr_winsock, tigr_adb, tigr_posix, tigr_bytesutil appear in the lock
as transitive dependencies.

## Maintenance tools

`tools/` holds build/test gates and reusable Tigr maintenance scripts, e.g.
[`tools/bulk_text_replace.tg`](tools/bulk_text_replace.tg) (ordered literal
replacements across a file manifest — used for layout refactors). All scripts
are pure Tigr run via `daomai run`; no Python.
