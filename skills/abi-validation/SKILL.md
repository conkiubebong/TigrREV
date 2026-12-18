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

For x86-64 PE scalar functions, get named bounds from valid PE runtime
function records where available. Seed `RCX`, `RDX`, `R8`, and `R9` in
Windows ABI order and preserve the earlier slots if only a late argument
is live. Compare against a native DLL made from the same fixture. Validate
a fifth argument as a separate unsupported stack case.
