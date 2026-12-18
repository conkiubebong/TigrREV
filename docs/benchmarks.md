# Repeatable native benchmarks

The benchmark harness measures bounded, read-only CLI work against an
authorized external input. It never executes the input binary and never copies
it into the repository:

```powershell
.\scripts\benchmark.ps1 `
  -InputPath E:\path\to\authorized\lib.so `
  -Iterations 5 `
  -Section .text `
  -AnalysisLimit 1048576
```

The commands measured are `inspect`, `symbols`, `strings`, and `jni`; when a
section is supplied, `analyze-section` is also measured. Pass
`-IncludeCallgraph` to add the bounded `callgraph` command. Its scan limit is
`-AnalysisLimit` when positive, otherwise 8 MiB. Each run records minimum,
average, and maximum wall-clock milliseconds. Results default to
`work\benchmarks\*.csv`, which is
ignored by Git. Rows include the input and executable SHA-256 digests,
input format and architecture, target, and the selected scope.

Use `-DisasmOffset` and `-DisasmCount` (1–4,096 instructions) for a
decoder window. `-FunctionAddress` adds function decompilation and, for
DEX, separate `dex-cfg` and `dex-ir` rows at that `code_off`. `dex-ir`
includes lifting, CFG construction, SSA and report generation. On native
binaries, `decompile` includes the analysis used to render pseudocode.
These rows are end-to-end process timings and include binary loading and
CLI output. Get the decimal address from `tigrrev symbols` and the file
offset from the executable section mapping before measuring a window.

`-AnalysisLimit` accepts `0` (use the command default) through `67108864`
bytes (64 MiB). Negative values and larger values are rejected before the
input is resolved or the CLI is launched, so a benchmark cannot silently use a
different scan bound.

The harness is intentionally a baseline rather than a performance claim.
Compare reports only when Tigr compiler/runtime, target, build mode, input
hash, iteration count, and analysis limit are recorded. The desktop harness
measures model load, shell startup, and an optional headless input replay:

```powershell
.\scripts\benchmark-ui.ps1 `
  -InputPath E:\path\to\authorized\lib.so `
  -Iterations 5 -IncludeAnalyzeReplay
```

It builds each selected benchmark executable once and measures its native
runs, so compiler startup is outside the timed runs. The `desktop-model` row
uses the selected file and records its SHA-256. The `ui-smoke` row draws
one frame using the embedded fixture and leaves the file hash blank.
Both rows record the executable hash, compiler version, and build mode.
Their timings include process startup.

`-IncludeAnalyzeReplay` adds an Analyze click on a warm 1280 × 800 shell.
The native harness resolves the button's hit bounds from the first frame,
injects DaoMaiUI pointer-down and pointer-up events, and asserts that only
the release requests an analysis. It reloads the file and applies the snapshot
through the same state update used by the desktop.

| Command | Measured interval |
| --- | --- |
| `ui-analyze-click` | Pointer press through the software-rasterized result frame, including pointer press and release frames. |
| `ui-analyze-model` | File reload, analysis, and applying the new snapshot. |
| `ui-analyze-frame` | Building and software-rasterizing the result frame. |

The replay measures direct model work in-process after the first frame. It
excludes production analysis worker launch and snapshot transport, OS input
delivery, window presentation, dirty-region optimizations, and display latency.

### Background Analyze replay

Pass `-IncludeWorkerReplay` to measure the same click using the Windows
desktop's `AnalysisJob` and snapshot transport. The headless shell draws
while polling the worker, with a requested 16 ms pause between pending
frames. The run checks that the returned pseudocode and Tigr source match
the initial snapshot of the same input.

```powershell
.\scripts\benchmark-ui.ps1 -InputPath work/arm64-stack-signed/fixture `
  -Iterations 7 -IncludeAnalyzeReplay -IncludeWorkerReplay `
  -OutputPath work/desktop-worker-bench/arm64-fixture.csv
```

| Command | Measured interval |
| --- | --- |
| `ui-worker-click` | Pointer press through the rasterized result frame, including polling pauses. |
| `ui-worker-first-frame` | Request submission through the first pending frame, including worker launch. |
| `ui-worker-longest-pending-frame` | Longest poll-and-draw step before result arrival, excluding the pause between frames. |
| `ui-worker-result-frame` | Poll, read the snapshot report, apply it, and draw the result frame. |

