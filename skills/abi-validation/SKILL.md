---
name: abi-validation
description: Check exported ABI signatures and runtime calls for source-backed reconstruction candidates.
---

Declare target, argument positions, widths and return contract before calling. Check symbols and run the supported ABI harness. If an argument or side effect falls outside the contract, record it as unresolved.

For ELF shared-library artifacts, check the class, byte order, machine,
load and dynamic segments, and the case-sensitive export names. Reject
`DF_1_PIE` even when the ELF type is `ET_DYN`. Use a device call to verify
Android loader behavior.

Use `compare-elf-exports` for missing and extra dynamic export names.
Use `compare-elf-linkage` separately for architecture, SONAME and dependency
order. Equal names alone provide no symbol-version or call-signature evidence.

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
