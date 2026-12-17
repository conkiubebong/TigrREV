---
name: binary-format
description: Establish executable format, machine, file bounds and virtual-address mappings before analyzing a binary.
---

Use the format loader and verify file-backed byte bounds separately from virtual ranges. Record the mapping used for each decoded window. Reject truncated or ambiguous mappings. Add malformed fixtures where a loader rule changes.