`MinPendingFrames` and `MaxPendingFrames` show how many pending frames were
drawn per click across the iterations. A pending frame still consumes UI
processing time. OS input delivery, window presentation, and display
latency are outside the harness.

The following Windows x64 runs used DaoMai 0.2.29 and seven iterations per
mode. The direct replay ran before the background replay for each input.

| Input | Direct click mean ms | Worker click mean ms | Slowest pending worker frame ms | Slowest result frame ms | Pending frames |
| --- | ---: | ---: | ---: | ---: | ---: |
| AArch64 signed-stack fixture | 8.389 | 80.119 | 15.180 | 10.007 | 2 |
| DEX rethrow fixture | 12.085 | 96.852 | 24.932 | 17.552 | 2–3 |
| Authorized `libnzxkjmfw.so` | 102.974 | 203.535 | 21.925 | 28.041 | 4–5 |
| Authorized `libmediapage.so` | 262.562 | 360.937 | 27.373 | 43.007 | 8–10 |

The worker's process startup and report handoff add latency to the result.
The pending-frame measurements show how long the shell spends on individual
updates while it waits. The CSV files with input and executable digests
remain under ignored `work/desktop-worker-bench/`.

### Function Explorer replay

The Windows x64 release harness also measures three operations through the
background worker. `-IncludeFunctionPageReplay` clicks **Next functions** on
a file with at least two pages. `-FunctionFilterReplay QUERY` enters the
query before timing and measures **Filter functions**.
`-FunctionSelectionReplay ADDRESS` prepares an exact decimal address filter
and measures opening the matching row. Each replay checks the result against direct analysis of
the same selection. The CSV includes the replay arguments, input hash, and
executable hash alongside the usual worker timing phases.

```powershell
.\scripts\benchmark-ui.ps1 -InputPath E:\path\to\authorized\lib.so `
  -Iterations 7 -IncludeWorkerReplay -IncludeFunctionPageReplay `
  -FunctionFilterReplay jni_onload -FunctionSelectionReplay 1394216
```

The following runs used DaoMai 0.2.29, Windows x64 release builds, and seven
iterations per operation. Each row gives mean and maximum click-to-result
latency and the slowest pending frame, in milliseconds.

| Input | Operation | Mean click ms | Max click ms | Slowest pending frame ms |
| --- | --- | ---: | ---: | ---: |
| `libnzxkjmfw.so` | Analyze | 205.82 | 228.55 | 23.77 |
| `libnzxkjmfw.so` | Next page | 222.13 | 242.54 | 18.01 |
| `libnzxkjmfw.so` | Filter `jni_onload` | 217.49 | 224.98 | 18.05 |
| `libnzxkjmfw.so` | Open address `12248708` | 214.31 | 222.74 | 17.88 |
| `libmediapage.so` | Analyze | 391.20 | 422.33 | 18.18 |
| `libmediapage.so` | Next page | 392.49 | 411.38 | 18.54 |
| `libmediapage.so` | Filter `jni_onload` | 490.46 | 1006.78 | 19.78 |
| `libmediapage.so` | Open address `5932748` | 1281.90 | 2773.39 | 377.52 |

In these runs, advancing one page took about as long as Analyze. Opening the
selected `libmediapage.so` function had the largest spread, from 565.70 to
2773.39 ms. These are end-to-end observations, including worker startup
and polling pauses. CSV results are local under `work/desktop-worker-bench/` as
`navigation-comv-20261218.csv` and `navigation-comx-20261218.csv`.

### Snapshot reader comparison

The Windows x64 release builds used DaoMai 0.2.29. The baseline is commit
`47202b1`. Each build read the same 40,101-byte `TAR1` report generated for
`libmediapage.so`. Replay also measured the result frame on the original
input. The harnesses alternated order across six batches.

| Measurement | Samples per build | Baseline median ms | Updated median ms | Baseline max ms | Updated max ms |
| --- | ---: | ---: | ---: | ---: | ---: |
| Read and decode snapshot | 174 | 4.419 | 2.629 | 7.837 | 10.777 |
| Result frame including report read, state update, and rasterization | 18 | 18.237 | 17.444 | 36.050 | 41.051 |

