---
name: semantic-ir
description: Represent instruction effects, value joins and uncertainty in TigrIL and analysis SSA.
---

Keep machine-level evidence traceable from SSA values to the bounded instruction range. Preserve widths, memory effects and unresolved dependencies. Resolve a join only when the incoming value is associated with the correct predecessor.

At an opaque call, capture operand values before applying ABI clobbers.
For the RISC-V scalar path, define the result in `a0` and invalidate the
other caller-saved integer registers. Track undefined inputs through
phis and scalar register operations before binding a call argument. The
[RV64 APK replay](../../docs/architecture/apk-context.md#verify-the-rv64-apk-fixture)
checks both the accepted scalar contract and rejection of arguments
that depend on a stale `a1`.
