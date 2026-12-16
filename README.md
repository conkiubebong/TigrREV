# TigrRev

TigrRev is a native reverse-engineering framework written in Tigr.

The project is intended for authorized research, software testing, compiler
validation, and binary analysis. It will provide a reusable analysis engine
first, with CLI and DaoMaiUI frontends layered on top.

## Initial scope

The first milestone targets a small, testable vertical slice:

- binary file loading with bounded reads;
- PE and ELF format identification;
- section and entry-point metadata;
- x86-64 instruction decoding;
- a CLI inspection command;
- fixtures and regression tests for malformed inputs.

Decompiler, SSA, graph analysis, plugins, and the desktop UI will be added
after this foundation is stable.

## Repository layout

```text
apps/          CLI and desktop applications
engine/        Binary, decoder, IR, analysis, and decompiler libraries
architectures/ Architecture-specific decoders
formats/       PE, ELF, Mach-O, DEX, and WASM readers
tests/         Fixtures and end-to-end tests
docs/          Design notes and development roadmap
```

## License

TigrRev is intended to be distributed under MIT and Apache-2.0. License files
will be added before the first public release.
