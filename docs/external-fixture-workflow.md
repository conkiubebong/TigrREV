# External fixture workflow

Use `scripts/analyze-external-fixture.ps1` for a local `.so`, executable, or
other supported native input:

```powershell
.\scripts\analyze-external-fixture.ps1 `
  -InputPath E:\REA_APP\workspace\comv\libnzxkjmfw.so `
  -Symbol JNI_OnLoad `
  -ObjdumpArchitecture arm64 `
  -ObjdumpFileOffset 1394216 `
  -ObjdumpAddress 1394216 `
  -ObjdumpInstructionCount 49
```

The script records the input SHA-256, resolves the named defined function,
writes the reconstructed Tigr candidate under `work\external\`, and builds
that candidate unless `-SkipBuild` is supplied. It also writes a bounded
`*.skills.txt` profile from `tigrrev re-skills-file`, so the recommended next
analysis directions are preserved beside JNI evidence and the manifest. The
input is read in place and is never copied into the repository. Both generated
source and the optional candidate binary are ignored by Git.

After a build, verify the manifest independently:

```powershell
.\scripts\verify-external-fixture-manifest.ps1 `
  -ManifestPath work\external\JNI_OnLoad.manifest.txt
```

Add `-RequireObjdump` or `-RequireDispatch` when those evidence gates are part
of the run. The verifier requires explicit candidate completeness and warning
count fields, and checks the input hash before accepting the manifest.
The script also writes a text manifest beside the generated files by default;
use `-ManifestPath` to choose another local-work destination. The manifest
records the input hash, selected symbol, command exit codes, warnings and
build status, plus explicit `candidate_complete` and
`candidate_warning_count` fields parsed from the decompiler summary. A
successful build therefore remains distinct from a semantically complete
reconstruction. The manifest never embeds the input or candidate binary. When the optional
objdump parameters are supplied, the workflow invokes strict comparison and
records its output and exit code in the manifest. All four parameters are
required together so the workflow never guesses a runtime/file-address
mapping.

To retain graph evidence for a bounded function window, add:

```powershell
.\scripts\analyze-external-fixture.ps1 `
  -InputPath PATH -Symbol JNI_OnLoad -SkipBuild `
  -RecordDispatch -DispatchFileOffset OFFSET `
  -DispatchAddress ADDRESS -DispatchInstructionCount COUNT
```

This records the deterministic indirect-dispatch view in a local
`.dispatch.txt` artifact and records its parameters and exit status in the
manifest. Resolved relocation edges and unresolved `unknown` edges are both
evidence; the workflow does not infer targets for unresolved dispatches.

This is a local acceptance workflow, not a repository test fixture. It is
intended for authorized analysis and compiler/code-generation validation.

## Latest local evidence

On 2026-12-17, the supplied `libnzxkjmfw.so` was processed without copying it
into the repository. SHA-256 was
`AD10EA46930FA48E19DCF55E90F4980B8DDB98EF2137B03FC72CA5B1CAE04541`.
`JNI_OnLoad` was recovered at `[1394216, 1394412)` with high boundary
confidence; the generated Tigr candidate compiled successfully. The result
remains explicitly incomplete because memory operations require a target
runtime adapter and one unstructured-control-flow segment remains an evidence
comment. A 49-instruction ARM64 window at file offset/address `1394216`
matched WSL GNU `objdump` boundaries, mnemonics and system-register operands.
Generated source, candidate executable and comparison logs remain under the
ignored `work\external\` directory.

The strict workflow run on 2026-12-18 also recorded `objdump_exit=0` for the
49-instruction ARM64 window. The generated candidate remains explicitly
incomplete: memory operations and post-call memory effects require a target
runtime adapter, and unstructured control flow remains an evidence comment.

The same workflow was run against the authorized `libmediapage.so` fixture at
`JNI_OnLoad` address/file offset `5932748`, size `3748` bytes (`937` ARM64
instructions). After the Tigr source emitter normalized condition names as
string literals, the generated candidate compiled successfully with
`build_exit=0`; strict comparison again reported matching boundaries,
mnemonics and system-register operands. This is a successful decoder and
candidate-build gate, not semantic equivalence: the manifest still records
external-call, memory, undefined-SSA, condition-evaluation and
unstructured-control-flow warnings.
