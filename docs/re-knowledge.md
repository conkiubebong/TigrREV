# RE knowledge packs

`engine/re_knowledge.tg` contains small, deterministic reverse-engineering
playbooks. Each playbook has a signal, a proposed action, required evidence and
a safety/interpretation risk. The list is intended to be supplied to a future
DaoMai Graph assistant or LLM backend as guidance, not as an authority that
can override observed bytes, traces or analyst decisions.

The important path for a packed or runtime-decrypted `.so` is:

1. Static triage establishes format, architecture and safe section bounds.
2. An authorized isolated runtime adapter records executable-region and call
   metadata when static bytes do not contain the final code.
3. TigrRev decodes the observed region and joins it to the static graph.
4. ABI/type candidates are inferred only from repeated evidence.
5. A Tigr replacement is built in a separate ignored work directory.
6. Exported symbols, ABI calls, return values, memory effects and error paths
   are compared against the original under the same permitted test harness.

`engine/trace_compare.tg` reports missing and unexpected call edges and order
mismatches. This makes a failed reconstruction visible instead of silently
accepting a replacement that merely builds.

The framework must report mismatches. It must not claim that a rebuilt `.so`
is equivalent merely because it compiles or passes a small sample. Original
`.so` files, snapshots, generated libraries and traces remain local work
products and are excluded by repository hygiene rules.

The external case notes also establish reusable clues for TigrRev: inspect
`JNI_OnLoad` and `.init_array` early; model `RegisterNatives`; preserve
indirect-table/flattened control flow; correlate indexed runtime string
decryptors; distinguish raw syscalls from libc wrappers; and retain tool
version, stderr and digest with every observation. These are now represented as
skills in `engine/re_knowledge.tg`. The Ghidra `idata/~index.dat` file is only
project-index metadata (the inspected entry points at `libnzxkjmfw.so` and an
MD5 record); it is not the unpacked native code and is not copied into TigrRev.

For AArch64 dispatch tables, ELF RELA evidence is separated into two cases:
named import slots identify an external call contract, while
`R_AARCH64_RELATIVE` addends identify an image-relative pointer. Neither is
treated as a runtime address until the load mapping or capture confirms it.

The generic selection is available through `tigrrev re-skills`; pass `true true`
when a runtime trace exists and unresolved/obfuscated code is present. For a
real binary, use the evidence-driven profile command:

```powershell
tigrrev re-skills-file E:\path\to\authorized\lib.so [TRACE] [ENCRYPTED_STRINGS]
```

It derives only bounded routing signals from the file: format/machine, JNI
evidence, indirect JNI dispatch evidence, `.init_array`, defined-function
presence, and an explicitly supplied runtime/encrypted-string observation.
Specialized playbooks are omitted when their signal is absent; the command
does not infer decryption, dispatcher targets, or semantic equivalence.

The knowledge pack also distinguishes two runtime-only cases seen in external
authorized notes: `runtime-integrity-gate` requires a trace of the exact
JNI/init-array verdict path, and `lazy-runtime-string-lifecycle` requires
observations of indexed decryptor calls and output lifetime. Neither skill
permits replacing missing evidence with a guessed bypass or a fabricated
string table.

It also records three environment-observation playbooks: `anti-debug-surface`
for ptrace/signal/timing evidence, `procfs-mapping-integrity` for fd and
mapping metadata, and `environment-path-differential` for keeping raw syscall,
wrapper, vDSO, file and hardware observations separate. These playbooks guide
measurement and attribution; they do not instruct the analyst to bypass a
protection or modify the target environment.

For runtime-unpacked libraries, the knowledge pack also distinguishes
`runtime-code-identity` from `dual-mapped-jit-code`. The former requires a
bounded runtime digest and a file/map identity record before comparing bytes;
the latter correlates RW/RX aliases, file offsets, inode/path and deleted or
anonymous mappings. Neither signal authorizes an unbounded memory scan or
turns a digest difference into a semantic verdict.

The `syscalls-raw` CLI implements the first part of the syscall-vs-wrapper
playbook for bounded raw code: AArch64 `svc`/`x8`, ARM32 `svc`/`r7`, RISC-V
`ecall`/`x17`, and x86-64 `syscall`/`rax` are retained with ABI source and
constant-number confidence. A missing constant is reported as unresolved
rather than guessed from a nearby call.

The `condition-flag-recovery` playbook covers condition-sensitive code such as
AArch64 `cmp`, `cmn`, `tst`, `cset`, `csel` and conditional branches. It keeps
the producer, consumer, flag mask and path constraints together in the SSA
evidence. The decompiler may simplify a condition only when those facts are
proven; an unsupported NZCV flag remains an explicit runtime-dependent
condition and is not promoted to semantic equivalence.
