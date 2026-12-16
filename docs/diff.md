# TigrDiff baseline

`engine/diff.tg` provides a read-only, symbol-level comparison of two loaded
binaries. Defined named symbols are keyed by name; each result records the
address and size on both sides and one of `added`, `removed`, `changed`, or
`unchanged`. This is evidence about symbol metadata, not a claim that equal
symbol sizes imply equal machine code.

The CLI surface is:

```text
tigrrev diff LEFT RIGHT
```

Byte-level and function-body hashing can be added without changing the result
contract when relocation normalization and architecture-specific policies are
available.
