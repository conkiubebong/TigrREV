# Type recovery baseline

Type recovery is evidence-based. The current pass infers only facts justified
by the machine semantics:

- `rsp`, `rbp`, and `rip` versions are pointer-like;
- AArch64 `sp`/`x29` and `adr`/`adrp` results are pointer-like;
- `eax` versions are 32-bit unsigned values;
- other arithmetic register versions default to `u64`;
- calls, mixed phi inputs, and unknown memory remain `unknown`.
- moves and register arithmetic propagate a previously proven source type;
- resolved memory values propagate their known type with explicit provenance.
- ABI arguments used as memory bases are marked pointer-like;
- call results used as memory bases are marked pointer-like;
- `fields-raw` groups repeated memory accesses by base, offset and width and
  reports read/write evidence without manufacturing a source-level struct.

Every fact carries confidence and provenance. Later passes can refine these
facts using ABI arguments, symbol/debug metadata, memory access widths, JNI
signatures, and user annotations without replacing an uncertain type with a
guess.

`engine/import_prototypes.tg` provides a deliberately small catalog for common
libc/Android imports. Its entries are rendered as prototype evidence only;
they do not override observed register use or assert the original headers.

The CLI and desktop pseudocode views emit these facts as comments containing
the inferred type, confidence, and provenance. They remain separate from the
semantic expressions so an inferred type is not mistaken for a recovered
source declaration.

`engine/stack.tg` now records rbp-relative stack-slot stores and loads. The
current facts are intentionally address-based; alias analysis and value
propagation across calls are later SSA/data-flow work.
