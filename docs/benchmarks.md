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

The commands measured are `inspect`, `symbols`, `strings`, and, when a section
is supplied, `analyze-section`. Each run records minimum, average, and maximum
wall-clock milliseconds. Results default to `work\benchmarks\*.csv`, which is
ignored by Git; the report includes the input SHA-256 so results are not
mistakenly compared across different binaries.

The harness is intentionally a baseline rather than a performance claim.
Compare reports only when Tigr compiler/runtime, target, build mode, input
hash, iteration count, and analysis limit are recorded. UI responsiveness is
covered separately by the native desktop build and DaoMaiUI smoke gate; a
future interactive benchmark will use the same external-input policy.