Both medians fell and the observed maxima rose. Input and executable
digests and individual samples are in the ignored `work/desktop-report-opt/`
directory.

## In-process native engine timings

Use `-EngineByteCount` with `-FunctionAddress` to time stages of the engine
in a single Windows x64 process. Use the start of a native function and a
byte count of 1–4,096 ending on an instruction boundary. The harness checks
that the entire window maps to executable, file-backed bytes and that the
decoded instructions cover the supplied byte count. It supports x86-64,
AArch64 and RISC-V input.

```powershell
.\scripts\benchmark.ps1 -InputPath work/arm64-stack-signed/fixture `
  -FunctionAddress 4194480 -EngineByteCount 20 -Iterations 20 `
  -OutputPath work/bench-engine/arm64.csv
```

The [signed stack fixture](ssa.md) uses the `signed_byte_x` symbol. Confirm
the decimal address and size with `symbols` after rebuilding it.

| CSV command | Timed work |
| --- | --- |
| `engine-inspect` | Inspect headers and sections from the input bytes already in memory. |
| `engine-decode-lift` | Decode the selected window and lift it to TigrIL. |
| `engine-cfg` | Construct the control flow graph from those instructions. |
| `engine-ssa` | Build SSA from the graph, using the Windows integer ABI for x86-64 PE. |
| `engine-render` | Infer types and render pseudocode for the SSA function. |

The stage rows follow one warm-up pass and exclude process startup, disk
I/O, window preparation, symbol resolution and printing. Each row records
the exact function address and byte count, compiler and build mode, and
the SHA-256 digests of the input and harness executable. The regular CLI
rows still measure end-to-end commands.

The following Windows x64 means are from 20 iterations with DaoMai 0.2.29.
The byte ranges and inputs are part of each measurement.

| Input and function | Bytes | Inspect ms | Decode and lift ms | CFG ms | SSA ms | Render ms |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| AArch64 ELF `signed_byte_x` | 20 | 0.014 | 0.086 | 0.005 | 0.288 | 0.073 |
| x86-64 ELF `arithmetic` | 8 | 0.069 | 0.065 | 0.005 | 0.243 | 0.073 |
| x86-64 PE `fixture_entry` | 15 | 0.013 | 0.039 | 0.005 | 0.258 | 0.059 |
| RV64 ELF `arithmetic` | 10 | 0.009 | 0.017 | 0.002 | 0.085 | 0.028 |
| Authorized AArch64 ELF `JNI_OnLoad` | 196 | 0.046 | 0.440 | 0.010 | 1.097 | 0.267 |

The authorized input has SHA-256 prefix `AD10EA46930F`; its raw measurement
CSV remains under ignored `work/bench-engine/` beside the fixture CSV files.

### Framework milestone check

On Windows x64 with DaoMai 0.2.29, the 8-byte RV64 `rv_lui_negative`
function at address `65768` was measured over 20 iterations. The input
SHA-256 starts with `BC754222B658`. The end-to-end `inspect` and `decompile`
means were 10.37 ms and 10.53 ms. In-process decode and lift, SSA, and
pseudocode rendering averaged about 0.01 ms, 0.05 ms, and 0.01 ms.

Five worker replays on the source-backed ARM64 Mach-O inspection fixture
(SHA-256 prefix `673F5E133B8A`) averaged 86.93 ms from click to result.
The first pending frame averaged 12.71 ms and the result frame averaged
3.77 ms. These are local fixture measurements. Full input and executable
digests and the measurement rows are under ignored `work/benchmarks/` in
`milestone-rv64-engine.csv` and `milestone-desktop.csv`.

### SSA lookup comparison

Both Windows x64 harnesses were built in release mode with DaoMai 0.2.29.
For each window, the harnesses alternated order across five batches of 40
timed passes per build. The medians below cover only the SSA stage. The
baseline is commit `52bfb3a`; the updated build indexes instructions,
register slots, and predecessors once per function.

| Input and function | Bytes | Baseline ms | Indexed ms |
| --- | ---: | ---: | ---: |
| AArch64 ELF `signed_byte_x` | 20 | 0.131 | 0.078 |
| x86-64 PE `fixture_entry` | 15 | 0.116 | 0.100 |
| RV64 ELF `arithmetic` | 10 | 0.097 | 0.052 |
| Authorized `libnzxkjmfw.so` `JNI_OnLoad` | 196 | 0.969 | 0.447 |
| Authorized `libmediapage.so` `JNI_OnLoad` | 3,748 | 24.636 | 11.139 |

