# Decompile CLI baseline

```text
tigrrev decompile FILE ADDRESS
```

When a defined symbol name is available, use:

```text
tigrrev decompile-name FILE SYMBOL [OUTPUT]
```

For example, `decompile-name lib.so JNI_OnLoad work/JNI_OnLoad.tg` resolves
the symbol and writes reconstructed Tigr source to the ignored local work
area. The input binary and generated source remain outside repository content.
Relative export paths must be under `work/`, `analysis/`, `artifacts/`, or
`fixtures-local/`; use an absolute path for an external output location.

The command resolves the requested virtual address against defined ELF
function symbols, maps it to a file offset through executable sections, and
runs the architecture decoder, TigrIL lifter, CFG, SSA, and pseudocode
renderer. A symbol `st_size` is used as the exact byte range; inferred ranges
retain their confidence in the output.

Bounded `analyze-section` windows do not infer missing sizes by comparing every
symbol in the whole library. They retain declared symbol sizes and local
instruction evidence, and filter relocation/unwind seeds to the selected
window. Full export indexing still performs the broader boundary inference.

When a symbol name is available, the pseudocode header retains a sanitized
version of that name; generated names are used only when no usable symbol is
present.

The output is semantic pseudocode, not a claim that original names, comments,
macros, templates, or source structure were recovered.

For a named AArch64 ELF leaf, the CLI and desktop can emit private stack spills as plain
Tigr values. It requires the full executable symbol range, a balanced
16-byte-aligned frame, and a canonical `ret`. It accepts straight-line
functions, verified forward branches, and simple loops that reach a common
release and have verified stack accesses. It checks each
immediate stack access against the frame and requires SSA to identify a store
covering each load. A 64-bit load takes the stored value directly. Loads of
8, 16, and 32 bits extract their byte range from the stored value. A signed
load extends to its encoded destination width. A W destination clears the
upper 32 bits of the corresponding X register. Scalar pair transfers
are checked one lane at a time. An aligned pre-index `STP` can allocate
the frame and a post-index `LDP` can release it. The encoded sizes must
balance. The suffix after release can operate on registers. A canonical
frame-pointer setup can also use `x29` for local accesses after TigrRev
proves that both saved linkage values are restored. Incoming ABI slots
referenced by removed stores remain in the generated signature.

Functions with a call, an out-of-frame access, a changed stack base in the
body, or a load with unresolved memory retain the corresponding warnings.
Assembly and pseudocode still show the original accesses. The desktop
requires the complete file-backed symbol before applying the optimization,
including when the preview is limited by a project setting.

The [AArch64 stack fixture](ssa.md) contains two complete exports, `stable_slots`
and `private_slot_sum`. A differential replay compared each compiled Linux
x64 `.so` with 4,217 executions of its AArch64 reference under QEMU. The corpus
combined pairs of signed 64-bit boundary values with seeded random inputs and
checked both the direct symbol and the checked two-argument scalar ABI.

For the x86-64 SysV scalar subset, `LEA` into a 32-bit destination can be
emitted as arithmetic on SSA values. The base, scaled index and signed
displacement produce a result modulo 2^32. The exporter keeps argument
slots in SysV order even when a base or index reads a later argument first.
RIP-relative and stack-based addresses still require target runtime
evidence.

For x86-64 PE, TigrRev reads the file-backed exception directory to size
named exports with a matching runtime-function record. It validates the
ordered executable ranges and associated unwind headers before using the
sizes. Chained unwind fragments retain their existing inferred boundaries.
[Microsoft x64 exception-handling format](https://learn.microsoft.com/en-us/cpp/build/exception-handling-x64)

The PE scalar model uses `RCX`, `RDX`, `R8` and `R9` in argument order.
It preserves unused earlier slots when a later slot is live and invalidates
volatile integer registers after opaque calls. Stack arguments, shadow space,
mixed floating-point signatures and opaque callees require additional
evidence. [Microsoft x64 calling convention](https://learn.microsoft.com/en-us/cpp/build/x64-calling-convention)

Rebuild `tests/fixtures/acceptance-win64.c` with MinGW GCC using `-O2 -shared`.
Resolve `fourth` and `mixed` with `symbols`, then use `export-tigr` with their
decimal RVAs. Compare the emitted functions with calls to the original DLL
using a four-argument unsigned 32-bit contract. `on_stack` is the negative
case because it reads the fifth argument from the caller's stack.

## Batch export index

For a bounded batch of native function candidates, use:

```text
tigrrev export-tigr-index FILE OUTPUT_INDEX [MAX_FUNCTIONS] [MAX_BYTES]
```

The default limit is 256 functions and the accepted range is 1--2048. Defined
native symbols are selected first; ELF files then use `.eh_frame_hdr` starts
to fill remaining slots, which allows a stripped binary to retain additional
function-boundary evidence. For each selected function the CLI writes a
candidate beside the index using the names `<OUTPUT_INDEX>.0.tg`,
`<OUTPUT_INDEX>.1.tg`, and so on. The index is a plain text manifest
containing the input format, machine, address, symbol, evidence source,
candidate path, per-function status, and ABI evidence when the candidate is
inside the decode window. Duplicate addresses are emitted once. Passing
`MAX_BYTES` (1--67108864) enables bounded instruction lifting
over executable sections; direct-call and prologue seeds discovered there are
added as `source=callgraph-seed` after metadata candidates. Omitting it keeps
the operation metadata-only, so ABI status is `unknown` for candidates outside
the window. For Windows x64 PE exports sized by runtime function records,
the ABI evidence comes from a decode starting at the export address if the
whole function fits within `MAX_BYTES`. The command continues after an
individual failure, records it in the index, and returns a non-zero status.

Example:

```text
tigrrev export-tigr-index E:/authorized/lib.so work/lib-export/index.txt 32
```

The parent directory must already exist. Relative index paths are subject to
the same ignored-work policy as single-function export, so generated source
and the manifest remain local artifacts and are not repository content.

For a reproducible Windows workflow that adds the input SHA-256 without
requiring a crypto API in the native CLI, use:

```powershell
.\scripts\export-tigr-index.ps1 `
  -InputPath E:\authorized\lib.so `
  -OutputIndex work\lib-export\index.txt `
  -MaxFunctions 32 `
  -MaxBytes 65536
```
