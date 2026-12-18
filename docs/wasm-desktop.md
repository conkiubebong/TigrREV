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
index. Both paths decode only within the chosen body. The renderer covers a
subset of instructions and marks unsupported bytecode.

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
