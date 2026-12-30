# Repository layout

TigrRev keeps source code separate from generated artifacts and organizes the
framework by responsibility:

```text
TigrREV/
├── tigrrev/              importable analysis core (one package)
│   ├── engine/           binary model, IR, CFG, SSA, decompiler, project state
│   ├── architectures/    x86-64, ARM32, ARM64, RISC-V, DEX, WASM decoders
│   ├── formats/          PE, ELF, Mach-O, DEX, WASM format facades
│   ├── platform/         Windows, Linux, and Android memory/register backends
│   ├── sdk/              plugin and host integration contracts
│   └── plugins/          built-in analysis plugins
├── cli/                  tigrrev entrypoint and memory-inspection CLIs
├── mcp/                  DaoMaiUI MCP entrypoint (main.tg)
├── desktop/              DaoMaiUI desktop shell
├── skills/               RE playbook skills
├── knowledge/            verified-pattern reference data
├── tools/                repeatable build/test gates
├── patches/              vendored upstream compatibility patches
├── tests/                portable and target-specific tests
├── docs/                 contracts, acceptance notes, and roadmap
├── MODULE_MAP.md         subsystem map and dependency notes
├── tigr.modules.lock     DaoMaiUI dependency lock
└── README.md
```

This follows the Tigr toolkit layout: one importable core package (`tigrrev/`)
with command-line (`cli/`), MCP (`mcp/`) and desktop (`desktop/`) frontends
layered on top. Frontends import the core as `from tigrrev.engine. ...`; the
core never imports a frontend.

`out/`, `build/`, `target/`, `modules/`, `modules-replaced/`, `__tgcache__/`
and `__pycache__/` are generated or machine-local state and remain ignored by
Git. External binary fixtures are referenced by hash and path in acceptance
documents rather than committed to the repository.

The CLI source is `cli/main.tg`. Build it directly with `daomai build`
using the desired target; no package manifest is required. `tigr.modules.lock`
is retained only because the DaoMaiUI desktop target uses the pinned module.