The CSV under `work/ssa-lookup/` records the input and executable SHA-256
digests, addresses, byte counts, and individual SSA samples. Separate CLI
runs produced identical pseudocode for the native samples and identical
Dalvik IR and pseudocode for the checked switch and rethrow methods.

### CFG lookup comparison

Both Windows x64 harnesses were built in release mode with DaoMai 0.2.29.
They alternated order across five batches of 20 timed passes per input. The
table reports the median for CFG construction on identical lifted TigrIL
windows. The baseline is commit `790253e`.

| AArch64 input | Bytes | Baseline ms | Indexed ms |
| --- | ---: | ---: | ---: |
| `cfg_branch_chain` with 511 conditional branches | 4,092 | 6.304 | 1.229 |
| Authorized `libmediapage.so` `JNI_OnLoad` | 3,748 | 0.671 | 0.356 |
| `arm64_difference` with one conditional branch | 24 | 0.003 | 0.008 |

The 24-byte sample took 5 µs more with the indexes. The CSV under
`work/cfg-index/` records all samples, input and executable SHA-256 digests,
and window bounds. CLI comparisons on the branch chain, native fixtures,
both authorized JNI windows, and the Dalvik switch and rethrow cases
produced identical reports.
[CFG fixture and build commands](cfg.md)

## Source-backed decoder, DEX and UI baseline

Build the AArch64 fixture with GNU Binutils in WSL. The decimal address
and file offset below are for the linked `arm64_difference` function with
GNU ld 2.44. Verify them with `symbols` and `inspect` after rebuilding.

```powershell
New-Item -ItemType Directory -Force work/benchmark-v1
wsl.exe -- aarch64-linux-gnu-as -o work/benchmark-v1/branch.o tests/fixtures/acceptance-aarch64-branch.s
wsl.exe -- aarch64-linux-gnu-ld -o work/benchmark-v1/branch.elf work/benchmark-v1/branch.o
.\scripts\benchmark.ps1 -InputPath work/benchmark-v1/branch.elf -Iterations 5 `
  -Section .text -AnalysisLimit 92 -IncludeCallgraph `
  -FunctionAddress 4194424 -DisasmOffset 120 -DisasmCount 6 -OutputPath work/benchmark-v1/native.csv
```

