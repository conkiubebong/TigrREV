# String extraction

The CLI command is:

```text
tigrrev strings FILE [MIN_LENGTH]
```

`engine/strings.tg` scans bounded printable ASCII runs without interpreting
the bytes as instructions. When a run lies in a file-backed section, its
virtual address is reported using that section's file offset and address;
unmapped runs retain address `0`. The extractor caps results at 4096 entries
and accepts a minimum length from 1 through 256.

This is an analysis result, not a repository fixture. Keep output and input
binaries under the ignored local work paths described in
`docs/repository-hygiene.md`.
