# Cross-references

The desktop `Cross-references` panel is populated from the lifted TigrIL of
the selected function. It reports direct `call`, `jump`, and conditional
`branch` edges as `source -> target [kind]`.

Indirect calls and jumps are intentionally omitted from this panel until
register/data-flow or relocation evidence resolves their target. They remain
visible through the call graph or pseudocode warnings instead of being given
a fabricated address.
