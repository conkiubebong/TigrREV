# Release target matrix

Run the release gate from the repository root:

```powershell
.\scripts\release-check.ps1
```

It runs the portable/target test gate, builds the native DaoMaiUI desktop
binary, and verifies the documented CLI outputs:

- Windows x64 CLI and desktop;
- Linux x64 CLI;
- Android ARM64 and ARMv7 CLI;
- macOS x64 and ARM64 CLI;
- WASM test and decompiler test entrypoints.

All outputs remain in ignored `out/`. The gate checks the format, machine,
bitness and native entry point of each artifact and records its byte count
and SHA-256 in `out/release-manifest.json`. The manifest captures the source
commit, whether the checkout was clean, and the DaoMai version. It also
records the Windows CLI and desktop smoke checks and the Linux CLI check in
WSL. Android, macOS and WASM entries have build and header verification.

`-SkipTests` rebuilds the same matrix and retains the runtime smoke checks.
It skips the full regression suite and records `full_test_suite=false`.
To inspect a copy of the matrix or recompute its digests, run
`.\scripts\verify-release-artifacts.ps1 -ArtifactDirectory PATH` and compare
the returned records with the manifest from the build. The verifier uses
the locally built CLI to read the copy as data. Both commands work locally
and create no Git tags or remote release.
