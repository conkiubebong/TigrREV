# Public compatibility contracts

The public contract versions are centralized in `sdk/version.tg` and are
reported by:

```text
tigrrev version
```

The test suite builds the Windows and Linux CLI with strict ownership checks.
It verifies the `version` command on Windows and, with `-RunLinuxTarget`, on
the Linux binary in WSL.

Current versions:

| Contract | Version | Compatibility rule |
| --- | --- | --- |
| Engine API | `1.0` | Public engine records keep field meaning within the 1.x line. |
| TigrIL | `0.1` | Unknown operations and evidence fields remain explicit. |
| Plugin SDK | `1.4` | Registries accept the same major version through the host's minor version and require read-only descriptors. Ranged calls and section selection require `bytes.window`. Context handlers require `input.context` and SDK 1.3 or later. |
| Project manifest | `3` | Readers accept v1/v2 and write v3. |
| Cache index | `1` | Readers reject unknown formats; cache is regenerated on mismatch. |

Versioning does not imply recovered source equivalence. Decoder coverage,
type recovery, control-flow reconstruction, and platform privileges remain
bounded and are reported through explicit unknown records, confidence values,
or warnings.

PE x86-64 ABI reports add `calling_convention=windows-x64`. SysV x86-64
reports retain the default register order. The Windows x64 scalar model
reports observed register uses without inferring a full source-language
prototype. [Decompiler and ABI scope](decompile-cli.md)

`function-starts FILE` and the SDK 1.3 `function-starts` built-in report
native metadata-backed starts with explicit provenance. The command retains
the existing Mach-O row format and adds ELF and x64/ARM64 PE rows. Validated
unwind extents are carried in optional fields. [Report contract](functions.md#function-starts-report)
The optional CLI `--page OFFSET COUNT` adds a page header and preserves
the original row order. Unpaged and plugin reports keep their existing
layout. SDK callers can request the paged layout with
`function_starts_report(data, info, max_starts=COUNT, page_offset=OFFSET)`.

SDK 1.4 exposes the CLI's exact-name section selection through
`PluginRegistry.run_section` and reports file offsets and byte counts on
successful scoped results. [Plugin SDK](plugins.md#register-a-tigr-plugin-in-an-embedding-application)

Runtime trace event rows retain their decimal fields. Derived edge and
comparison diagnostic rows label normalized addresses `image+OFFSET` so
consumers can distinguish them from absolute addresses. Scalar return,
error, and register payloads retain their recorded decimal values.
[Runtime trace comparison](llm-runtime-analysis.md)

Project manifests and cache indexes contain metadata and an optional input
SHA-256 only. They must not contain executable bytes, APKs, shared libraries,
RAM captures, or generated candidate source; keep those work products under
ignored local paths.
