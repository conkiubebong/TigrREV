# TigrRev

TigrRev is a native reverse-engineering framework written in Tigr.

The project is intended for authorized research, software testing, compiler
validation, and binary analysis. It provides a reusable analysis engine with
CLI and DaoMaiUI frontends layered on top.

## Initial scope

The first milestone targets a small, testable vertical slice:

- binary file loading with bounded reads;
- PE and ELF format identification;
- section and entry-point metadata;
- x86-64 and baseline AArch64 instruction decoding;
- a CLI inspection command;
- fixtures and regression tests for malformed inputs.

The current repository extends this foundation with TigrIL, CFG/SSA,
semantic decompilers, call graphs, plugins, project state, memory/register
readers, binary diffing, and a native desktop UI.

For the responsible `.so`/Android analysis loop, including evidence-first
limits, WSL `objdump`, NDK/Clang packaging, and the local artifact boundary,
see [`docs/responsible-re-pipeline.md`](docs/responsible-re-pipeline.md).

[TigrStudio semantic research](docs/architecture/semantic-research.md)
uses TigrRev as its binary-analysis core. It includes reusable skills,
scoped verification records, and a separate
[read-only APK inventory CLI](docs/architecture/apk-context.md).

## Current status

V0.1 has a working `tigrrev inspect FILE` command. It safely identifies
little-endian PE and ELF headers, reports bitness, normalized machine name,
entry point, named section metadata, and file size, and returns `unknown` for malformed or unsupported
input. The core inspection logic is separate from the CLI in
`tigrrev/engine/binary.tg`.

The bounded loader also recognizes little-endian thin Mach-O 32/64, WASM
version 1 modules, and DEX 035-style headers/tables. Mach-O inspection reports
sections such as `__TEXT,__text`, zero-fill ranges, and the virtual entry
address from a validated `LC_MAIN` or a supported 64-bit `LC_UNIXTHREAD`.
For Mach-O universal files, `inspect`
lists the architecture slices and `macho-extract` saves a selected slice
for the ordinary symbols, disassembly, and decompile commands.
`function-starts` reports metadata-backed starts in Mach-O, ELF, and
x64/ARM64 PE, including stripped files. The report includes verified
unwind coverage when available. See [Function boundary evidence](docs/functions.md).

`tigrrev disasm FILE OFFSET COUNT [ADDRESS]` selects the x86-64, ARM64, or
RISC-V decoder from the binary header. ARM64 coverage currently targets common
Android function prologues, stack memory operations, calls, branches, and
returns; unsupported words remain explicit `word` records.

The ARM64 decoder also recognizes common W-register forms (`ldr/str`,
`add/sub`, `mov`, and `lsr`) used by optimized Android libraries; unknown
encodings remain explicit `word` records.

