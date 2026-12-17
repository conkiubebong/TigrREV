# Function discovery baseline

`engine/functions.tg` produces deterministic function seeds from evidence
already present in the loaded image and lifted IR:

- an entry point inside an executable section becomes `entry_<address>`;
- direct `call`/`bl` targets inside executable sections become `sub_<address>`;
- indirect calls, unresolved targets, and calls outside the decoded image are
  not turned into guessed functions;
- each seed retains a source and confidence value.

These are analysis seeds, not claims about the original source-level function
boundaries. Later passes can add symbol-table, unwind, export, prologue, and
recursive call-graph evidence without changing the semantic reconstruction
contract.

The CLI surface is:

```text
tigrrev analyze FILE OFFSET COUNT [ADDRESS]
```

The range is intentionally explicit in this first version: a seed is reported
only from the decoded window, so a partial analysis cannot silently imply
whole-file coverage.

The same command also prints direct and indirect call edges. An indirect edge
uses `callee=unknown` until register/data-flow or relocation evidence resolves
it.

For symbol evidence, use:

```text
tigrrev symbols FILE
```

`analyze` also prints inferred function ranges and their confidence. Symbol
sizes are exact evidence. A defined symbol overrides a lower-confidence
prologue/direct-call seed at the same address, preserving its name and known
size. Ranges derived from neighboring seeds or section ends are labeled medium
or low confidence.

DEX analysis uses the same explicit range contract but reports method seeds by
their file-relative `code_off`; it does not pretend that a DEX offset is a
native executable address.
