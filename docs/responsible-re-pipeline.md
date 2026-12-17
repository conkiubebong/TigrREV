# Responsible reverse-engineering pipeline

Use TigrRev only for software and devices that are owned by, or explicitly
authorized by, the analyst. The output is an evidence-backed reconstruction
candidate, not a promise to recover the original source exactly. Stripping,
optimization, inlining, obfuscation, missing types, and runtime-generated code
can make names, boundaries, types, comments, and source structure unrecoverable.

## Evidence-first loop

1. Record the input path, SHA-256, format/architecture, and the exact command.
2. Inspect the container and symbols/relocations first; preserve unknown and
   low-confidence results instead of guessing.
3. Compare bounded decoder windows with GNU `objdump`. On Windows, run the
   comparison through WSL and use the appropriate cross-objdump for Android
   ARM64/ARM32. Keep file offset and virtual address separate.
4. Lift only bounded regions to TigrIL/CFG/SSA and export a Tigr candidate.
5. If a rebuild is needed, use the NDK/Clang for an Android `.so` shim while
   DaoMai's Android shared-library backend is unavailable. Verify ABI,
   exports, relocations, `dlopen`, representative calls, and authorized
   runtime traces; a successful build or one passing call is insufficient.
6. Report provenance, confidence, unresolved targets, warnings, and test
   limits with every conclusion.

Useful entry points are `scripts\compare-objdump.ps1`,
`scripts\analyze-external-fixture.ps1`,
`scripts\package-android-shim.ps1`, and
`scripts\validate-tigr-candidate.ps1`. The detailed contracts live in
[`external-fixture-workflow.md`](external-fixture-workflow.md),
[`objdump-comparison.md`](objdump-comparison.md), and
[`android-shared-library-audit.md`](android-shared-library-audit.md).

## Artifact boundary

Original `.so`/APK files, dumps, memory captures, generated Tigr/C sources,
candidate libraries, traces, manifests, and WSL/NDK build outputs are local
analysis artifacts. Keep them under ignored `work\`, `analysis\`,
`artifacts\`, or `fixtures-local\` (or outside the repository); never use
`git add -f` for them. Before committing, run
`scripts\verify-repository-hygiene.ps1`, `git diff --check`, and
`git ls-files --others --exclude-standard`.
