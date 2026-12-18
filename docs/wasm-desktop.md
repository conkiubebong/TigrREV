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

The renderer supports `if`/`else`, standalone blocks, and loops, including
indexed block signatures. Block exits carry the target's result operands.
Loop back-edges assign the loop parameters together before jumping to the
header. A false `br_if` keeps the branch operands on the stack.
`br_table` renders the indexed choices and default as a switch. The
renderer checks label depths and branch operand counts. Unsupported control
instructions stop rendering with a diagnostic. See the
[WebAssembly instruction format](https://webassembly.github.io/spec/core/binary/instructions.html)
and [execution rules](https://webassembly.github.io/spec/core/exec/instructions.html).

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
