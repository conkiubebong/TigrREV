---
name: binary-format
description: Establish executable format, machine, file bounds and virtual-address mappings before analyzing a binary.
---

Use the format loader and verify file-backed byte bounds separately from virtual ranges. Record the mapping used for each decoded window. Reject truncated or ambiguous mappings. Add malformed fixtures where a loader rule changes.

Use the class-specific full record size to bound ELF section-header tables.
Keep `SHT_NOBITS` virtual coverage separate from stored bytes. If inspection
falls back to `PT_LOAD`, use the same provenance when reading symbols and
relocations so they cannot reopen the discarded section table.

For Mach-O universal analysis, validate the entire slice table, then use a
bounded view of the selected image for every analysis step. Keep file
offsets relative to that image and record the slice index, architecture and
container byte range alongside any exported evidence.

For a 64-bit Mach-O executable with `LC_UNIXTHREAD`, bound each thread-state
record by its load command and identify the general-purpose state by CPU
and flavor. Treat `rip` or `pc` as a virtual address and require a unique
file-backed code mapping. Validate malformed state sizes and competing
entry commands with the [loader tests](../../tests/binary_test.tg).

For stripped Mach-O exports, bound dyld's trie to a unique `__LINKEDIT`
mapping and verify each terminal's address relative to the image base.
Reject repeated or overlapping nodes and preserve nlist definitions when
both sources give a name. Re-exports and resolvers lack ordinary local
definition evidence. Check both load-command forms with the
[stripped dylib fixture](../../docs/macho.md#exported-names-in-stripped-images).

For a linked Mach-O with missing function starts, validate the compact
unwind index, sentinel and both page layouts before reporting a seed.
Resolve compressed encoding indices against the bounded shared or local
array and require each reported address to map to file-backed code.
Run the [stripped Mach-O fixture](../../docs/macho.md#compact-unwind-fallback).

For PE exports, check each name ordinal against the address table count.
Use the ordinal base plus the slot index for ordinal-only entries and
skip holes. Bound forwarder strings to the export directory and keep
them out of executable function selection.
[PE ordinal fixture](../../docs/functions.md#pe-exports-by-ordinal)

For PE imports, validate descriptor termination and pointer-width thunk
entries, including reserved ordinal bits. Bind each import to the DLL and
the file-backed IAT slot. Use the IAT as a lookup table only when the
original lookup table is absent and the descriptor is unbound.

For PE delay imports, use the separate name table. Normalize legacy PE32
absolute pointers using the preferred image base, including name thunk
addresses. Keep the IAT slot RVA for call graph edges. A slot claimed by
multiple entries has ambiguous provenance.
[PE delay import fixture](../../docs/callgraph.md#pe-delay-import-fixture)

For Android inputs, start with the [APK inventory](../../docs/architecture/apk-context.md). A packaged library path establishes membership and a declared ABI. Record ELF and JNI evidence separately.
For ELF dynamic names, follow `PT_DYNAMIC` to `DT_STRTAB` and bound all
`DT_SONAME` and `DT_NEEDED` strings with `DT_STRSZ` and the file-backed
load mapping. Keep the declared SONAME separate from the filename and
retain dependency order.
For a native export by address, select the unique library member, verify
its ELF ABI and range, and carry its decompressed digest into the source.
Treat FDE evidence as coverage even when it bounds the export.
For split APK dependency analysis, validate package/version and unique
split identities before joining same-ABI member paths. Preserve the
origin archive and keep duplicates or unverified targets unresolved.

Use the DEX native inventory for class, method and prototype evidence. A declaration leaves the implementing library and runtime registration unresolved.

When selecting a method in an APK, bind its `code_off` to the exact
`classes*.dex` member and its decompressed SHA-256. Use the [APK DEX
commands](../../docs/architecture/apk-context.md#analyze-a-dex-method-directly-from-an-apk)
to carry that provenance through CFG and pseudocode reports.

For Dalvik switches, resolve the payload and every case displacement from
the switch opcode in 16-bit units. Check the payload kind and require a
decoded executable boundary before emitting an edge. The [DEX fixture
workflow](../../docs/dex.md#compare-with-android-build-tools) uses D8,
`dexdump`, and the Java source to check the recovered edges.

For DEX exception tables, read protected regions and handler destinations
as code-unit offsets from `insns`. Resolve each `handler_off` from the start
of the encoded handler list and require the offset to identify a parsed
handler. Retain handler order and the catch-all flag as separate evidence.
