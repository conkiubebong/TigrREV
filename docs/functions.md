# Function discovery baseline

`engine/functions.tg` produces deterministic function seeds from evidence
already present in the loaded image and lifted IR:

- an entry point inside an executable section becomes `entry_<address>`;
- direct `call`/`bl` targets inside executable sections become `sub_<address>`;
- indirect calls, unresolved targets, and calls outside the decoded image are
  not turned into guessed functions;
- each seed retains a source and confidence value.
- common ELF `.eh_frame_hdr` initial locations can be added as medium-confidence
  `unwind` seeds when they fall inside the currently decoded instruction window;
  the complete table is never treated as a whole-file disassembly.

These are analysis seeds, not claims about the original source-level function
boundaries. Later passes can add symbol-table, unwind, export, prologue, and
recursive call-graph evidence without changing the semantic reconstruction
contract.

The CLI surface is:

```text
tigrrev analyze FILE OFFSET COUNT [ADDRESS]
```

For a section-oriented workflow, use:

```text
tigrrev analyze-section FILE SECTION [MAX_BYTES]
```

This resolves the section's file offset and virtual address from the loaded
binary, chooses the native instruction width, and delegates to the same
bounded analysis path. `MAX_BYTES` is recommended for large `.text` sections;
it limits the initial scan without copying the input into the repository.

The range is intentionally explicit in this first version: a seed is reported
only from the decoded window, so a partial analysis cannot silently imply
whole-file coverage.

The same command also prints direct and indirect call edges. An indirect edge
uses `callee=unknown` until register/data-flow or relocation evidence resolves
it.

For an ELF `.eh_frame_hdr`, `tigrrev unwind FILE` gives a bounded count and
sample of executable FDE initial locations. The parser currently accepts the
common absolute, PC-relative, data-relative, and 32-bit/ULEB forms needed by
the fixture corpus; it does not interpret the full DWARF CFI program.

For symbol evidence, use:

```text
tigrrev symbols FILE
```

For relocation evidence, use:

```text
tigrrev relocations FILE
```

The command preserves dynamic RELA and compressed `DT_RELR` entries from
sectionless ELF images and labels relative addends as image-relative evidence
rather than runtime addresses.

For conservative JNI evidence on ELF64 AArch64 images, use:

```text
tigrrev jni FILE
```

The command reports `JNI_OnLoad`, direct `RegisterNatives` evidence, bounded
`JNINativeMethod` name/signature/function triples, and low-confidence adjacent
load/`blr` dispatches inside `JNI_OnLoad` with the observed load slot. An indirect dispatch is not labeled
as `RegisterNatives` without symbol, ABI, or runtime evidence.

`analyze` also prints inferred function ranges and their confidence. Symbol
sizes are exact evidence. A defined symbol overrides a lower-confidence
prologue/direct-call seed at the same address, preserving its name and known
size. Ranges derived from neighboring seeds or section ends are labeled medium
or low confidence.

DEX analysis uses the same explicit range contract but reports method seeds by
their file-relative `code_off`; it does not pretend that a DEX offset is a
native executable address.
