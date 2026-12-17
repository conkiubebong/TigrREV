# Function ranges

`engine/ranges.tg` turns function seeds into address ranges:

- a symbol with non-zero `st_size` gets a high-confidence exact end;
- a seed without size ends at the next discovered function start with medium
  confidence;
- the last seed in an executable section ends at that section boundary with
  low confidence;
- when decoded IR contains a bounded `control.return`, an unsized final range
  may be shortened to the end of its last observed return with medium
  confidence;
- seeds outside executable sections are discarded.

The range is an analysis boundary, not a claim that compiler-level function
boundaries survived optimization or stripping.
