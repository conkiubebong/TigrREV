# Call graph baseline

`engine/callgraph.tg` builds edges from lifted calls while preserving
uncertainty:

- direct `call`/`bl` edges retain their target address with high confidence
  when the target is inside an executable section; targets outside the image
  remain as `direct-outside` edges with unknown confidence;
- `blr`/indirect calls create an edge whose callee is `0` and whose kind is
  `indirect`, rather than inventing a target;
- caller selection uses the nearest discovered function start at or before the
  call site within the same executable section, and respects a known function
  size;
- CLI and desktop output annotate resolved direct targets with their symbol
  name when the function table contains one, including bounded AArch64 and
  x86-64 PLT mappings;
- runtime call joins resolve a call-site inside a sized function to its owning
  static function while preserving unknown labels for unmapped code;
- when no discovered function contains the call site, `caller=0` represents an
  unknown caller rather than a fabricated function;
- duplicate edges are removed deterministically.
- x86-64 RIP-relative indirect calls resolve to `indirect-resolved` high-
  confidence edges when the slot address matches a named defined/import symbol;
  this covers evidence-backed IAT/GOT/PLT targets without guessing arbitrary
  pointers.
- A call through a named ELF/PE import slot is labeled `indirect-import`; the
  edge address is the slot address and the symbol name is retained separately.
- A call through an exact relative-relocation slot is labeled
  `indirect-relocation` and targets the relocation addend. This is an internal
  image-relative edge with medium evidence, not a recovered source-level name.
- ARM64 register indirect calls can use a bounded backwards slice through
  `address.make`, register-immediate arithmetic, and a memory load. The
  slice is bounded by the current caller's instruction start; the resulting
  slot is resolved only when it matches a named defined/import symbol.
- ELF RELA `.got`/`.rela.dyn` slots are also named as `import` symbols when
  the relocation's dynamic symbol is a function. A zero file entry remains a
  relocation-pending slot; runtime capture evidence is required for its actual
  pointer value.
- The dispatch evidence renderer reports `slot_symbol` separately from the
  runtime pointer. A named import identifies the call contract, but does not
  claim that the external library's runtime address is inside the analyzed
  image.
- AArch64 `R_AARCH64_RELATIVE` slots retain their ELF addend as an internal
  static target. The addend is evidence for the image-relative target, not a
  runtime pointer until the load bias/capture is observed.
- `br`/indirect tail-dispatch edges are retained as `tail-indirect` when the
  target is unknown, or `tail-indirect-relocation`/`tail-indirect-resolved`
  when the bounded slot slice has evidence. This keeps control-flow-flattened
  function relationships visible without turning every unresolved branch into
  a guessed function.

Vtable discovery and general pointer/data-flow based indirect-call recovery
remain later evidence passes.

## CLI export

Use the bounded whole-file command to inspect relationships across executable
sections rather than only the currently selected function:

```text
tigrrev callgraph FILE [MAX_BYTES] [arm|thumb]
```

The default scan limit is 8 MiB and the accepted maximum is 64 MiB. The
loader still reads the input image to inspect its metadata; the limit bounds
the executable instruction scan and graph construction. Output includes
function seeds and edges with
`kind` and `confidence`; unresolved indirect calls are retained as
`callee=unknown`. The input file and any captured runtime data remain local
work products.

For large images, relocation parsing is lazy and is performed only when the
scanned instructions contain an indirect call or jump. The callgraph command
does not parse the complete unwind table; use `tigrrev unwind FILE` separately
when unwind-derived function seeds are required.

For ARM32, the command defaults to the A32 decoder. Pass `thumb` to select
the Thumb decoder for a Thumb region; a mixed ARM/Thumb image still needs
separate region analyses because the binary does not provide one universal
instruction mode.
