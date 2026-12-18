# Control-flow graph

`engine/cfg.tg` builds a CFG from TigrIL and keeps the instruction addresses
in input order. The entry, direct branch targets, and verified switch
targets start blocks. The instruction after a branch or terminator can
start another block even when the terminator has no fall-through edge.

Each `BasicBlock` stores instruction addresses and the starting addresses of
successor and predecessor blocks. A conditional edge to a local target comes
before the fall-through edge. Switch edges follow the supplied case order,
keeping the first occurrence of each local target. Indirect jumps terminate
the block. Targets outside the decoded window stay in the TigrIL instruction
as unresolved control flow.

CFG construction indexes the first instruction and first block at each
address, then uses those indexes when connecting edges. This preserves the
earliest match for duplicate input addresses. [Unwind and function ranges](functions.md)
provide separate evidence about the bounds of a native function.

The [branch-chain fixture](../tests/fixtures/cfg-branch-chain-aarch64.s)
contains 511 conditional branches and fits in one 4,092-byte benchmark
window. Build it in WSL and use the symbol's decimal virtual address in the
[in-process benchmark](benchmarks.md#in-process-native-engine-timings).

```powershell
New-Item -ItemType Directory -Force work/cfg-index
wsl.exe -- aarch64-linux-gnu-as tests/fixtures/cfg-branch-chain-aarch64.s -o work/cfg-index/branch-chain.o
wsl.exe -- aarch64-linux-gnu-ld -e cfg_branch_chain work/cfg-index/branch-chain.o -o work/cfg-index/branch-chain.elf
.\out\tigrrev.exe symbols work/cfg-index/branch-chain.elf
.\scripts\benchmark.ps1 -InputPath work/cfg-index/branch-chain.elf `
  -FunctionAddress 4194480 -EngineByteCount 4092 -Iterations 20
```
