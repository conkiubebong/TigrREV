# TigrDiff

`engine/diff.tg` compares defined named symbols and sections reported by the
loader. Stripped images can still produce section or ELF LOAD-region results.
Names with multiple candidates on either side are marked `ambiguous`. Each
unambiguous row retains its addresses, sizes, and fingerprints. The CLI also
reports `file_content=equal|different` for the complete files, including bytes
outside mapped sections.

The `change` and `section_change` fields report `added`, `removed`, `changed`,
`unchanged`, or `ambiguous`. A symbol's address, size, kind, and binding and a
section's address, mapped size, file-backed size, and flags can affect this
status. The accompanying `content` field describes the byte evidence.

| Content | Evidence |
| --- | --- |
| `equal` | Both complete file-backed ranges contain identical bytes. |
| `different` | Both ranges are available and their lengths or bytes differ. |
| `unavailable` | At least one side has no unique, nonempty file-backed range. |

A moved function can have `change=changed content=equal`. A zero-sized symbol
can have `change=unchanged content=unavailable`. The 32-bit fingerprints are
diagnostic. Matching fingerprints are followed by an exact byte comparison.
Symbol ranges must fit inside one virtual and file-backed mapping. Conflicting
file offsets for a matching range leave its content unavailable.

Comparison uses the stored bytes, so relocations can change content.

## WebAssembly bodies

