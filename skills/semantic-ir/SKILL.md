---
name: semantic-ir
description: Represent instruction effects, value joins and uncertainty in TigrIL and analysis SSA.
---

Keep machine-level evidence traceable from SSA values to the bounded instruction range. Preserve widths, memory effects and unresolved dependencies. Resolve a join only when the incoming value is associated with the correct predecessor.
