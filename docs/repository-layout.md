# Repository layout

TigrRev keeps source code separate from generated artifacts and organizes the
framework by responsibility:

```text
TigrREV/
├── apps/
│   ├── cli/          tigrrev entrypoint and memory inspection CLIs
│   └── desktop/      DaoMaiUI desktop shell
├── engine/           binary model, IR, CFG, SSA, decompiler, project state
├── architectures/    x86-64, ARM32, ARM64, RISC-V, DEX, WASM decoders
├── formats/          PE, ELF, Mach-O, DEX, WASM format facades
├── platform/         Windows, Linux, and Android memory/register backends
├── sdk/              plugin and host integration contracts
├── plugins/          built-in analysis plugins
├── tests/            portable and target-specific tests
├── docs/             contracts, acceptance notes, and roadmap
├── scripts/          repeatable build/test gates
├── tigr.modules.lock DaoMaiUI dependency lock
└── README.md
```

`out/`, `build/`, `target/`, `modules/`, and `__tgcache__/` are generated or
machine-local state and remain ignored by Git. External binary fixtures are
referenced by hash and path in acceptance documents rather than committed to
the repository.

The CLI source is `apps/cli/main.tg`. Build it directly with `daomai build`
using the desired target; no package manifest is required. `tigr.modules.lock`
is retained only because the DaoMaiUI desktop target uses the pinned module.
