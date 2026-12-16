# ABI argument provenance

`engine/abi.tg` defines the non-controversial integer/pointer argument
register sets used by the entry SSA pass:

- SysV x86-64: `rdi`, `rsi`, `rdx`, `rcx`, `r8`, `r9`;
- AAPCS64: `x0` through `x7`.

When an entry-block instruction reads one of these registers before a local
write, SSA names it `arg_<register>`. This preserves calling-convention
evidence and gives pseudocode a stable generated parameter name. It does not
claim a source-level type or parameter name; annotations and debug metadata
can refine it later.
