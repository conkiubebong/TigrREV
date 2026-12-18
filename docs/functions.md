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

Use `tigrrev unwind FILE --ranges` to report `fde_pc_end` when the search
table, FDE and associated CIE agree. TigrRev checks that each record starts
within the bounded `.eh_frame` stream and that the entire PC span maps to
executable file bytes. A bad extent or unsupported CIE leaves
`fde_pc_end=unknown` while preserving the start seed. The parser handles
32-bit record lengths, CIE versions 1 and 3, and common direct absolute
or PC-relative FDE encodings. It skips personality and language-specific
metadata without invoking handlers or interpreting unwind instructions.
[LLVM ELF frame encoding reference](https://llvm.googlesource.com/llvm-project/lld/+/refs/heads/main/ELF/EhFrame.cpp)

CLI decompilation and the batch export index report `fde-pc-range` when
an unsized preview can end at a validated FDE extent. A declared symbol
size takes precedence. An FDE extent cannot extend the preview across
the next known start. When PC coverage is unavailable, the next unwind
start can still supply `next-unwind-seed`. DaoMaiUI previews at most 4,096
bytes using the same coverage evidence. Tigr export marks an FDE-bounded
preview as incomplete because unwind coverage may describe a fragment.

On x64 PE, the same command reads the exception directory and reports
`pdata_end` as an image-relative address. TigrRev requires uniquely mapped
executable bytes and bounded unwind metadata. Chained entries and
unsupported unwind encodings do not supply a range. CLI decompilation,
batch exports and the desktop function preview can use this evidence for
anonymous entries. The CLI reports `pe-pdata-range` and marks Tigr
reconstruction from that coverage incomplete.
[Microsoft x64 exception handling](https://learn.microsoft.com/en-us/cpp/build/exception-handling-x64)

```sh
mkdir -p work/pe-unwind
x86_64-w64-mingw32-as tests/fixtures/pe-unwind-x64.S -o work/pe-unwind/fixture.o
x86_64-w64-mingw32-ld -s -e fixture_entry work/pe-unwind/fixture.o -o work/pe-unwind/fixture.exe
objdump -p work/pe-unwind/fixture.exe
tigrrev unwind work/pe-unwind/fixture.exe --ranges
tigrrev decompile work/pe-unwind/fixture.exe 4112
```

On ARM64 PE, TigrRev accepts canonical packed records and bounded
version-zero `.xdata` records. It checks instruction alignment, executable
file backing, the optional extended header, epilog scope bounds and the
next exception-table start. Packed fragments and linked records do not
provide independent ranges. The reported extent remains unwind coverage.
[Microsoft ARM64 exception handling](https://learn.microsoft.com/en-us/cpp/build/arm64-exception-handling)

```sh
mkdir -p work/pe-arm64-unwind
llvm-mc -triple=aarch64-windows-msvc -filetype=obj tests/fixtures/pe-unwind-arm64.s \
    -o work/pe-arm64-unwind/fixture.obj
lld-link /entry:fixture_entry /subsystem:console /nodefaultlib /machine:arm64 \
    /out:work/pe-arm64-unwind/fixture.exe work/pe-arm64-unwind/fixture.obj
llvm-readobj --unwind work/pe-arm64-unwind/fixture.exe
tigrrev unwind work/pe-arm64-unwind/fixture.exe --ranges
```

The source-backed ELF fixture can be built with GCC and compared with GNU
`readelf` before stripping its section headers. `tigrrev unwind` should
report the same executable starts on both copies.

```sh
mkdir -p work/sectionless-unwind
cc -O2 -fno-inline -fasynchronous-unwind-tables -no-pie -Wl,--eh-frame-hdr \
    tests/fixtures/sectionless-unwind.c -o work/sectionless-unwind/fixture.elf
readelf --debug-dump=frames work/sectionless-unwind/fixture.elf
strip --strip-section-headers -o work/sectionless-unwind/sectionless.elf work/sectionless-unwind/fixture.elf
tigrrev unwind work/sectionless-unwind/fixture.elf --ranges
tigrrev unwind work/sectionless-unwind/sectionless.elf --ranges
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

## PE exports by ordinal

`tigrrev symbols` reports the ordinal of each bounded PE export. Named
exports keep their names. When an occupied address table slot has no name,
the tool displays `#N`, where `N` is the ordinal base plus the slot index.
If the DLL already exports that literal name, TigrRev chooses an unused
ordinal label and still reports the numeric ordinal.
Empty slots are skipped. A forwarder appears as an undefined reference
with its target text, so it cannot seed a local function. DLLs with an entry
RVA of zero can still supply function seeds through their exports.
[Microsoft PE export tables](https://learn.microsoft.com/en-us/windows/win32/debug/pe-format#the-edata-section-image-only)

```bash
mkdir -p work/pe-ordinal-exports
x86_64-w64-mingw32-as -o work/pe-ordinal-exports/fixture.o tests/fixtures/pe-ordinal-exports.S
x86_64-w64-mingw32-ld --shared --entry 0 -s -o work/pe-ordinal-exports/fixture.dll \
    work/pe-ordinal-exports/fixture.o tests/fixtures/pe-ordinal-exports.def
x86_64-w64-mingw32-objdump -p work/pe-ordinal-exports/fixture.dll
tigrrev symbols work/pe-ordinal-exports/fixture.dll
tigrrev decompile-name work/pe-ordinal-exports/fixture.dll '#5'
```

This fixture uses ordinal base 5, 15 address slots, and two names.
Ordinal 5 is an unnamed function that returns 42. The name at ordinal 11
uses an address-table index of 6. Ordinal 19 is a forwarder.
## Function starts report

```text
tigrrev function-starts FILE
tigrrev function-starts FILE --page OFFSET COUNT
tigrrev --slice INDEX function-starts UNIVERSAL_MACHO
tigrrev plugin FILE function-starts
```

The report starts with `function_starts=N` and gives one row per recorded
address. It uses Mach-O `LC_FUNCTION_STARTS` or compact unwind, the ELF
unwind search table, and the exception directory in x64 or ARM64 PE. The
rows identify the evidence as `macho-function-start`,
`macho-compact-unwind`, `elf-eh-frame-hdr`, or `pe-pdata`. PE addresses are
RVAs. ELF and Mach-O addresses are image virtual addresses. The ELF search
table is available through `PT_GNU_EH_FRAME` on a supported sectionless file.

When the corresponding FDE or PE exception entry provides a validated
range, the row adds `coverage_end` as an exclusive address and
`coverage_source=fde-pc-range` or `coverage_source=pe-pdata-range`.
Coverage records an unwind extent. Mach-O rows and ELF starts with
unverified FDEs omit those fields. The report uses metadata and can be empty
when there are no usable entries.

`--page` accepts a zero-based row offset and a positive row count, both
in decimal. `function_starts` still reports the total. The next line gives
`page_offset`, `page_count`, and `next_offset`. Use `next_offset` for the
next call on the same unchanged input. `next_offset=none` marks the final
page. An offset at or past the total returns an empty page. Each call
validates the full table and renders only the requested rows, so malformed
or conflicting unwind information is treated consistently across pages.
This option also works with `--slice INDEX`.

The native CLI and plugin reports were compared on the sectionless ARM64
ELF, both PE unwind fixtures, and stripped Mach-O compact unwind fixtures
for x86-64 and ARM64. See the [Mach-O fixture](macho.md#compact-unwind-fallback)
and the ELF and PE fixture commands above.
