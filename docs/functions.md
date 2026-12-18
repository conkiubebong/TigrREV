# Function discovery baseline

`engine/functions.tg` produces deterministic function seeds from evidence
already present in the loaded image and lifted IR:

- an entry point inside an executable section becomes `entry_<address>`;
- direct `call`/`bl` targets inside executable sections become `sub_<address>`;
- indirect calls, unresolved targets, and calls outside the decoded image are
  not turned into guessed functions;
- each seed retains a source and confidence value.
- ELF unwind initial locations can be added as medium-confidence `unwind`
  seeds inside the currently decoded instruction window. With section headers
  removed, the loader can read the same table through `PT_GNU_EH_FRAME`.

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

For an ELF, `tigrrev unwind FILE` gives a bounded count and sample of
file-backed executable FDE initial locations. It uses the named
`.eh_frame_hdr` section when present. Otherwise it requires a single
`PT_GNU_EH_FRAME` segment whose virtual and file ranges agree with a
`PT_LOAD` mapping. All encoded values must fit within the declared header
span. Direct absolute, PC-relative and data-relative encodings can use
2-, 4- or 8-byte values, pointer-width addresses, or bounded ULEB128.
[LSB exception frame format](https://refspecs.linuxfoundation.org/LSB_3.0.0/LSB-PDA/LSB-PDA.junk/ehframechpt.html),
[LSB ELF program headers](https://refspecs.linuxfoundation.org/LSB_5.0.0/LSB-Core-generic/generic/progheader.html).

An unwind address is a start seed. CLI decompilation can bound an unsized
range at the next unwind start in the same executable region. The CLI and
batch export index report this end as `next-unwind-seed`. DaoMaiUI
shows these seeds and previews at most 4,096 bytes, stopping at the next
seed when it is closer. The desktop export marks an unwind-only preview
as incomplete because the end is inferred.

The source-backed ELF fixture can be built with GCC and compared with GNU
`readelf` before stripping its section headers. `tigrrev unwind` should
report the same executable starts on both copies.

```sh
mkdir -p work/sectionless-unwind
cc -O2 -fno-inline -fasynchronous-unwind-tables -no-pie -Wl,--eh-frame-hdr \
    tests/fixtures/sectionless-unwind.c -o work/sectionless-unwind/fixture.elf
readelf --debug-dump=frames work/sectionless-unwind/fixture.elf
strip --strip-section-headers -o work/sectionless-unwind/sectionless.elf work/sectionless-unwind/fixture.elf
tigrrev unwind work/sectionless-unwind/fixture.elf
tigrrev unwind work/sectionless-unwind/sectionless.elf
```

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
