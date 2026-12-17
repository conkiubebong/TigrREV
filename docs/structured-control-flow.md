# Structured control-flow reconstruction

The decompiler now performs a conservative CFG-to-pseudocode pass after SSA.
It recognizes only patterns whose edges prove the structure:

- a conditional diamond whose two arms join at the same block becomes
  `if (...) { ... } else { ... }`;
- a conditional header followed by a body that jumps back to that header
  becomes a `while (...)` loop;
- all other CFGs retain explicit `block_*` labels and `goto` operations.

The fallback is intentional. An indirect jump, irreducible graph, missing
edge, or incomplete decode must remain visible instead of being silently
converted into a guessed high-level construct. `tests/pseudocode_test.tg`
contains synthetic diamond and loop acceptance cases.
