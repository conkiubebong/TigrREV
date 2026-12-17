# TigrStudio semantic research

TigrRev supplies the binary loader, decoders, TigrIL, CFG and SSA, source
export and ABI harness. TigrStudio adds a versioned knowledge layer over that
pipeline. The [skills index](../../skills/README.md) routes an agent to
the relevant method. The [knowledge index](../../knowledge/README.md) points
to reusable rules with replayable evidence.

For Android inputs, [APK context](apk-context.md) describes the package
inventory and the evidence needed to connect DEX, ELF and JNI observations.

1. Establish file bounds, instruction semantics and function boundaries.
2. Lift machine evidence into TigrIL and SSA. Record the conditions that
   justify any simplification or algorithm hypothesis.
3. Export a Tigr candidate and report unresolved effects and warnings.
4. Build and run the original and the candidate on a declared domain.
5. Promote a reusable claim to the knowledge base with its evidence scope.

## Record fields

A version 1 record describes the claim, original architecture, fixture and
function, input domain, observable output, assumptions, limitations, and
links to regression and replay instructions. The executable evidence includes
assembler or compiler provenance, candidate ABI, and exact cases. Use decimal
strings for signed 64-bit inputs and outputs to preserve precision across
JSON consumers. Keep tracked fixture source separate from ignored binary
artifacts and logs. Record algorithm hypotheses separately until exercised by
a reproducible check.

Use different labels for unit, sampled differential, property-based,
exhaustive and formal evidence. For exhaustive results, record the finite
domain and case count. For proofs, record the model assumptions and a
replayable proof or certificate. Version 1's runner currently supports the
sampled AArch64-to-Linux-x86-64 integer ABI path.

## Replay the AArch64 signed comparison

From Windows, with DaoMai and WSL containing GNU AArch64 Binutils,
`qemu-aarch64` and Python 3:

```powershell
.\scripts\test-semantic-pattern.ps1 -Id aarch64-cmp-signed
```

The runner validates the tracked input, independently assembles and runs the
original under QEMU, checks the object window against GNU objdump, exports the
function by symbol, builds a candidate, then exercises its direct and callback
ABI against the listed cases. Artifacts are kept under
`work/semantic-patterns/`, with labeled disassembly logs under
`work/external/`. A pass covers only the record's declared observations and
cases.
