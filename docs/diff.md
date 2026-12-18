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

## Desktop

Open both binaries in TigrRev and choose **Compare tabs**. Set **Left tab**
and **Right tab**, then choose **Run comparison**. The view reports changed
sections and symbols, linker-start comparisons, and exact byte matches.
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
tigrrev diff LEFT RIGHT [--left-slice INDEX] [--right-slice INDEX] [--match-functions]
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

For x86-64 and ARM64 Mach-O, named functions with an exact
`LC_FUNCTION_STARTS` entry can acquire a comparable byte range. The
probe stops at the next linker start, the executable section end, or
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
executable section. Both images must supply a validated linker start
at that position. Entries can report `equal`, `different`, or
`unavailable`, along with each virtual address and recovered size.
These rows also appear when only one of the two inputs retains names.
These rows describe position-based comparisons.

With `--match-functions`, `linker_match=identical-bytes` can pair
recovered bodies at different positions when at least one start is
unnamed. A pair must have different virtual addresses and must fall
outside the same-position comparison above. It needs a unique size and
fingerprint on each side followed by exact byte equality. Named linker
starts participate in the uniqueness check. Each row reports both virtual
addresses and the recovered body size.

The extra `function_match=identical-bytes` rows record names, addresses, and
size. The original added and removed rows are preserved. An exact byte
match is evidence for investigating a rename. Calling convention, relocations,
and external state still matter for behavioral equivalence.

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
`arm64-paths.macho`, keep the corresponding `-stripped.macho` variants,
and pass their directory to
`tests/macho_slice_cli_validation.py --range-fixtures DIRECTORY` with
the CLI and thin fixture directory described in the Mach-O guide.
