# TigrDiff

`engine/diff.tg` compares defined named symbols and sections reported by the
loader. Stripped images can still produce section or ELF LOAD-region results.
Names with multiple candidates on either side are marked `ambiguous`. Each
unambiguous row retains its addresses, sizes, and fingerprints. The CLI also
reports `file_content=equal|different` for the complete files, including bytes
outside mapped sections.

The `change` and `section_change` fields report `added`, `removed`, `changed`,
`unchanged`, or `ambiguous`. A symbol's address, size, kind, and binding and a
section's address, mapped size, file-backed size, and flags can affect this
status. The accompanying `content` field describes the byte evidence.

| Content | Evidence |
| --- | --- |
| `equal` | Both complete file-backed ranges contain identical bytes. |
| `different` | Both ranges are available and their lengths or bytes differ. |
| `unavailable` | At least one side has no unique, nonempty file-backed range. |

A moved function can have `change=changed content=equal`. A zero-sized symbol
can have `change=unchanged content=unavailable`. The 32-bit fingerprints are
diagnostic. Matching fingerprints are followed by an exact byte comparison.
Symbol ranges must fit inside one virtual and file-backed mapping. Conflicting
file offsets for a matching range leave its content unavailable.

Comparison uses the stored bytes, so relocations can change content. Function
matching across renamed symbols and behavioral equivalence require additional
evidence.

The CLI surface is:

```text
tigrrev diff LEFT RIGHT
```

Run the source-backed regression cases with
`daomai run --strict --path . tests/diff_test.tg`. They cover equal fingerprints
with different bytes, moved sections, duplicate names, missing ranges, and
whole-file comparison.
