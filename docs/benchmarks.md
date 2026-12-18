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

The replay measures in-process wall-clock time after the first frame. It
excludes OS input delivery, window presentation, dirty-region optimizations,
and display latency.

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
