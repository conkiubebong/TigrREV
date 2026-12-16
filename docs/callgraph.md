# Call graph baseline

`engine/callgraph.tg` builds edges from lifted calls while preserving
uncertainty:

- direct `call`/`bl` edges retain their target address with high confidence;
- `blr`/indirect calls create an edge whose callee is `0` and whose kind is
  `indirect`, rather than inventing a target;
- caller selection uses the nearest discovered function start at or before the
  call site;
- when no discovered function contains the call site, `caller=0` represents an
  unknown caller rather than a fabricated function;
- duplicate edges are removed deterministically.

Symbol resolution, vtable discovery, PLT/GOT relocation resolution, and
pointer/data-flow based indirect-call recovery remain later evidence passes.
