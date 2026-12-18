---
name: binary-format
description: Establish executable format, machine, file bounds and virtual-address mappings before analyzing a binary.
---

Use the format loader and verify file-backed byte bounds separately from virtual ranges. Record the mapping used for each decoded window. Reject truncated or ambiguous mappings. Add malformed fixtures where a loader rule changes.

For Android inputs, start with the [APK inventory](../../docs/architecture/apk-context.md). A packaged library path establishes membership and a declared ABI. Record ELF and JNI evidence separately.

Use the DEX native inventory for class, method and prototype evidence. A declaration leaves the implementing library and runtime registration unresolved.

For Dalvik switches, resolve the payload and every case displacement from
the switch opcode in 16-bit units. Check the payload kind and require a
decoded executable boundary before emitting an edge. The [DEX fixture
workflow](../../docs/dex.md#compare-with-android-build-tools) uses D8,
`dexdump`, and the Java source to check the recovered edges.

For DEX exception tables, read protected regions and handler destinations
as code-unit offsets from `insns`. Resolve each `handler_off` from the start
of the encoded handler list and require the offset to identify a parsed
handler. Retain handler order and the catch-all flag as separate evidence.
