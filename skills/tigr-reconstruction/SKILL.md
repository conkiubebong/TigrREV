---
name: tigr-reconstruction
description: Export and build Tigr candidates while preserving argument positions, branch behavior and unresolved dependencies.
---

Generate source from explicit IR evidence. Preserve checked-versus-wrapping arithmetic behavior and the supported ABI. Build the candidate and record warnings. A successful build advances the candidate to runtime verification.

For x86-64 SysV scalar `LEA` into a dword register, render the base and
index from SSA and reduce the result modulo 2^32. Use the ABI order even
when only a later argument is live. Keep stack and RIP-relative addresses,
mixed subregister aliases, and stack arguments explicit as unresolved when
the required model is absent. For PE x86-64, use the Windows register order
with a bounded function and a declared scalar integer contract.
