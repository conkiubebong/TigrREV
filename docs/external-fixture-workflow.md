# External fixture workflow

Use `scripts/analyze-external-fixture.ps1` for a local `.so`, executable, or
other supported native input:

```powershell
.\scripts\analyze-external-fixture.ps1 `
  -InputPath E:\REA_APP\workspace\comv\libnzxkjmfw.so `
  -Symbol JNI_OnLoad
```

The script records the input SHA-256, resolves the named defined function,
writes the reconstructed Tigr candidate under `work\external\`, and builds
that candidate unless `-SkipBuild` is supplied. The input is read in place and
is never copied into the repository. Both generated source and the optional
candidate binary are ignored by Git.
The script also writes a text manifest beside the generated files by default;
use `-ManifestPath` to choose another local-work destination. The manifest
records the input hash, selected symbol, command exit codes, warnings and
build status, but never embeds the input or candidate binary.

This is a local acceptance workflow, not a repository test fixture. It is
intended for authorized analysis and compiler/code-generation validation.
