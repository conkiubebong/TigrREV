# LLM-assisted runtime analysis

TigrRev treats LLM output as an optional reconstruction step, not as a
decoder. `TigrDisasm`, TigrIL, CFG, SSA and the call graph remain the source of
machine-code evidence. `engine/llm_context.tg` creates a bounded context that
includes function boundaries, graph relationships, TigrIL operations and
runtime observations.

Unknown indirect and tail-dispatch edges remain in the context as
`unknown [kind]` callees. They are not silently omitted, so a flattened or
obfuscated dispatcher remains visible to DaoMaiUI/LLM consumers as an
unresolved relationship rather than looking like a function with no outgoing
edge.

When an authorized `.so` decrypts or generates code only after startup, a
platform adapter may feed metadata into `engine/runtime_trace.tg`:

- `decrypt_write` identifies a write into a candidate code region;
- `code_region` records a bounded executable-region observation;
- `execute` records an observed transfer into that region;
- `call` records a runtime call edge.

The trace intentionally stores addresses, sizes, thread IDs and confidence,
not raw memory bytes. Raw snapshots and generated analysis stay under ignored
`work/` or outside the repository. A future Linux/Android adapter can capture
the permitted snapshot and pass the resulting region back through the normal
Tigr decoder.

The LLM contract is evidence-first: preserve unknown operations, report
confidence, and identify runtime dependencies. A generated Tigr source file is
still a reconstruction candidate and must be compiled, tested and compared
against observed behavior before being accepted.

`engine/trace_compare.tg` compares original and rebuilt metadata traces. An
exact sequence and edge set are useful acceptance signals, but they are not a
mathematical proof of equivalence: the harness must also compare return values,
memory effects, errors and representative inputs.

When comparing two load instances, a metadata trace may include
`trace_image_start` and `trace_image_end`. TigrRev then normalizes only
addresses inside that explicitly declared image range to relative offsets.
The comparison prints these addresses as `image+OFFSET`. An incomplete
range leaves addresses absolute, as does an address outside both bounds.

For a stronger harness signal, adapters may emit `return`, `memory_read`,
`memory_write`, and `error` events. TigrRev compares their order and metadata
keys (address, target/result, and size) and reports missing or unexpected
effects. Return and error payloads are compared as recorded, even when the
integers fall in the image range. Untyped register payloads are also compared
as recorded. The test corpus must cover representative inputs and the
adapter must define how it encodes return values and error codes.

The CLI exposes this contract without reading raw binary data:

```text
tigrrev runtime-show work\trace-original.txt
tigrrev trace-compare work\trace-original.txt work\trace-rebuilt.txt
```

The trace files may be produced by an external authorized runtime adapter. They
are local work products and must remain under ignored paths.

Linux and Android ptrace adapters may add ABI register checkpoints at
call/return boundaries. These values are compared as an ordered metadata
sequence, separately from call edges and memory effects; raw memory bytes are
not placed in the trace.

The built-in target adapters can contribute observed control-flow events:
Linux x86-64 uses `trace-calls TID OUTPUT MAX_STEPS`, while Android ARM64 uses
the same command through bionic. The Linux runtime gate exercises a forked
child and observes direct and indirect call targets; Android is compile-gated
until an authorized debuggable device is available.

`engine/runtime_graph.tg` joins observed `call` events to static ELF sections
through the saved runtime maps. Internal caller/target pairs receive static
addresses and labels; an external target remains `unknown` with reduced
confidence. The join does not infer a target from a missing map or from a
load-bias guess.

The CLI form is:

```text
tigrrev runtime-join IMAGE TRACE MAPS
```

This is a metadata join only. It does not execute the image, read new process
memory, or claim that every static function was reached.

`engine/runtime_capture.tg` is the shared adapter contract. A platform adapter
must establish executable/readable/writable ranges from an authorized maps or
debugger source before recording an event. Out-of-range transfers and memory
effects are rejected; `set_image_range` records only a file-backed executable
image span. The module does not read process bytes or claim that a map alone
proves execution.

`record_code_digest` accepts a bounded byte slice already read by an authorized
adapter, verifies that the range is readable and executable, and stores only a
32-bit FNV-style digest. `trace-compare` checks the digest sequence and set;
raw captured bytes remain outside the trace and repository.

`record_decrypt_write` records only the destination and size of an observed
write into a bounded writable/executable region. It never stores the written
bytes, but the event participates in ordered behavioral comparison.

After a bounded capture, use the explicit raw decoder path:

```text
tigrrev disasm-raw arm64 work\runtime-code.bin BASE_ADDRESS INSTRUCTION_COUNT
```

This intentionally requires the architecture and runtime base address. It
prevents a raw memory blob from being mistaken for a complete ELF/PE file and
does not invent symbols or function boundaries.

The Linux and Android target CLIs provide the same capture workflow with an
executable-map guard:

```text
tigrrev-memory-linux capture-code PID ADDRESS LENGTH work\runtime-code.bin work\runtime-code.trace [PATH]
tigrrev-memory-android capture-code PID ADDRESS LENGTH work\runtime-code.bin work\runtime-code.trace [PATH]
```

The trace contains only region/digest metadata; the raw bytes stay in the
ignored local work file and are explicitly fed to the raw decoder afterward.
For lazy-decrypt timing, `watch-code` samples the same bounded range with a
maximum of 1000 samples and reports digest changes only; it never stores the
sampled bytes in the trace.

`analyze-raw` runs the same bounded lift, CFG seed and call-graph path over the
raw region. It labels the input `RAW` and `.runtime`, so downstream consumers
cannot confuse a partial runtime snapshot with a complete shared library.

`decompile-raw` continues from the same lift through SSA and emits a Tigr
reconstruction candidate. The candidate must still be compiled and checked
against runtime traces; it is not claimed to be the original source.

For a bounded region that still resides inside an ELF/PE container, use
`decompile-region FILE OFFSET COUNT OUTPUT [ADDRESS]`. This preserves the
container's architecture context while keeping the selected byte range and
virtual address explicit.

For a function whose ABI is known to be signed `i64` with at most four
arguments, `package-candidate` generates a temporary `[[lib]]` manifest and C
callbacks. `scripts/package-tigr-candidate.ps1` builds it under an ignored
scratch directory. Unknown JNI objects, pointers, structures, TLS and mutable
buffers remain outside this narrow packaging contract until a dedicated ABI
harness is available.