When both inputs are WebAssembly, TigrDiff uses the function index as a
positional key. Imports count toward the index and have no body. Every
`wasm_body_change` row reports the file offsets, sizes, and exact byte
comparison of the locals and instructions, excluding the encoded length
prefix. The `signature` column compares parameter and result types even
when the type indices differ between modules. [WebAssembly code section](https://webassembly.github.io/spec/core/binary/modules.html#code-section)

Changing only the file offset gives `changed` with `content=equal`.
Changed locals or instructions give `content=different`. An absent body
has offset `-1`. If either body index fails, the CLI reports
`wasm_body_error` and keeps the section comparison available.

Function order can change between builds. The `wasm_export_change` rows
pair exported functions by exact export name and show both module indices.
The quoted name escapes quotes and backslashes and renders control and
non-ASCII bytes as `\xNN`. Each side is marked `defined`, `import`, or
`missing`. An import reexport can have a comparable signature and has no
body. If a name moves to a new index, its row is `changed` even when the
bytes and signature stay equal.
[WebAssembly export section](https://webassembly.github.io/spec/core/binary/modules.html#export-section)

Malformed export names, duplicate names, and out-of-range function indices
produce `wasm_export_error`. Positional body rows remain available if the
function index is valid. Equal body bytes and signatures establish byte and
type agreement. Runtime behavior can also depend on imports, tables and
other functions.

To check pairing across a reorder, generate two modules from the fixture
and run the diff. The generator instantiates both modules and calls each
named export with the same five inputs, including the signed 32-bit limits.

```powershell
node tests/fixtures/wasm-export-diff.mjs work/wasm-export-diff
.\out\tigrrev.exe diff work/wasm-export-diff/left.wasm work/wasm-export-diff/right.wasm
```

The bodies at indices 1 and 2 differ in the positional comparison.
`"increment"` moves from 1 to 2 and `"d\xc3\xa9crement"` moves from 2 to 1.
Each named export reports `content=equal signature=equal`.

To reproduce a body-byte change, assemble
`tests/fixtures/wasm-indirect-call.wat` with `wat2wasm`. In a copy under
`work/`, replace the one `i32.sub` instruction with `i32.add` and assemble
that copy. Run `tigrrev diff LEFT RIGHT`. Function 1 reports different
bytes with an equal signature. Function 3 keeps equal body bytes even
though `dispatch(19, 7, 1)` now returns 26 instead of 12.

## Dalvik methods

For two standalone DEX files, TigrDiff pairs defined bodies by owner,
method name, parameter descriptor, and return descriptor. The
`dex_method_change` rows distinguish overloads and report each side's
`code_off`. Duplicate identities are ambiguous.
[DEX method and code-item format](https://source.android.com/docs/core/runtime/dex-format#code-item)

- `content` compares the stored instruction array, including payloads.
- `frame` compares register counts, argument words, outgoing words, and
  access flags.
- `handlers` compares bounded try ranges and ordered catch targets relative
  to the method's instruction array. Typed catches use resolved class
  descriptors so type-table renumbering alone preserves the comparison.

Each field reports `equal`, `different`, or `unavailable`. A new file
offset can mark a method as changed while its content stays equal.
Debug offsets and debug records are outside the body comparison. The same
instruction bytes can still refer to different strings, methods, or fields
after an index table changes.

To replay the overload fixture, compile each version separately:

```bash
for side in left right; do
    mkdir -p "work/dex-method-diff/$side"
    javac --release 8 -d "work/dex-method-diff/$side" \
        "tests/fixtures/dex-method-diff/$side/DexDiffFixture.java"
    d8 --min-api 23 --output "work/dex-method-diff/$side" \
        "work/dex-method-diff/$side/DexDiffFixture.class"
done
tigrrev diff work/dex-method-diff/left/classes.dex work/dex-method-diff/right/classes.dex
```

`pick(I)I` changes its instructions, `pick(J)J` keeps identical instruction
bytes, and `guarded(I)I` changes which exception type it catches while the
instruction bytes stay equal.

## Desktop

Open both binaries in TigrRev and choose **Compare tabs**. Set **Left tab**
and **Right tab**, then choose **Run comparison**. The view reports changed
sections and symbols, DEX method comparisons, WebAssembly bodies, linker-start comparisons, and
exact byte matches.
Use the page buttons to browse longer reports and **Back to analysis** to
return to the active tab.

Comparison runs in a hidden TigrRev process. **Cancel comparison**,
changing either input, or returning to analysis discards the running
request. The desktop opens only the displayed page of the worker's
temporary local report. It removes the report when the comparison is
closed or replaced. Single-page reports are removed after loading.
The desktop shortens unusually long rows for display.

For a Mach-O universal file, pick its architecture in the analysis tab
before comparing. The comparison view shows the selected slice and its
container offset on each side. The desktop uses the same comparison engine
as the CLI.

## CLI

The CLI surface is:

```text
tigrrev diff LEFT RIGHT [--left-slice INDEX] [--right-slice INDEX] [--match-functions] [--unwind-ranges]
```

Choose slices independently when either input is Mach-O universal. Use
`tigrrev inspect FILE` to find each index. A universal container can store
the same architecture at a different index in each version.

```text
tigrrev diff work/old.universal work/new.universal --left-slice 1 --right-slice 0
```

The `left_slice` and `right_slice` rows record the selected architecture
and its range in the container. `file_content` covers all bytes of each
selected image. Symbol and section rows use the same selected images.
Omit a side's selector to compare its entire thin executable.

With `--match-functions`, the CLI also looks for a removed function and an
added function with identical stored bytes. Both inputs must have the same
format, machine, and bitness. Each candidate needs a unique name and a complete,
nonempty file-backed executable range. An identically named function or a
repeated body fingerprint on either side leaves the candidate unmatched.
ARM and Thumb functions are matched within their respective modes.

For x86-64 and ARM64 Mach-O, named functions can acquire a comparable
byte range from an exact `LC_FUNCTION_STARTS` or compact unwind start. The
probe stops at the next recorded start, the executable section end, or
4096 bytes, whichever comes first. The reachable decoded region must be
closed and contain a return. An unresolved indirect transfer, unsupported
reachable instruction, or jump that leaves the probe prevents recovery.
Direct calls outside the probe retain their return continuation for this check.
The compared bytes run from the linker start through the last reachable
instruction, excluding trailing alignment. Symbol and match rows record
`left_size_source=reachable-return` or `right_size_source=reachable-return`
for inferred sizes.

For matching Mach-O architectures and bitness, `linker_entry` rows
compare anonymous starts at the same byte offset in a uniquely named
executable section. Both images must supply a validated start
at that position, and each can use either source. Entries can report `equal`, `different`, or
`unavailable`, along with each virtual address and recovered size.
These rows also appear when only one of the two inputs retains names.
When compact unwind contributes either start, the report includes
`left_start_source` and `right_start_source`. The desktop shows both
sources when they differ.

With `--match-functions`, `linker_match=identical-bytes` can pair
recovered bodies at different positions when at least one start is
unnamed. A pair must have different virtual addresses and must fall
outside the same-position comparison above. It needs a unique size and
fingerprint among the recovered bodies on each side, followed by exact
byte equality. Named starts participate in the uniqueness check. Each row
reports both virtual addresses, start sources, and the recovered body size.
Compact unwind can omit starts when the linker folds adjacent entries, so
uniqueness applies to the bodies recovered from the available evidence.

To reproduce an anonymous comparison, build the
[compact unwind fixture](macho.md#compact-unwind-fallback) twice for each
architecture. Add `-defsym=CHANGE_MAIN=1 -defsym=MOVE_LEAF=1` to `llvm-mc`
for the right-hand build. Run `tigrrev diff LEFT RIGHT --match-functions`
on the stripped outputs. The entry body changes at section offset zero
and the leaf moves with identical bytes. To test different start sources,
omit `-no_function_starts` when linking the right-hand build.

The extra `function_match=identical-bytes` rows record names, addresses, and
size. The original added and removed rows are preserved. An exact byte
match is evidence for investigating a rename. Calling convention, relocations,
and external state still matter for behavioral equivalence.

### ELF unwind coverage

Use `--unwind-ranges` to compare validated FDE PC spans with the same ELF
virtual start address. This also works on sectionless ELF through
`PT_GNU_EH_FRAME`. Comparison requires ordered starts and disjoint spans.
Overlapping spans on either side are excluded from byte comparison and
exact matching, including spans contained within another span. Adjacent
spans may share an endpoint. Starts without comparable spans still get
an `unavailable` row when both inputs report that start.
[Linux Standard Base exception frames](https://refspecs.linuxfoundation.org/LSB_4.1.0/LSB-Core-generic/LSB-Core-generic/ehframechpt.html)

With `--match-functions`, the CLI also pairs unique
identical FDE byte ranges at different virtual addresses. The
`unwind_match` rows carry `size_source=fde-pc-range` because an FDE can
cover a fragment of a function. [Unwind validation](functions.md)

The desktop shows changed or unavailable unwind coverage and matches from
that same comparison. For a source-backed CLI replay on a Linux host:

```sh
mkdir -p work/elf-unwind-diff
for version in left right; do
    flags=
    if [ "$version" = right ]; then flags=-DRIGHT_VERSION; fi
    file="work/elf-unwind-diff/$version"
    cc -shared -nostdlib -Wl,--eh-frame-hdr $flags tests/fixtures/unwind-diff.S -o "$file.so"
    readelf --debug-dump=frames "$file.so"
    strip --strip-section-headers -o "$file-stripped.so" "$file.so"
done
tigrrev diff work/elf-unwind-diff/left-stripped.so work/elf-unwind-diff/right-stripped.so \
    --unwind-ranges --match-functions
```

The same options compare x64 or ARM64 PE exception-directory coverage between
two PE images. Addresses are RVAs, and inferred coverage is labeled
`pe-pdata-range`. [PE range replay](functions.md)

Run the source-backed regression cases with
`daomai run --strict --path . tests/diff_test.tg`. They cover equal fingerprints
with different bytes, moved sections, duplicate names and bodies, ARM code
modes, missing ranges, and whole-file comparison. The x86-64 ELF fixture
exercises the command with a moved function, a modified body, and duplicate
bodies.

```sh
mkdir -p work/function-diff
cc -shared -nostdlib tests/fixtures/function-diff.S -o work/function-diff/left.so
cc -shared -nostdlib -DRIGHT_VERSION tests/fixtures/function-diff.S -o work/function-diff/right.so
tigrrev diff work/function-diff/left.so work/function-diff/right.so --match-functions
```

The [Mach-O range fixtures](macho.md#function-starts-in-stripped-images)
exercise both reachable return paths and an unresolved indirect jump.
Build the assembly fixtures as `x86_64-paths.macho` and
`arm64-paths.macho` with `ld64.lld -no_exported_symbols` so the symbol-rename
test only has to edit `LC_SYMTAB`. Keep the corresponding `-stripped.macho`
variants and pass their directory to
`tests/macho_slice_cli_validation.py --range-fixtures DIRECTORY` with
the CLI and thin fixture directory described in the Mach-O guide.
