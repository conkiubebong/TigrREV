# WebAssembly function analysis

The CLI and desktop model join WebAssembly function declarations to code
bodies. Each entry records the module function index, declared type index,
instruction file offset, and byte size. Imported functions occupy the first
indices and have no body in the module. Imports of memories, tables, globals,
or tags do not shift those indices. These rules follow the
[WebAssembly binary format](https://webassembly.github.io/spec/core/binary/modules.html).

```text
tigrrev wasm-functions FILE
tigrrev decompile FILE INSTRUCTION_OFFSET
```

Use the reported instruction offset with `decompile`. The desktop Function
Explorer exposes the same bodies and labels them with the module function
index. Both paths decode only within the chosen body.

For ordinary function signatures, pseudocode uses the declared parameter
and result types. Each direct call consumes its arguments in stack order and
produces the declared number of results. Results are named by call-site
address, including multiple results from one call. An explicit `return` or
the final `end` of a supported body emits the result values.
Unsupported instructions, unresolved signatures, and inconsistent stack
counts leave an explicit diagnostic. The call and return rules are defined
in the [WebAssembly execution specification](https://webassembly.github.io/spec/core/exec/instructions.html#function-calls).

`call_indirect` keeps the encoded type and table indices and consumes the
selector above the call arguments. Table indices count imported tables
before declared tables. For a known `funcref` table and ordinary function
signature, the renderer emits `call_indirect_checked(table_N[selector],
type_M, ...)` and the signature's results. The operation denotes a runtime
lookup and keeps the bounds, null-entry and type checks implicit in
`call_indirect`. Missing or unsupported table metadata leaves a diagnostic
and stops the preview at the call.

The renderer supports `if`/`else`, standalone blocks, and loops, including
indexed block signatures. Block exits carry the target's result operands.
Loop back-edges assign the loop parameters together before jumping to the
header. A false `br_if` keeps the branch operands on the stack.
`br_table` renders the indexed choices and default as a switch. The
renderer checks label depths and branch operand counts. Unsupported control
instructions stop rendering with a diagnostic. See the
[WebAssembly instruction format](https://webassembly.github.io/spec/core/binary/instructions.html)
and [execution rules](https://webassembly.github.io/spec/core/exec/instructions.html).

For typed bodies, declared locals start with the default for their type.
When a local can be assigned, each `local.get` captures the current value
in a temporary. A later `local.set` or `local.tee` can then write the local
without changing an earlier value on the operand stack. `local.tee` also
leaves its input value on the stack. Local declaration runs stay compact
even when the body references a high local index. Unavailable declarations
or out-of-range local indices stop the preview.
[WebAssembly variable instructions](https://webassembly.github.io/spec/core/exec/instructions.html#variable-instructions)

Malformed lengths, invalid local declarations, and mismatched declaration
and body counts suppress the entire index. The loader bounds the integer
encodings and recognizes common 32-bit import descriptors, including shared
memory limits. Full operand-stack, type-reference, and signature validation
requires a WebAssembly validator. Typed reference descriptors and memory64
import descriptors are outside the indexer's supported subset.

## Compare with LLVM

From the repository root with Clang, wasm-ld, and LLVM tools available:

```bash
mkdir -p work/wasm-index
clang --target=wasm32 -O1 -nostdlib \
    -Wl,--no-entry,--allow-undefined,--export=invoke_host,--export=constant_value \
    tests/fixtures/wasm_function_indices.c -o work/wasm-index/imported.wasm
llvm-readobj --symbols work/wasm-index/imported.wasm
llvm-objdump -h -d work/wasm-index/imported.wasm
./out/tigrrev-linux wasm-functions work/wasm-index/imported.wasm
```

`host_increment` is imported as index 0. The function bodies belong to
`invoke_host` at index 1 and `constant_value` at index 2. Compare the
instruction offsets with the first instructions in LLVM's disassembly.

Build `tests/fixtures/wasm_typed_calls.c` with the same command, replacing
the two export options with `--export=typed_calls`. The body calls a two-argument
import, passes that result to a void import, and returns the result of a
second two-argument call. Run `decompile FILE OFFSET` at the instruction
offset reported by `wasm-functions`.

To check an `if` with a value produced by either arm:

```bash
clang --target=wasm32 -c tests/fixtures/wasm_if_arms.S -o work/wasm-index/if-arms.o
wasm-ld --no-entry --allow-undefined --export=choose_arm \
    work/wasm-index/if-arms.o -o work/wasm-index/if-arms.wasm
llvm-objdump -d work/wasm-index/if-arms.wasm
./out/tigrrev-linux wasm-functions work/wasm-index/if-arms.wasm
```

Run `decompile` at the listed offset. Each branch should contain one
imported call and assign its own result. The addition after `end` uses the
merged value.

Build `tests/fixtures/wasm_loop_labels.S` with the same assembly command and
export `sum_down` and `table_pick` to check label branches. `sum_down`
uses `br_if` to carry an accumulated value out of a block and `br` to
return to the loop header. `table_pick` uses an inner and an outer block to
produce different results for case zero and the default.

## Check an indirect call

```bash
mkdir -p work/wasm-indirect
wat2wasm tests/fixtures/wasm-indirect-call.wat -o work/wasm-indirect/dispatch.wasm
wasm-objdump -d work/wasm-indirect/dispatch.wasm
./out/tigrrev-linux wasm-functions work/wasm-indirect/dispatch.wasm
```

Run `decompile FILE OFFSET` on function index 3. Its pseudocode should
contain `call_indirect_checked(table_1[param_2], type_0, param_0, param_1)`.
A WebAssembly runtime should return 26 and 12 from `dispatch(19, 7, slot)`
at slots 0 and 1 respectively. Slots 2 through 4 should trap for an
incompatible function, a null entry, and an out-of-bounds index respectively.

## Check local values across writes

```bash
mkdir -p work/wasm-linear-locals
wat2wasm tests/fixtures/wasm-linear-locals.wat -o work/wasm-linear-locals/capture.wasm
./out/tigrrev-linux wasm-functions work/wasm-linear-locals/capture.wasm
```

Run `decompile FILE OFFSET` on function 0. The preview should initialize the
scratch local to zero and preserve the reads on either side of the writes.
The original `capture(input)` returns `input + 14` with i32 wrapping. For
example, `capture(2147483634)` returns `-2147483648`.

## Check integer memory access

```bash
mkdir -p work/wasm-memory-widths
wat2wasm tests/fixtures/wasm-memory-widths.wat -o work/wasm-memory-widths/widths.wasm
wasm-objdump -d work/wasm-memory-widths/widths.wasm
tigrrev wasm-functions work/wasm-memory-widths/widths.wasm
tigrrev decompile work/wasm-memory-widths/widths.wasm 69
tigrrev decompile work/wasm-memory-widths/widths.wasm 102
```

The renderer supports single-memory `memory32` integer loads and stores,
including the narrow variants. The mnemonic records sign extension, zero
extension, or store width. A load is evaluated into a temporary at its
original position so a later store cannot change its result. In the
pseudocode, `_checked` denotes a bounds-checked WebAssembly access to memory
0. Its effective address is the unsigned i32 operand plus the immediate
offset without i32 wraparound. `align_log2` records the alignment hint.
[WebAssembly memory instruction semantics](https://webassembly.github.io/spec/core/exec/instructions.html#memory-instructions)

The fixture's `observe(0, 0x1234567880000001n)` returns
`[-2147483647n, 2147483649n, 255]` in a JavaScript WebAssembly runtime. The
first two values read the same four bytes before the later byte store. The
third value reads the truncated byte from that store. With one 64 KiB page,
`probe(65530)` returns `0n` and both `probe(65531)` and `probe(-1)` trap.
