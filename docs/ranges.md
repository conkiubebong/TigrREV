# Function ranges

`engine/ranges.tg` turns function seeds into address ranges:

- a symbol with non-zero `st_size` gets a high-confidence exact end;
- a seed without size ends at the next discovered function start in the same
  executable section with medium confidence;
- the last seed in an executable section ends at that section boundary with
  low confidence;
- when decoded IR contains a bounded `control.return`, an unsized final range
  may be shortened to the end of its last observed return with medium
  confidence;
- seeds outside executable sections are discarded.

Each range also records `end_source`: `declared-size`, `next-seed`,
`section-end`, `decoded-return`, or `reachable-return`. Export indexes preserve this evidence as
`actual_end` and `end_source`; `declared_size` remains the original symbol
metadata and is not silently treated as proof of the recovered boundary.

For Mach-O linker starts, the next linker start in the same section provides
the bound even when analysis finds a heuristic seed between the two starts.
The analyzer follows decoded direct edges and fallthroughs to refine the
bound. `reachable-return` requires a closed set of decoded successors and at
least one reachable return. It can exclude trailing alignment padding while
keeping instructions from every reachable path. If a configured export
budget clips the range, the decompiler can report `analysis-limit`.

Unwind starts are normalized into ascending, duplicate-free order before sized
ranges are inferred. A symbol or unwind seed in another executable section is
never used as a boundary for the current section. The range is an analysis
boundary, not a claim that compiler-level function boundaries survived
optimization or stripping.
