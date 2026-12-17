# REA evidence methods

This document records reusable, authorized-analysis methods distilled from the
REA reports in `E:\REA_APP\workspace\comx`. It is a method guide, not a copy of
the external reports and not a bypass recipe.

## Evidence tiers

1. **Static evidence**: ELF/PE headers, sections, relocations, exports, strings,
   instruction decode, unwind ranges, CFG and call graph.
2. **Runtime evidence**: loaded mappings, registers, memory snapshots, call
   observations and return values from a permitted test process.
3. **Correlation evidence**: join runtime addresses to the file image using the
   module load bias, then resolve callers/targets using symbols, unwind starts,
   relocations and decoded control flow.
4. **Reconstruction evidence**: build a candidate, expose an explicit ABI
   contract, and compare observable traces against the original.

No single tier proves semantic equivalence. A successful native build proves
only that the candidate is syntactically and ABI-buildable.

## Method catalogue

### Layer-consistency checks

Record each observation with its source layer: Java/framework, libc, procfs,
memory mapping, or direct kernel-facing adapter. Contradictions between layers
are high-value analysis findings. TigrRev should preserve both values and their
provenance instead of collapsing them into one normalized value.

### Raw-syscall and procfs surface

For permitted test targets, inventory observations of `uname`, CPU affinity,
auxiliary-vector/HWCAP, `ptrace` state, `/proc/self/maps`, `/proc/self/status`,
mount information, and file metadata. The goal is to explain a decision path,
not to alter or evade it. Runtime adapters must require explicit opt-in and
should redact unrelated process data.

### Integrity and import-table analysis

Mark file reads, checksums, `dl_iterate_phdr`, GOT/IAT reads, `inotify`, and
memory-permission changes as evidence events. When an indirect call is found,
resolve it only when backed by a relocation, table entry, register value, or
runtime observation; otherwise retain an unresolved edge with confidence.

### Obfuscated or lazy strings

Treat encrypted strings as runtime-only evidence. Prefer observing the decoded
value at an authorized execution point and attach the event to the producing
function and call site. Do not infer a plaintext table merely from nearby bytes.

### Function-boundary recovery

Combine exports, symbols, direct-call targets, exception/unwind ranges and
runtime PCs. Unwind starts are useful seeds for stripped AArch64 libraries, but
they are not proof that every seed is a complete source-level function.

### Reconstruction validation

Validate in this order: loader/ABI, exported contract, deterministic return
values, memory effects, call/return trace, then cross-version behavior. Report
unknown inputs and adapter-dependent effects explicitly. A candidate with
`undefined SSA`, unresolved memory, indirect calls, or evidence comments must
remain marked incomplete.

## TigrRev implementation mapping

| REA method | TigrRev component |
| --- | --- |
| Layer provenance | `engine/runtime_trace.tg`, `engine/trace_compare.tg` |
| Raw-syscall/procfs inventory | Linux/Android runtime adapters |
| Integrity/import evidence | ELF relocations, `engine/callgraph.tg`, `engine/indirect_flow.tg` |
| Lazy/decoded strings | runtime observations and report annotations |
| Stripped function recovery | `engine/unwind.tg`, `engine/functions.tg` |
| Candidate validation | `engine/reconstruction_validation.tg`, `package-candidate` |

External binaries, Ghidra databases, memory dumps, generated candidates and
runtime traces belong under ignored local paths such as `work/`, `analysis/`,
`artifacts/`, or `fixtures-local/`; they must not be committed.
