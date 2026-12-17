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

All outputs remain in ignored `out/`. The gate checks that each artifact is
present and non-empty; it does not publish or push binaries. Use
`-SkipTests` only when the full test gate has already passed in the same
workspace and the release build matrix needs to be repeated.
