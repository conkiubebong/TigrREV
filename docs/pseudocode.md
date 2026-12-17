# Semantic pseudocode

`engine/pseudocode.tg` renders the current SSA subset into readable C-like
text. When symbol metadata is available, the function header preserves a
sanitized symbol name (for example `int JNI_OnLoad(void* vm, void* reserved)`);
known JNI entry points retain their ABI arity; otherwise it uses a
deterministic generated name. The body intentionally uses generated names and
explicit markers such as
`compare_not_equal`, `stack_push`, and `unknown` when the decoded evidence is
not enough to recover high-level source structure. `cbz`/`cbnz` conditions
retain their compared SSA value, while `cmp` plus conditional branch retains
the condition code. When a lifter supplies a return operand, the renderer
preserves it as `return value;`; otherwise it emits a valueless return.

This output is a semantic reconstruction artifact, not a claim that it is the
original source. Future passes can replace SSA names with inferred locals,
recover structured loops/conditions, attach types, and lower stack/memory
effects while retaining the original address provenance.

RIP-relative indirect calls and AArch64 register-indirect calls are rendered
with the resolved import name when the symbol/relocation table identifies the
IAT/GOT slot; otherwise they remain explicit `call_indirect(...)` operations.
The comment distinguishes a resolved slot from a runtime function pointer, so
the renderer does not claim that the external address is statically known.
Known libc/Android imports also receive a catalog prototype comment with
medium confidence; unknown or version-specific imports remain untyped.

DEX methods currently use a separate bounded code-item renderer. It validates
the `code_item` header and instruction extent before emitting supported
Dalvik operations such as moves, constants, arithmetic, branches, calls, and
returns. Bounded `method_ids` metadata is used to name virtual calls when it
is present. Unsupported opcodes remain explicit comments so the output cannot
silently claim semantics that the decoder did not establish.

WASM uses a separate bounded stack renderer. It tracks expression stack values
and locals for the supported subset, emits calls and memory operations, and
keeps unknown instructions as comments rather than inventing control flow.