The RISC-V baseline covers RV32/RV64 integer arithmetic, loads/stores,
branches, jumps, and calls. Supported compressed forms include `c.lui`,
`c.addi`, `c.lw`, and conditional branches. Unsupported compressed encodings
remain explicit halfword records. [RISC-V acceptance and replay](docs/objdump-comparison.md#risc-v-reconstruction)

The WASM baseline decodes common control, local, constant, call, arithmetic,
and integer `memory32` instructions from bounded module byte ranges. The command
`tigrrev decompile FILE OFFSET` also provides a bounded stack-aware C-like
rendering for this subset; unresolved stack effects remain explicit.

The DEX baseline decodes common Dalvik moves, constants, arithmetic,
branches, returns, and invoke forms. `symbols` reports each validated
`code_off` and the size of its header and instructions.
`tigrrev decompile FILE CODE_OFF` renders a bounded C-like method view.
See [DEX method analysis](docs/dex.md) for byte ranges and verification.

An ARMv7/A32 baseline is also available for common immediate data-processing,
load/store, branch, `bx`/`blx`, `svc`, and `nop` instructions. Thumb-1 and
bounded Thumb-2 `bl` are
available through `tigrrev disasm-thumb FILE OFFSET COUNT [ADDRESS]`; the mode
is explicit because an ARM binary does not reliably encode the instruction
mode for every function in its file header. NEON remains an explicit future
decoder scope.

Thumb windows can also use the shared analysis/decompiler path with
`tigrrev analyze-thumb FILE OFFSET COUNT [ADDRESS]` and
`tigrrev decompile-thumb FILE ADDRESS [OUTPUT]`. These commands feed the
same CFG, SSA, pseudocode, and Tigr-source exporter used for A32; the mode is
still explicit and does not silently reinterpret an ARM binary.
`decompile-name` additionally treats bit zero on an ARM function symbol as
the Thumb mode marker and normalizes it only for range/file-offset arithmetic.

`tigrrev analyze FILE OFFSET COUNT [ADDRESS]` lifts the selected instruction
window and reports deterministic function seeds from the entry point and
direct calls that land in executable sections. The native TigrIL path covers
x86-64, ARM32, ARM64, and RISC-V baseline instructions.
For DEX, the same command reports bounded method symbols whose `code_off`
falls inside the requested code-unit window.

`tigrrev analyze-section FILE SECTION [MAX_BYTES]` maps a named section such
as `.text` from its virtual address to its file offset, selects the correct
instruction width, and runs the same bounded analysis without requiring an
external `objdump` offset calculation. The optional byte limit keeps large
shared libraries responsive; omitted limits use the complete file-backed
section.

`tigrrev callgraph FILE [MAX_BYTES] [arm|thumb]` lifts executable sections up to the
bounded scan limit (8 MiB by default, 64 MiB maximum) and prints
evidence-backed function and call relationships. Unknown indirect targets
remain `unknown`; the command does not invent dispatcher edges.

`tigrrev symbols FILE` lists bounded ELF symbol-table records from `.dynsym`
and `.symtab`, [PE names and ordinals](docs/functions.md#pe-exports-by-ordinal), Mach-O symbols, and DEX method
definitions with `code_off`, retaining names, addresses, sizes, kind, binding,
and defined state. PE imports are retained as non-code IAT symbols, while ELF
64-bit AArch64 and x86-64 `.rela.plt` entries are mapped to `.plt` slots so
imported calls can retain API names.

`tigrrev elf-dependencies FILE` reports the ELF class, machine, declared
`DT_SONAME` and ordered `DT_NEEDED` entries. It reads the file-backed
dynamic tables even when section headers are absent. A malformed table
returns an error status without publishing partial names.

`tigrrev compare-elf-linkage ORIGINAL REBUILT` compares ELF class,
machine, type, dynamic-table presence, SONAME and the ordered dependency
list. It returns exit code 1 when metadata differs or cannot be read.

`tigrrev elf-exports FILE` lists defined, externally visible dynamic symbol
names for little-endian ELF. `tigrrev compare-elf-exports ORIGINAL REBUILT`
reports missing and extra names, including for sectionless objects with a
bounded SysV or GNU hash table. The comparison checks names. Symbol
versions, types and calling conventions require separate evidence.

`tigrrev relocations FILE` prints ELF RELA evidence including slot address,
relocation type, symbol name, addend, and relative/symbol classification. It
also reads `PT_DYNAMIC` tables when section headers have been stripped,
including compressed `DT_RELR` direct/bitmap entries, so it can replace a
common `readelf -r`/`objdump -R` inspection step for packed ELF fixtures.

`tigrrev jni FILE` reports conservative JNI evidence for ELF64 AArch64 files:
`JNI_OnLoad`, direct `RegisterNatives` references, bounded native-method
tables, and low-confidence indirect load/`blr` dispatches with observed slots inside
`JNI_OnLoad`. The latter is generic dispatch evidence and is not proof of a
specific JNI API.

For ELF images carrying a GNU-compatible `.eh_frame_hdr`,
`tigrrev unwind FILE` reports bounded executable function-start evidence from
the unwind table. These are medium-confidence boundaries, not source-level
symbols; unsupported pointer encodings remain unclaimed.

`tigrrev strings FILE [MIN_LENGTH]` extracts bounded printable ASCII strings
and maps strings inside file-backed sections to virtual addresses. It is a
read-only scan and caps output so large shared libraries remain responsive.

`tigrrev decompile FILE ADDRESS` uses a symbol/range when available and runs
the selected bytes through TigrIL, CFG, SSA, and the semantic pseudocode
renderer for x86-64, ARM32, ARM64, and RISC-V native images. Proven simple CFG
diamonds and back-edges are rendered as `if/else` and `while`; uncertain graphs
retain explicit blocks and gotos. DEX `code_off`
methods use the bounded Dalvik renderer described above.

To write a Tigr-shaped reconstruction candidate, use
`tigrrev export-tigr FILE ADDRESS OUTPUT.tg`. Generated source and analyzed
binaries belong under ignored local-work paths such as `work/` or
`analysis/`; they are not repository fixtures.

For repeatable external-fixture validation, run
`tools\analyze-external-fixture.ps1 -InputPath PATH -Symbol NAME`. It hashes
the input, writes under `work\external\`, and can compile the candidate
without copying the binary into the repository.

To compare a decoded window with WSL GNU objdump, use
`tools\compare-objdump.ps1`; both outputs are local ignored artifacts.

`tigrrev decompile-name FILE SYMBOL [OUTPUT]` resolves a defined function
symbol such as `JNI_OnLoad` directly, then uses the same decompiler. Supplying
`OUTPUT` writes reconstructed Tigr source to a local ignored work path.

The Windows desktop can attach read-only to an authorized process with
`--pid`, `--tid`, `--address`, and `--length`; its Memory / Registers panel
reports the bounded result or the native error.

The desktop analysis snapshot also exposes a bounded Strings panel sourced
from the same engine extractor as the CLI, plus Imports, Exports, and direct
Cross-references from the selected function's lifted TigrIL. Its native
analysis model covers x86-64, AArch64, ARM A32, Thumb, and RISC-V functions;
an ARM symbol with bit zero set is treated as an explicit Thumb-mode hint.
For DEX inputs it selects a bounded method by `code_off` and displays the
Dalvik pseudocode renderer in the same workspace.
For WASM inputs, `wasm-functions` reports each code body by module function
index, accounting for imported functions. It includes the instruction range
and declared type index. Function Explorer displays the same offsets and
can render pseudocode with typed calls, conditional regions, loop
back-edges, and label branches. See [WebAssembly function analysis](docs/wasm-desktop.md).
For stripped native images with no usable function symbols, the desktop uses
the ELF entry point or the first executable section as a low-confidence,
bounded analysis seed; it does not claim that seed is an exact function
boundary.

`tigrrev diff LEFT RIGHT` compares defined named symbols, sections or ELF LOAD
regions, and whole-file bytes. Each matched symbol or section reports its
metadata status and whether its file-backed bytes are equal, different, or
unavailable. This also provides byte evidence for stripped images. See
[TigrDiff](docs/diff.md) for result fields and bounds, including
`--match-functions` to find uniquely matching function bodies across names.

The versioned read-only plugin contract is in `tigrrev/sdk/plugin.tg`. Built-in Tigr
plugins can be listed with `tigrrev plugins` (including SDK version and
capabilities) and run with `tigrrev plugin FILE NAME`. Tigr applications can
register compiled plugins in their own [Plugin SDK registry](docs/plugins.md).
Use `--section SECTION` or `--range OFFSET COUNT` to run plugins that declare
`bytes.window` on selected bytes.

The RE playbook set can be inspected with
`tigrrev re-skills [RUNTIME_TRACE] [UNKNOWN_CODE]`. It exposes static, JNI,
init-array, control-flow, runtime-string, syscall, validation and repackaging
guidance without treating any heuristic as proof.

Raw runtime snapshots without an executable header can be decoded with
`tigrrev disasm-raw ARCH FILE ADDRESS COUNT`, for example
`disasm-raw arm64 work\runtime-code.bin 1394216 64`. The address is the
runtime virtual address of byte zero; the command does not infer a container,
symbols or function boundaries.

`analyze-raw ARCH FILE ADDRESS COUNT` additionally lifts the bounded region to
TigrIL and reports function/range/call evidence with a synthetic `.runtime`
section. The synthetic container is analysis metadata only; it does not make
the snapshot a complete executable.

`abi-raw ARCH FILE ADDRESS COUNT [SYMBOL]` reports register arguments, return register,
candidate type, confidence and provenance. Unknown pointer/structure evidence
remains unknown and must not be forced into the shared-library wrapper ABI.

`fields-raw ARCH FILE ADDRESS COUNT` reports conservative struct-field
evidence from lifted memory accesses: base register, offset, access width,
read/write counts, confidence and provenance. It does not invent a C struct;
the evidence can later be joined with runtime maps or debug metadata.

`syscalls-raw ARCH FILE ADDRESS COUNT` reports raw syscall instructions. It
recognizes AArch64 `svc`/`x8`, ARM32 `svc`/`r7`, RISC-V `ecall`/`x17`, and
x86-64 `syscall`/`rax`; constant numbers are followed through SSA and
unresolved numbers remain explicit.

For protected AArch64 code that uses an indirect dispatcher,
`dispatch-raw arm64 FILE ADDRESS COUNT` recognizes the bounded
`address.make -> memory.load -> br/blr` chain and reports a candidate table
address while preserving unresolved targets. This is evidence for later
memory-aware resolution, not a claim that an obfuscated dispatcher has been
fully decoded.

For an executable container, `tigrrev dispatch FILE OFFSET COUNT [ADDRESS]`
selects the architecture from the header and analyzes the selected file
region without extracting or modifying the input.

For ELF AArch64, the same report also checks exact RELA slots. Internal
`R_AARCH64_RELATIVE` addends are shown as image-relative targets, while zero
GOT entries and unresolved external pointers remain explicit `unknown`.

For file-backed AArch64 windows of at most 4,096 instructions,
`dispatch` can also report a computed target from local SSA arithmetic.
It preserves the indirect opcode and records an aligned executable target
with medium-confidence static provenance.
The bounded `analyze` report and desktop Call Graph display the same
evidence as an SSA candidate edge.

`dispatch-trace IMAGE OFFSET COUNT ADDRESS TRACE MAPS MAPPED_PATH` compares
those AArch64 ELF call candidates with observed calls from a saved trace.
It uses the capture's file mappings to account for ASLR and reports matching,
conflicting, unmapped, and unobserved sites. See the [call graph documentation](docs/callgraph.md#verify-an-aarch64-call-target-with-a-trace)
for input requirements and the Android fixture.

For an authorized runtime capture, `tigrrev dispatch-runtime IMAGE CAPTURE
CAPTURE_ADDRESS MAPS OFFSET COUNT [ADDRESS]` joins the original image's
sections, local capture and saved maps listing. It resolves a pointer only
when the captured bytes and file-backed mapping support it; missing
relocations remain explicit `unknown` results.

`decompile-raw ARCH FILE ADDRESS COUNT OUTPUT` emits a bounded Tigr
reconstruction candidate from that runtime region. It is rejected unless the
output is in an ignored local-work path or an explicitly external absolute
path, and it reports semantic warnings in the generated file.

`decompile-region FILE OFFSET COUNT OUTPUT [ADDRESS]` performs the same
bounded reconstruction directly from an ELF/PE executable container, so a
file-backed region can be analyzed without manually extracting a raw blob.
`OFFSET` selects bytes in the container and `ADDRESS` supplies their virtual
address when it differs from the file offset.

Runtime adapters can export metadata traces under ignored local-work paths.
Inspect one with `tigrrev runtime-show TRACE` and compare original/rebuilt
traces with `tigrrev trace-compare ORIGINAL_TRACE REBUILT_TRACE`. The command
returns non-zero on missing, unexpected or reordered call/execute events.
Trace files may declare `trace_image_start` and `trace_image_end`; addresses
inside that proven image range are compared as image-relative offsets, which
are printed as `image+OFFSET`. External addresses stay absolute. Both bounds
are required for normalization.
Behavioral events `return`, `memory_read`, `memory_write`, and `error` are also
compared by ordered metadata keys (address, result/target, and size). Return
values, error codes, and untyped register values are compared as recorded.
The trace contract stores metadata only. Capture validation
requires readable mappings for reads and writable mappings for writes.
Linux and Android ptrace tracers also record ABI register checkpoints at
observed call/return boundaries (`rax/rdi/rsi/rdx/rsp/rbp` on x86-64 and
`x0-x3/x29/x30/sp` on AArch64). `trace-compare` reports register sequence and
set mismatches separately from call and memory-effect mismatches.
The Windows memory CLI now also supports `tigrrev-memory-windows regions PID`
to inspect committed `VirtualQueryEx` ranges before a bounded read or code
capture. This is metadata-only; it does not dump memory bytes.

For a single evidence grade across rebuilt binaries and traces, use
`tigrrev validate-reconstruction ORIGINAL REBUILT ORIGINAL_TRACE
REBUILT_TRACE`. It requires known matching format/architecture/word size and
non-empty runtime evidence, then requires exact call, effect, register, and
code-digest comparisons. Static section changes are reported separately and
are expected when a candidate is relinked at a different layout.
For ELF inputs the report includes the linkage comparison. Append
`--require-elf-linkage` when a matching linkage declaration is part of the
acceptance criteria.
When trace image bounds are present, the report also counts call/execute sites
that map into executable static sections versus sites still outside the static
image (for example JIT or late-unpacked code).
Adapters can record `decrypt_write` only for a bounded writable or executable
destination; `trace-compare` treats its size/address as a behavioral effect.
Authorized adapters may also record bounded `code_digest` observations for
readable/executable runtime regions; these compare runtime-decrypted code
snapshots without storing captured bytes in the trace or repository.

On an authorized Linux x86-64 child/debug target, the target CLI can produce
observed call edges with `tigrrev-memory-linux trace-calls TID OUTPUT
MAX_STEPS`. Android ARM64 exposes the analogous bionic command through
`tigrrev-memory-android`. Both require ptrace permission, bounded executable
maps, and an explicit step limit; they are not system-wide tracers.

After saving a trace and the target maps listing, use
`tigrrev runtime-join IMAGE TRACE MAPS` to map observed calls back to static
ELF sections and symbols. Internal pairs receive static labels, including a
call-site that falls inside a sized function; external or unmapped targets
remain explicit unknowns.

For the limited signed-64-bit ABI, `tigrrev package-candidate CANDIDATE
FUNCTION ARITY PROJECT_DIR` creates a scratch `--lib` project. The helper
`tools\package-tigr-candidate.ps1` then builds the selected native target.
This is an ABI packaging experiment, not proof that an arbitrary recovered
function has the original shared-library ABI.
For a single packaging-plus-validation workflow, use
`tools\validate-tigr-candidate.ps1`; pass `-OriginalTrace` and
`-RebuiltTrace` together to require an exact metadata comparison after the
candidate builds.

The reusable evidence rules distilled from the REA investigation notes are in
[`docs/rea-methods.md`](docs/rea-methods.md). They define provenance, raw
procfs/syscall observations, integrity/import evidence, and the boundary
between a buildable candidate and a behaviorally validated reconstruction.
DaoMai currently does not emit shared libraries for `android-arm64`; Android
candidate packaging therefore remains a toolchain gap, while `linux-x64` ABI
packaging is available for experiments.

Engine, TigrIL, plugin, project, and cache contract versions are reported by
`tigrrev version` and documented in `docs\compatibility.md`.

Analysis state can be saved as a portable manifest with
`tigrrev project-save FILE PROJECT ADDRESS NAME [SECTION] [MAX_BYTES] [SHA256]`
and inspected with `tigrrev project-show PROJECT`. The helper
`tools\save-project.ps1` computes the input SHA-256 without copying the
binary into the repository.

Metadata-only indexes can be created with `tigrrev cache-build FILE CACHE
[SHA256]` and inspected with `tigrrev cache-show CACHE`; keep both cache and
manifest under ignored local-work paths.

The first DaoMaiUI desktop shell is in `desktop/`. Run its headless smoke
frame with `daomai run --strict --path . desktop\ui_smoke.tg`, or build the
native Win32 shell with `daomai build --strict --release desktop\main.tg --path .
-o out\tigrrev-desktop.exe`. Its `Open binary` action uses the native
`tigr_dialog` picker and loads the selected binary read-only; command-line
arguments remain available for scripted workflows. `Export pseudocode` saves
the current native SSA reconstruction candidate as Tigr source through the
same native save dialog and keeps semantic warnings explicit. `Analyze`
refreshes the current read-only snapshot after changing the selected input.
`Refresh memory` repeats the bounded process-memory/register read when
`--pid`, `--tid`, `--address`, and `--length` were supplied at launch.
The same shell accepts `--trace TRACE` and optionally `--maps MAPS`; it renders
metadata-only runtime observations, normalized call edges, image range,
behavioral effects, and static caller/target/confidence joins in the `Runtime
Evidence` panel. The trace and maps remain external/ignored inputs; the UI
does not copy or expose captured memory bytes.

Target-specific process inspection CLIs are in `cli/`. Build the matching
entry point for `windows-x64`, `linux-x64`, or `android-arm64`; commands are
explicitly scoped to `read`, `maps` (Linux/Android), `regs`, and bounded
`capture`/`capture-code` workflows for an approved PID/TID. `capture-code`
requires the
selected range to be both readable and executable, writes raw bytes only to an
ignored/external output path, and can emit a metadata-only code digest trace.
`watch-code` adds a bounded digest sequence for lazy runtime code changes
without storing sampled bytes.

Run the portable strict suite and native build with:

```powershell
.\tools\test.ps1
.\out\tigrrev.exe inspect path\to\program.exe
```

Address, offset, count, and limit arguments accept decimal or `0x` hexadecimal
notation, matching addresses copied from Rizin/Ghidra output.

Use `tigrrev re-skills-file FILE [TRACE] [ENCRYPTED_STRINGS]` to render an
evidence-driven RE playbook profile. It routes toward JNI, init-array,
indirect-flow, runtime and string-lifecycle analysis only when the selected
signals are present or explicitly supplied.

Repeatable external-input baselines are available through
`tools\benchmark.ps1`; reports are written under ignored
`work\benchmarks\` and include the input SHA-256.

The documented release target matrix is checked by
`tools\release-check.ps1`; all binaries remain local under ignored `out\`.
See [milestone coverage](docs/roadmap.md#milestone-coverage) for the code,
tests, and documentation behind the framework scope.

The project uses standalone Tigr source entrypoints; the CLI entrypoint is
`cli/main.tg`. A package manifest is not required. `tigr.modules.lock`
only pins the DaoMaiUI dependency used by the desktop target.

The Linux/Android process-memory tests can be included explicitly with
`.\tools\test.ps1 -IncludeTargetSpecific`; this cross-builds them for
`linux-x64` and `android-arm64`. Executing the resulting binaries still
requires the matching runtime or Android device. The target gate covers both
Android ARM64 and ARMv7 builds. With WSL available,
`.\tools\test.ps1 -IncludeTargetSpecific -RunLinuxTarget` also executes the
Linux memory/register binaries inside WSL. The same target-specific run also
cross-builds the main CLI for Linux, Android, and macOS x64/ARM64, plus the
WASM decoder/decompiler tests. The filesystem CLI is intentionally not built
for `wasm32`; it requires the host APIs of `tigr_web`.

## DaoMaiUI MCP debug check

DaoMaiUI's updated inspector path is validated separately from the production
desktop build:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tools/test-daomaiui-debug.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File tools/test-daomaiui-mcp-contract.ps1
```

See [docs/daomaiui-mcp-workflow.md](docs/daomaiui-mcp-workflow.md) for the
read-only snapshot contract and compiler capability check.

## Repository layout

```text
tigrrev/       Importable analysis core (one package):
  engine/        Binary, decoder, IR, analysis, and decompiler libraries
  architectures/ Architecture-specific decoders
  formats/       PE, ELF, Mach-O, DEX, and WASM readers
  platform/      OS-specific memory and register backends
  sdk/           Plugin and integration contracts
  plugins/       Built-in read-only analysis plugins
cli/           tigrrev entrypoint and memory-inspection CLIs
mcp/           DaoMaiUI MCP entrypoint
desktop/       DaoMaiUI desktop shell
skills/        RE playbook skills
knowledge/     Verified-pattern reference data
tools/         Repeatable build/test gates and maintenance scripts
patches/       Vendored upstream compatibility patches
tests/         Fixtures and end-to-end tests
docs/          Design notes and development roadmap
```

Frontends (`cli/`, `mcp/`, `desktop/`) import the core as
`from tigrrev.engine. ...`; the core never imports a frontend. See
[`docs/repository-layout.md`](docs/repository-layout.md) and
[`MODULE_MAP.md`](MODULE_MAP.md).

The active milestone and acceptance criteria are maintained in
[`docs/roadmap.md`](docs/roadmap.md).

## License

TigrRev is dual-licensed under the MIT license and Apache License 2.0. See
`LICENSE-MIT` and `LICENSE-APACHE`.
