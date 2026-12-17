---
name: binary-format
description: Establish executable format, machine, file bounds and virtual-address mappings before analyzing a binary.
---

Use the format loader and verify file-backed byte bounds separately from virtual ranges. Record the mapping used for each decoded window. Reject truncated or ambiguous mappings. Add malformed fixtures where a loader rule changes.

For Android inputs, start with the [APK inventory](../../docs/architecture/apk-context.md). A packaged library path establishes membership and a declared ABI. Record ELF and JNI evidence separately.

Use the DEX native inventory for class, method and prototype evidence. A declaration leaves the implementing library and runtime registration unresolved.
