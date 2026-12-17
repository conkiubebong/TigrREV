# TigrRev semantic reconstruction contract

TigrRev's decompiler target is semantic reconstruction, not byte-for-byte
recovery of the original source. A successful reconstruction may use different
variable, function, type, and temporary names, provided that its behavior is
supported by the recovered evidence.

## Correctness levels

1. **Byte correctness** — decoded instruction boundaries, operands, and target
   addresses match an independent decoder.
2. **Control-flow correctness** — recovered basic blocks and edges account for
   direct branches, calls, returns, and documented indirect-flow uncertainty.
   When a block contains a proven comparison, its following conditional edge
   retains the recovered operands and signed/unsigned relation.
3. **Data-flow correctness** — register, stack-slot, memory-read, and
   memory-write dependencies are represented without inventing values.
   Scalar memory widths and sign-extending loads remain explicit in the
   pseudocode (`memory_u8`, `memory_u16`, `memory_u32`, `memory_i32`, and
   `memory_v128`).
4. **Semantic equivalence** — generated pseudocode preserves observable return
   values, memory effects, calls, exceptions, and relevant side effects for
   the tested inputs and environment.
5. **Source resemblance** — optional presentation quality: readable names,
   structured loops, recovered types, and idiomatic C/Tigr-like output.

The first four levels are correctness requirements. Source resemblance is a
quality improvement and must never override uncertainty in the evidence.

## Naming and uncertainty

- Compiler-generated names such as `v_001`, `stack_20`, and `arg_0` are valid.
- A name recovered from symbols, JNI registration, strings, or debug metadata
  must retain its provenance.
- Unknown types remain explicit (`u64`, `ptr<T>`, `opaque_struct`) rather than
  being silently guessed.
- Indirect calls, stripped symbols, obfuscated control flow, and unavailable
  runtime state produce an uncertainty marker and an evidence note. Memory
  facts are conservatively invalidated after an opaque direct or indirect
  call; later loads are rendered as unknown rather than reusing a pre-call
  value without a callee model or runtime trace.
- Conditional-select/set operations retain a
  `condition evaluation is partial; unsupported flags require target runtime
  adapter` warning. Their
  condition names are emitted as valid literals, but TigrRev does not invent
  NZCV/flag state that was not recovered from the analyzed context.

## Acceptance

Every reconstructed function must retain a link to its input address range,
decoded instruction list, CFG, and data-flow facts. Tests compare behavior and
side effects against a fixture or an independent reference; they do not compare
original variable names or formatting.
