# Type recovery baseline

Type recovery is evidence-based. The current pass infers only facts justified
by the machine semantics:

- `rsp`, `rbp`, and `rip` versions are pointer-like;
- AArch64 `sp`/`x29` and `adr`/`adrp` results are pointer-like;
- `eax` versions are 32-bit unsigned values;
- other arithmetic register versions default to `u64`;
- calls, mixed phi inputs, and unknown memory remain `unknown`.

Every fact carries confidence and provenance. Later passes can refine these
facts using ABI arguments, symbol/debug metadata, memory access widths, JNI
signatures, and user annotations without replacing an uncertain type with a
guess.

`engine/stack.tg` now records rbp-relative stack-slot stores and loads. The
current facts are intentionally address-based; alias analysis and value
propagation across calls are later SSA/data-flow work.
