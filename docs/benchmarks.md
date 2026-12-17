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
