# DEX method analysis

`tigrrev symbols FILE` reads method definitions from `class_data_item`,
skipping the encoded static and instance fields. It preserves `code_off` as
the symbol address and reports the size of the `code_item` header plus its
instruction bytes. Native and abstract methods have no instruction body.
The loader checks method ownership, code alignment, and the declared data
section before reporting a body.

`tigrrev decompile FILE CODE_OFF` and the desktop Function Explorer decode
inside the selected method's `insns` range. The desktop also shows the
decoded assembly. Branch labels are emitted for decoded instruction
boundaries. An unresolved target or incomplete decode appears in the
pseudocode. Known opcodes without a renderer retain their encoded width and
appear as `op_N` records. Packed and sparse switches recover signed case
keys, byte-offset case destinations, and default fallthrough. A payload must
match the switch opcode and start at a decoded payload boundary in the same
method. A destination outside the decoded executable instructions stays
unresolved. The desktop previews up to 40 records, and pseudocode expands at
most 4,096 case entries per method. Array-data payloads consume their full
encoded extent. Array contents and exception-handler edges are outside the
current pseudocode renderer.

`tigrrev disasm FILE OFFSET COUNT` starts at a byte offset. Use the
`code_off` plus 16 for the first instruction in a standard `code_item`.
This raw view uses the declared file size as its limit. Use `decompile` or
select a desktop method when the boundary should be the individual body.
See [Android's DEX format](https://source.android.com/docs/core/runtime/dex-format#code-item)
and [Dalvik opcode formats](https://source.android.com/docs/core/runtime/dalvik-bytecode).

## Compare with Android build tools

From the repository root with a JDK and Android build tools available:

```bash
mkdir -p work/dex-bounds
javac --release 8 -d work/dex-bounds tests/fixtures/DalvikBoundsFixture.java
d8 --min-api 23 --output work/dex-bounds work/dex-bounds/DalvikBoundsFixture.class
dexdump -d work/dex-bounds/classes.dex
./out/tigrrev-linux symbols work/dex-bounds/classes.dex
```

Compare the symbol addresses against the `code_off` headings in
`dexdump`. The fixture contains static and instance fields, direct methods,
and a public instance method. In `bounded`, compare the conditional branch
target and the five argument registers of `invoke-static` with the
pseudocode. The fifth register is encoded separately from the first four.

Pass the symbol offsets for `denseSwitch` and `sparseSwitch` to
`tigrrev decompile`. Compare the signed case keys and check that each
destination points to the assignment for its return value in the Java
fixture. In `dexdump`, payload and case displacements are measured in
16-bit code units from the corresponding switch instruction. TigrRev
prints absolute file byte offsets. For either switch, the default starts
six bytes after the switch opcode.