Build `DalvikBoundsFixture.java` using the [D8 fixture workflow](dex.md#compare-with-android-build-tools)
and use the `nestedRethrow` code offset from `symbols`. The sample measured
`code_off=1416` in a DEX with SHA-256 prefix `3F97401E03A7`.

```powershell
.\scripts\benchmark.ps1 -InputPath work/dex-bounds/classes.dex -Iterations 5 `
  -FunctionAddress 1416 -OutputPath work/benchmark-v1/dex.csv
.\scripts\benchmark-ui.ps1 -InputPath work/dex-bounds/classes.dex -Iterations 5 `
  -OutputPath work/benchmark-v1/ui.csv
```

Five Windows x64 runs with native executables built using DaoMai 0.2.29
produced the following wall-clock averages:

| Fixture | Operation | Mean ms | Min–max ms |
| --- | --- | ---: | ---: |
| AArch64 | Decode six instructions | 27.550 | 16.170–53.861 |
| AArch64 | Decompile `arm64_difference` | 25.348 | 19.349–36.183 |
| DEX | CFG for `nestedRethrow` | 15.809 | 12.809–21.448 |
| DEX | TigrIL and SSA for `nestedRethrow` | 17.611 | 9.939–26.865 |
| DEX | Decompile `nestedRethrow` | 16.452 | 10.018–20.818 |
| DEX | Desktop snapshot | 34.828 | 16.784–76.467 |
| Embedded UI data | Headless frame | 61.911 | 15.143–234.824 |

The Analyze replay used five runs per input on Windows x64 with DaoMai
0.2.29. The ELF hash prefix was `F1E575D67BF5` and the DEX hash prefix
was `1BA764C5364A`. Times below are the mean over each set.

| Fixture | Click through result, ms | Reload and apply, ms | Result frame, ms |
| --- | ---: | ---: | ---: |
| AArch64 ELF | 12.398 | 3.184 | 3.291 |
| DEX | 7.091 | 0.430 | 2.193 |

## Matched decoder windows with Rizin

Use the same file offset, virtual address, and instruction count for both
tools. The script checks instruction starts and mnemonics, then compares
the byte sequence returned by Rizin with the input at the requested file
offset. A mismatch stops the timing run. The script saves both disassembly
reports and a CSV with target, tool versions, and executable and input
SHA-256 digests under ignored `work\rizin-comparison\`.

```powershell
.\scripts\compare-rizin.ps1 -Rizin PATH_TO_RIZIN_EXE `
  -InputPath work/benchmark-v1/branch.elf -FileOffset 120 -Address 4194424 `
  -InstructionCount 6 -Iterations 9
```

The reference runs `pdj` with user scripts and plugins disabled. The
comparison requires the same mnemonic spelling and does not compare
operand semantics. The timing includes process startup, file loading,
and formatting of each tool's output. [Rizin disassembly commands](https://book.rizin.re/src/disassembling/intro.html)
and [CLI options](https://book.rizin.re/src/first_steps/commandline_options.html).

| Source-backed window | Instructions | TigrRev mean ms | Rizin 0.9.1 mean ms |
| --- | ---: | ---: | ---: |
| x86-64 `arithmetic`, GCC `-O2 -fPIC -shared` | 4 | 10.692 | 133.030 |
| AArch64 `arm64_difference`, GNU Binutils 2.44 | 6 | 12.841 | 132.566 |

Both nine-iteration Windows runs also passed strict GNU `objdump`
comparison for the same windows. Build the x86-64 fixture from
`tests/fixtures/acceptance-compiler.c` and locate `arithmetic` with
`symbols` and `inspect`. The measured build used offset/address `4368`.
For this shared library Rizin warned that it had no executable entry
point. The comparison used the explicitly requested symbol address.

## Verified callgraph sample

On the current Windows native build, two iterations with
`-IncludeCallgraph -AnalysisLimit 65536` produced these averages. The hashes
identify the authorized local inputs; the CSV files remain under ignored
`work\benchmarks\` paths.

| Input | SHA-256 (prefix) | Callgraph average |
| --- | --- | ---: |
| `libnzxkjmfw.so` | `AD10EA46930F...` | 703.596 ms |
| `libmediapage.so` | `BE7BF7F56309...` | 1090.348 ms |
| `libil2cpp.so` | `07FD19D616EB...` | 2655.070 ms |

These measurements are evidence for the bounded workflow, not a cross-machine
performance guarantee.

## 2026-12-18 ARM64 external baseline

Using DaoMai `0.2.29`, the authorized `libnzxkjmfw.so` input was benchmarked
with two iterations, `-IncludeCallgraph`, `-Section .text`, and an
`-AnalysisLimit` of `4096` bytes. Its SHA-256 is
`AD10EA46930FA48E19DCF55E90F4980B8DDB98EF2137B03FC72CA5B1CAE04541`.

| Command | Average ms | Min–max ms |
| --- | ---: | ---: |
| inspect | 65.389 | 56.282–74.497 |
| symbols | 71.193 | 61.777–80.608 |
| strings | 152.363 | 137.989–166.738 |
| jni | 76.664 | 75.926–77.402 |
| callgraph | 86.383 | 83.698–89.068 |
| analyze-section | 774.869 | 772.782–776.956 |

The CSV remains local at `work\benchmarks\libnzxkjmfw-20261218.csv` and is
ignored by Git.

## 2026-12-18 bounded `libmediapage.so` baseline

Using the authorized ARM64 input with SHA-256
`BE7BF7F56309CF6109A6574C5E5FCDC60AC5FD141B0D79771715F83016F938AC`, one
iteration, `-IncludeCallgraph`, `-Section .text`, and
`-AnalysisLimit 4096` produced:

| Command | Average ms |
| --- | ---: |
| inspect | 68.956 |
| symbols | 150.480 |
| strings | 158.759 |
| jni | 276.764 |
| callgraph | 232.190 |
| analyze-section | 376.871 |

The CSV is local at `work\benchmarks\libmediapage-full-20261218.csv` and is
ignored by Git.
