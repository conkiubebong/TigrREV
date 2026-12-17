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
ignored by Git; the report includes the input SHA-256 so results are not
mistakenly compared across different binaries.

`-AnalysisLimit` accepts `0` (use the command default) through `67108864`
bytes (64 MiB). Negative values and larger values are rejected before the
input is resolved or the CLI is launched, so a benchmark cannot silently use a
different scan bound.

The harness is intentionally a baseline rather than a performance claim.
Compare reports only when Tigr compiler/runtime, target, build mode, input
hash, iteration count, and analysis limit are recorded. UI responsiveness is
measured by the headless DaoMaiUI/model harness:

```powershell
.\scripts\benchmark-ui.ps1 `
  -InputPath E:\path\to\authorized\lib.so `
  -Iterations 5
```

It builds the two benchmark executables once and measures their native runs,
so compiler startup is not mistaken for UI/model latency. Each CSV row carries
the input SHA-256. This is a repeatable responsiveness baseline, not a claim
about interactive GPU/input latency; those measurements require a
platform-specific interactive runner.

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
iteration, `-Section .text`, and `-AnalysisLimit 4096` produced:

| Command | Average ms |
| --- | ---: |
| inspect | 87.026 |
| symbols | 134.263 |
| strings | 128.223 |
| jni | 255.559 |
| analyze-section | 320.817 |

The callgraph command is intentionally not included in this bounded baseline;
its whole-file symbol/relocation scan has a separate cost profile. The CSV is
local at `work\benchmarks\libmediapage-static-20261218.csv` and is ignored by
Git.
