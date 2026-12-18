# TigrRev development roadmap

This roadmap is the working contract for the framework. Each milestone is
accepted only when its code, tests, native build, and documentation are all
present. Reverse-engineering inputs and generated results are always local
work products under ignored paths; they are never milestone fixtures.

## Accepted foundation

- Repository layout, MIT/Apache-2.0 licensing, and tracked-path hygiene.
- Bounded PE/ELF/Mach-O/DEX/WASM inspection with malformed-input tests.
- x86-64, AArch64, ARM A32, ARM Thumb, RISC-V, DEX, and WASM bounded
  decoders where documented; unknown encodings remain explicit records.
- TigrIL lifting, CFG, SSA, ranges, call graph, xrefs, stack facts, and
  evidence-based type facts.
- Bounded C-like pseudocode and Tigr reconstruction candidates, including
  proven structured `if`/`else`/`while` output.
- CLI inspection/decompile/export workflows and DaoMaiUI desktop workspace.
- Read-only Windows desktop memory/register reads plus Linux/Android target
  memory/register CLIs, with bounded reads and explicit errors.
- Desktop native file open, analysis refresh, live-memory refresh, and Tigr
  source export actions.

## Milestone coverage

| Scope | Implementation and documentation | Verification |
| --- | --- | --- |
| Repository and architecture | [Tigr engine, CLI, and desktop layout](../README.md), [research architecture](architecture/semantic-research.md), [MIT](../LICENSE-MIT) and [Apache-2.0](../LICENSE-APACHE) | [Repository hygiene](../scripts/verify-repository-hygiene.ps1) |
| PE/ELF loader and `inspect` | [Binary loader](../engine/binary.tg), [inspection contract](V0.1.md) | [Malformed binary fixtures](../tests/binary_test.tg), [ELF header fixtures](../tests/elf_program_headers_test.tg), portable CLI smoke |
| x86-64 decoder | [Decoder](../architectures/x86_64.tg), [objdump comparison](objdump-comparison.md) | [x86-64 tests](../tests/x86_64_test.tg) and strict instruction-window comparison |
| TigrIL, CFG, SSA, and function analysis | [TigrIL](tigril.md), [CFG](cfg.md), [SSA](ssa.md), [function boundaries](functions.md) | [IR](../tests/ir_test.tg), [CFG](../tests/cfg_test.tg), [SSA](../tests/ssa_test.tg), [function discovery](../tests/functions_test.tg) |
| Decompiler | [Pseudocode](../engine/pseudocode.tg), [Tigr export](../engine/tigr_source.tg), [decompiler CLI](decompile-cli.md) | [Pseudocode](../tests/pseudocode_test.tg), [Tigr source](../tests/tigr_source_test.tg), [bounded behavioral replay](objdump-comparison.md#risc-v-reconstruction) |
| DaoMaiUI and Plugin SDK | [Desktop shell](../apps/desktop/shell.tg), [MCP and UI replay](daomaiui-mcp-workflow.md), [Plugin SDK](plugins.md) | [Native UI replay](../scripts/test-daomaiui-debug.ps1), [plugin tests](../tests/plugin_test.tg) |
| ARM64/RISC-V, Mach-O/DEX/WASM, and binary diff | [ARM64](arm64-acceptance.md), [RISC-V](objdump-comparison.md#risc-v-reconstruction), [Mach-O](macho.md), [DEX](dex.md), [WASM](wasm-desktop.md), [TigrDiff](diff.md) | Architecture and format fixture tests plus [binary diff tests](../tests/diff_test.tg) in the portable suite |

The [release gate](release.md) builds the CLI and Windows desktop from the
same checkout and fingerprints each artifact. Runtime receipts and
cross-build validation are recorded separately in the local manifest.

## Current milestone: V1.0 release hardening

The V0.8/V0.9 implementation work is present; release hardening now requires
evidence-driven quality on real, authorized binaries:

1. Expand function-boundary evidence without inventing ranges.
2. Add architecture-specific acceptance windows against GNU `objdump` for
   every supported native decoder, keeping sampled inputs outside Git.
   `scripts\validate-architecture-acceptance.ps1` verifies local sample hashes
   and invokes the comparator in strict-count mode.
3. Improve register/memory data-flow joins and preserve uncertainty through
   decompilation.
4. Extend regression coverage from the current ARM32 Thumb symbol-mode and
   WASM body-index tests to real authorized samples without tracking them.
5. Keep the external-fixture workflow compiling generated Tigr candidates.

6. Record repeatable native loader/decoder/analysis baselines with
   `scripts\benchmark.ps1`, always keyed by input SHA-256 and build target.

7. Keep optional LLM reconstruction evidence-first: graph context and
   runtime code-region observations are metadata-only, while raw snapshots
   remain local work products.

8. Discover runtime executable regions from Linux/Android maps before any
   optional bounded memory capture; permissions and pathname evidence must be
   explicit.

9. Keep shared-library repackaging ABI-scoped. A candidate may be built and
   called only when its exported signature is declared; unsupported Android
   shared-library targets remain explicit toolchain gaps.
10. Preserve table-driven indirect control flow. Report AArch64
    `address.make -> memory.load -> br/blr` evidence and candidate table
    addresses without inventing dispatcher targets.
11. Run the same indirect-flow evidence pass directly against bounded native
    executable regions selected by file offset and virtual address.
12. Join authorized runtime captures with maps and original image sections so
    relocated pointers can be mapped back to static functions without
    guessing through anonymous or missing regions.

Acceptance commands:

```powershell
.\scripts\test.ps1 -IncludeTargetSpecific -RunLinuxTarget
.\scripts\verify-repository-hygiene.ps1
.\scripts\analyze-external-fixture.ps1 -InputPath PATH -Symbol NAME
```

## Verified workspace evidence

- With DaoMai 0.2.29, the full target suite passes after splitting the ARM64
  decoder into bounded instruction-family functions. This restores builds
  for Android ARM64 and ARMv7 and for macOS ARM64, including the affected
  Android memory and trace targets.
- GNU `objdump` comparison and aligned sampling matched TigrRev on authorized
  AArch64 windows from `libnzxkjmfw.so`, `libmediapage.so`, and the recorded
  `libil2cpp.so` sample, plus a 32-instruction x86-64 PE window from the local
  native CLI build. The complete `libmediapage.so` `JNI_OnLoad` window is now
  recorded as a 937-instruction strict acceptance run in
  `docs/arm64-acceptance.md`.
- The external-fixture workflow records input SHA-256, JNI evidence, bounded
  decompilation output, and candidate artifact manifests under ignored `work/`.
- External candidate manifests now separate `build_exit=0` from
  `candidate_complete=false` and record the warning count, so a buildable
  reconstruction cannot be mistaken for semantic equivalence.
- A bounded ARM64 `libmediapage.so` baseline is recorded in
  `docs/benchmarks.md`, keyed by SHA-256 and including inspect, symbols,
  strings, JNI, callgraph, and analyze-section timings.
- The [in-process engine benchmark](benchmarks.md#in-process-native-engine-timings)
  records separate inspection, decode/lift, CFG, SSA, and rendering times
  for exact executable byte windows, with measurements on AArch64, x86-64,
  and RV64 fixtures and the 196-byte authorized `JNI_OnLoad` window.
- Android shared-library emission remains an explicit toolchain gap in DaoMai;
  verified C ABI shims can be passed through
  `scripts\package-android-shim.ps1` with Android NDK/Clang.

These are reproducibility and evidence gates, not claims that stripped or
obfuscated native code has been recovered with source-level semantic
equivalence.

The current acceptance corpus has verified strict GNU `objdump` windows for
x86-64 and ARM64, plus source-backed ARM32, Thumb, and RISC-V windows assembled
with GNU Binutils 2.44. Linked Clang A32, Thumb-2, and RV64GC ELFs add strict
windows across their entire `.text` sections. See
[Independent objdump comparison](objdump-comparison.md).

## V0.9 integration

- Project manifests with cached analysis indexes and explicit input hashes.
- Multi-file desktop tabs and selected-function navigation.
- Plugin SDK versioning and capability discovery.
- Unified read-only memory snapshot presentation across desktop and target
  frontends where the platform permits it.

## V1.0 criteria

- Stable public engine/SDK contracts with versioned compatibility notes.
- Repeatable benchmarks on authorized corpora for loader, decoder, CFG/SSA,
  decompiler, and UI responsiveness.
- Complete release builds for the documented native targets.
- No tracked external binary, APK, shared-library, memory dump, generated
  candidate, or analysis cache.

The framework must continue to report incomplete recovery explicitly: original
names/comments/macros, optimized-away structure, exact types, and obfuscated
semantics are not claimed unless supported by binary or debug metadata.
