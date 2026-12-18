---
name: abi-validation
description: Check exported ABI signatures and runtime calls for source-backed reconstruction candidates.
---

Declare target, argument positions, widths and return contract before calling. Check symbols and run the supported ABI harness. If an argument or side effect falls outside the contract, record it as unresolved.

When linking a recovered leaf, require an exact executable ELF symbol
range and verify that the instruction encodings and register effects
fit the declared scalar ABI.
Run the caller and linked callee together through the
[APK fixture replay](../../docs/architecture/apk-context.md#declare-the-abi-of-a-direct-elf-call).
