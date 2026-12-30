# Mach-O inspection

`tigrrev inspect FILE` reads little-endian thin Mach-O 32-bit and 64-bit
files. It reports sections as `segment,section` pairs with virtual address
and size, file offset, and file-backed byte count. Zero-fill sections keep
their virtual size with zero file-backed bytes. Sectionless segments such as
`__PAGEZERO` and `__LINKEDIT` appear as segment metadata.

`entry` is the virtual address resolved from the image's entry command.
For `LC_MAIN`, the offset must point to a unique file-backed instruction
section in `__TEXT` and agree with that section's virtual-to-file mapping.
For a thin little-endian x86-64 or ARM64 executable with `LC_UNIXTHREAD`,
TigrRev reads the initial `rip` or `pc` from the architecture's general-purpose
thread state. It validates every record's word count against the command
bounds and requires the entry to lie in unique file-backed code. The ARM64
entry must be four-byte aligned. Duplicate entry commands and conflicting
entry command types cause inspection to reject the image. Files without a
supported entry command report `entry=0`.
[Apple's entry-command validation](https://raw.githubusercontent.com/apple-oss-distributions/dyld/main/mach_o/UnsafeHeader.cpp),
[LLVM thread-state layouts](https://raw.githubusercontent.com/llvm/llvm-project/main/llvm/include/llvm/BinaryFormat/MachO.h)

`tigrrev symbols` uses each `nlist` section ordinal and address to distinguish
code and data. Function sizes remain unknown in this table.
Apple documents the section records and load commands in its
[Mach-O loader header](https://github.com/apple-oss-distributions/xnu/blob/main/EXTERNAL_HEADERS/mach-o/loader.h).

The [binary loader tests](../tests/binary_test.tg) cover valid `LC_UNIXTHREAD`
records for both architectures, invalid state sizes, a non-code target, an
unaligned ARM64 target, supplemental state records, and competing entry
commands. Big-endian thin analysis and 32-bit `LC_UNIXTHREAD` entry recovery
are outside the current coverage.

For a CLI check with LLVM 19.1.7, two images linked from
`tests/fixtures/macho_function_starts.c` were given an `LC_UNIXTHREAD`
command in place of `LC_MAIN`, preserving the original entry address and
section offsets. `tigrrev inspect` matched `llvm-objdump --macho
--private-headers` for x86-64 `rip=0x100000490` and ARM64 `pc=0x100000494`.

## Function starts in stripped images

`tigrrev function-starts FILE` reads `LC_FUNCTION_STARTS` in a thin image.
The parser bounds the ULEB128 deltas to the `__LINKEDIT` payload, adds the
offsets to the `__TEXT` base, and checks each address against file-backed
instruction sections. A malformed table yields no function starts. Ordinary
`inspect` keeps the section metadata and reports a warning. The table layout
and terminator are defined in
[Apple's dyld implementation](https://raw.githubusercontent.com/apple-oss-distributions/dyld/main/mach_o/FunctionStarts.cpp).

CLI analysis, decompilation, export indexing, and the desktop Function
Explorer use the linker starts alongside symbols. An anonymous linker start
is shown as `sub_<address>`. The table supplies starts only. A linker
start's candidate range ends at the next linker start in the same section
or at the section boundary. The analyzer can refine that limit by following
decoded branches and fallthroughs from the entry. When the reachable region
is closed and includes a return, `end_source=reachable-return` marks the end
of the last reachable instruction. A direct call into the candidate range
also retains its target's reachable bytes. Reachable unknown instructions,
unresolved indirect control flow, or jumps outside the range preserve the
candidate limit. The Tigr export index records the boundary used by the
decompiler.

To verify recovery after stripping the source symbols:

```bash
mkdir -p work/macho-sections
for arch in x86_64 arm64; do
    out="work/macho-sections/$arch-starts"
    clang --target="$arch-apple-macos11" -O1 -ffreestanding -c \
        tests/fixtures/macho_function_starts.c -o "$out.o"
    ld64.lld -arch "$arch" -platform_version macos 11.0 11.0 -e _main \
        -o "$out.macho" "$out.o"
    llvm-strip --strip-all -o "$out-stripped.macho" "$out.macho"
    llvm-objdump --macho --function-starts --syms "$out-stripped.macho"
    ./out/tigrrev-linux function-starts "$out-stripped.macho"
    ./out/tigrrev-linux analyze-section "$out-stripped.macho" "__TEXT,__text"
done
```

Both linked fixtures expose one entry and two uncalled helpers. LLVM prints
the addresses in hexadecimal and TigrRev prints them in decimal.

For range verification, assemble and link
`tests/fixtures/macho_range_paths.S` for the same targets in place of the C
fixture. After stripping, use `llvm-objdump --macho --function-starts -d` to
compare against `tigrrev decompile FILE ADDRESS`. The first start has two
return paths followed by alignment padding. The second has a return path
and an unresolved indirect jump. `export-tigr-index FILE OUTPUT_INDEX 3`
records the ends selected for both functions.

### Compact unwind fallback

When a linked executable, dylib, or bundle supplies no function starts,
TigrRev can seed function starts from `__TEXT,__unwind_info`. It reads
regular and compressed second-level pages, checks that offsets stay in
order and within the indexed page, and requires each reported address to
map to unique file-backed code. It skips zero encodings and entries marked
as continuations. A malformed page discards the fallback table and leaves
ordinary Mach-O inspection available. [LLVM compact unwind layout](https://github.com/llvm/llvm-project/blob/main/libunwind/include/mach-o/compact_unwind_encoding.h)

The CLI, export index, and Function Explorer identify this source as
compact unwind. The CLI uses `source=macho-compact-unwind` and gives these
anonymous candidates medium confidence. Entries supply start evidence.
Ends still depend on separate evidence, such as a closed decoded region
with a reachable return. A linker can fold adjacent unwind entries, so
the fallback may omit some functions. [LLD unwind folding](https://github.com/llvm/llvm-project/blob/main/lld/MachO/UnwindInfoSection.cpp)

This fixture uses LLVM 19.1.7 to hide exported names, omit
`LC_FUNCTION_STARTS`, and strip the symbol table. Both TigrRev starts
match the offsets shown by `llvm-objdump` after adding the image base.

```bash
mkdir -p work/macho-sections
for arch in x86_64 arm64; do
    out="work/macho-sections/$arch-unwind-starts"
    options=()
    if [ "$arch" = arm64 ]; then options=(-defsym=ARM64=1); fi
    llvm-mc -triple="$arch-apple-macos11" "${options[@]}" -filetype=obj \
        tests/fixtures/macho_compact_unwind.s -o "$out.o"
    ld64.lld -arch "$arch" -platform_version macos 11.0 11.0 -e _main \
        -no_function_starts -no_exported_symbols -o "$out.macho" "$out.o"
    llvm-strip --strip-all -o "$out-stripped.macho" "$out.macho"
    llvm-objdump --macho --unwind-info "$out-stripped.macho"
    tigrrev function-starts "$out-stripped.macho"
    tigrrev analyze-section "$out-stripped.macho" __TEXT,__text
    tigrrev export-tigr-index "$out-stripped.macho" "$out-index.txt" 2
done
```

### ARM64 authenticated returns

`RETAA` and `RETAB` authenticate the link register using the stack pointer
and the instruction's key selection before transferring control. TigrRev
keeps the authentication operation and return edge in the pseudocode and
uses the edge when bounding a body from `LC_FUNCTION_STARTS`. Generated Tigr
reports that authentication needs a target runtime adapter. Its placeholder
raises an exception if called. [Arm instruction reference](https://support.arm.com/documentation/100076/0100/A64-Instruction-Set-Reference/A64-General-Instructions/RETAA--RETAB?lang=en)

```bash
mkdir -p work/macho-auth-return
llvm-mc -triple=arm64-apple-macos11.0 -mattr=+v8.3a -filetype=obj \
    tests/fixtures/macho-arm64-auth-return.S -o work/macho-auth-return/fixture.o
ld64.lld -arch arm64 -platform_version macos 11.0 11.0 -e _main \
    -o work/macho-auth-return/fixture.macho work/macho-auth-return/fixture.o
llvm-objdump --macho --function-starts --disassemble --mattr=+v8.3a \
    work/macho-auth-return/fixture.macho
tigrrev analyze-section work/macho-auth-return/fixture.macho __TEXT,__text
```

Both authenticated fixtures should have eight-byte bodies. The LLVM output
also shows alignment NOPs before the following linker starts. TigrDiff
reports `reachable-return` as the size source.

## Exported names in stripped images

The symbol reader recovers ordinary local exports from
`LC_DYLD_EXPORTS_TRIE` or the export range in `LC_DYLD_INFO[_ONLY]`. The
trie must fit within a unique `__LINKEDIT` mapping. TigrRev adds a recovered
name when its address maps to a unique section and `LC_SYMTAB` supplies
no definition for that name. The CLI labels those records
`source=macho-export-trie`. Executable entries can be selected by name in
the decompiler, and their sizes still depend on separate range evidence.
[Apple Mach-O load command definitions](https://github.com/apple-oss-distributions/xnu/blob/main/EXTERNAL_HEADERS/mach-o/loader.h)

Re-exports, thread-local and absolute values, and stub/resolver entries
remain outside the local symbol list recovered from the trie. Invalid
edges, repeated nodes, and overflowing encodings discard the trie results
while leaving any readable nlist symbols available.

```bash
mkdir -p work/macho-export-trie
llvm-mc -triple=arm64-apple-macos13 -filetype=obj \
    tests/fixtures/macho-export-trie.S -o work/macho-export-trie/fixture.o
ld64.lld -arch arm64 -platform_version macos 13.0 13.0 -dylib -fixup_chains \
    -o work/macho-export-trie/raw.dylib work/macho-export-trie/fixture.o
llvm-strip -s -o work/macho-export-trie/stripped.dylib work/macho-export-trie/raw.dylib
llvm-objdump --macho --private-headers --exports-trie --syms work/macho-export-trie/stripped.dylib
tigrrev symbols work/macho-export-trie/stripped.dylib
```

Use `-no_fixup_chains` to exercise the legacy command. Both versions of the
fixture should expose `_fixture_export_function` and `_fixture_export_data`
with an empty nlist table. The hidden symbol is only present in the
unstripped symbol table.

## Universal containers

`tigrrev inspect FILE` lists a universal container's zero-based slice
indexes, CPU types and subtypes, offsets, lengths, and alignment exponents.
The loader accepts up to 256 slices with thin Mach-O headers.
The `table_bits` field describes the width of the FAT records. The `bits`
field on each slice describes that slice's Mach-O header. The reader checks
each range against the container and compares the table's CPU type and base
subtype with the embedded header. It rejects overlapping slices and duplicate
architecture identities. The on-disk layouts are documented in
[Apple's FAT header](https://github.com/apple-oss-distributions/xnu/blob/main/EXTERNAL_HEADERS/mach-o/fat.h)
and [LLVM's FAT64 definitions](https://raw.githubusercontent.com/llvm/llvm-project/main/llvm/include/llvm/BinaryFormat/MachO.h).

`tigrrev inspect FILE SLICE_INDEX` inspects a selected slice in memory.
Section offsets are relative to the selected slice, whose position in the
container appears on the preceding `slice` line.
`tigrrev macho-extract FILE SLICE_INDEX OUTPUT` copies the selected bytes to a
fresh output path. For example, with files and outputs under `work/`:

```text
tigrrev inspect work/example.universal
tigrrev --slice 1 inspect work/example.universal
tigrrev --slice 1 symbols work/example.universal
tigrrev --slice 1 analyze-section work/example.universal __TEXT,__text
tigrrev --slice 1 export-tigr-index work/example.universal work/example-index.txt 3
tigrrev macho-extract work/example.universal 1 work/example-arm64.macho
```

Use the index shown by inventory for the architecture you want. Extraction
preserves the original slice bytes, including a big-endian thin slice when
one is present. The thin loader checks load commands within the selected
slice's byte range.

The `--slice INDEX` prefix also supports `function-starts`, `disasm`,
`analyze`, `callgraph`, `decompile`, `decompile-name`, and `export-tigr`.
These operations use a little-endian slice directly from the container.
Pass slice-relative file offsets to `disasm` and `analyze`. Addresses are
virtual addresses from the selected image. CLI reports, exported Tigr
source, and the batch export index identify the slice by index, machine,
and container range.

On Windows, open the universal file in the DaoMaiUI desktop and choose an
entry in **Architecture slice**. The desktop analyzes that slice in memory
and shows its functions, assembly, hex, and pseudocode. The active choice
follows the analysis tab when switching files or refreshing. Until you
choose a slice, the desktop shows the architecture selector and leaves the
analysis panes empty. Unsupported slices report their status in the
desktop and are still available through the CLI extraction command.

## Compare with LLVM

From the repository root in a shell with Clang, LLD, and LLVM tools available:

```bash
mkdir -p work/macho-sections
for arch in x86_64 arm64; do
    clang --target="$arch-apple-macos11" -O1 -ffreestanding -c \
        tests/fixtures/macho_sections.c -o "work/macho-sections/$arch.o"
    ld64.lld -arch "$arch" -platform_version macos 11.0 11.0 -e _main \
        -o "work/macho-sections/$arch.macho" "work/macho-sections/$arch.o"
    llvm-objdump --macho --private-headers --section-headers --syms \
        "work/macho-sections/$arch.macho"
    ./out/tigrrev-linux inspect "work/macho-sections/$arch.macho"
    ./out/tigrrev-linux symbols "work/macho-sections/$arch.macho"
    ./out/tigrrev-linux analyze-section "work/macho-sections/$arch.macho" "__TEXT,__text"
done
clang --target=i386-apple-macos10.13 -O1 -ffreestanding -c \
    tests/fixtures/macho_sections.c -o work/macho-sections/i386.o
llvm-objdump --macho --section-headers --syms work/macho-sections/i386.o
./out/tigrrev-linux inspect work/macho-sections/i386.o
./out/tigrrev-linux symbols work/macho-sections/i386.o
```

For the linked files, compare the LLVM address of `_main` with TigrRev's
`entry` and the `__TEXT,__text` virtual address and file offset with the
section table. Verify that the constants and zero-filled variables appear as
objects. The i386 file exercises 32-bit section and symbol records, including
a valid code symbol at address zero. Only the x86-64 and ARM64 samples
exercise instruction analysis.

To check both universal table layouts with those same compiled slices:

```bash
daomai run tests/fixtures/macho_universal_fixture.tg work/macho-sections
daomai build tests/macho_slice_cli_validation.tg --path modules/tigr_process --path modules/tigr_posix -o out/macho_slice_cli_validation
./out/macho_slice_cli_validation out/tigrrev-linux work/macho-sections
for table in 32 64; do
    file="work/macho-sections/universal$table.macho"
    llvm-objdump --macho --universal-headers "$file"
    ./out/tigrrev-linux inspect "$file"
    ./out/tigrrev-linux inspect "$file" 1
    ./out/tigrrev-linux macho-extract "$file" 1 "work/macho-sections/extracted$table.macho"
    cmp "work/macho-sections/extracted$table.macho" work/macho-sections/arm64.macho
done
```

The CLI validation compares both slices' scoped output and exports with
their thin counterparts. It also validates [binary diff](diff.md) on
reordered slices against the corresponding thin inputs. For the stripped
function-start fixtures above, place copies named `x86_64.macho` and
`arm64.macho` in a separate local fixture directory and pass that
directory with `--stripped`.
