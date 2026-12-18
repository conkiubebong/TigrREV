# TigrIL

TigrIL is the architecture-neutral machine-level IR between instruction
decoders and later CFG/SSA passes.

Each `IrInstruction` retains:

- source address and instruction size;
- normalized opcode;
- logical registers read and written;
- immediate and branch target when known;
- condition code for conditional branches;
- side effects such as memory read/write, call, branch, or return.

The lifting passes cover the current x86-64 baseline and the first AArch64
Android baseline. AArch64 stack-pair saves/restores, `ldr`/`str`, arithmetic,
branches, calls, returns, and page-address formation are normalized into the
same contract. AArch64 W-register aliases and logical shifts such as `lsr`
and `ror` are preserved as ordinary register/shift IR rather than discarded.
Logical immediate masks and register-offset byte/word loads are also lifted.
`cset`, flag-setting `subs`, and `madd/msub` retain explicit IR operations.
AArch64 `MRS` retains the register name, or the numeric register selector
for an encoding without a recognized name. TigrIL and SSA keep the
`system_register` effect with the destination and preserve an `XZR`
read as an operation with no destination. Exported Tigr reports the
runtime dependency and raises if the register read is reached without an
adapter. An unsupported `MSR NZCV` write also raises in exported Tigr.
[Arm MRS instruction reference](https://support.arm.com/documentation/ddi0602/2024-03/Base-Instructions/MRS--Move-System-Register-to-general-purpose-register-)

x86 `lea` frame operands are represented as address-making operations, keeping
address-taking distinct from loading the pointed-to value.
The x86-64 decoder also preserves register-to-register `mov`, `xor`, and
`cmp`, plus register-targeted indirect calls and jumps; the latter remain
explicit indirect control flow because no target is invented without data-flow
or relocation evidence.
Unknown
instructions remain explicit `unknown`, `data.byte`,
or `data.word` operations; the lifter does not invent semantics. Later
architecture decoders must produce the same IR contract, adding
architecture-specific effects only when the semantics are proven by the
decoder/reference tests.

CFG construction will use `control.*` operations and instruction addresses;
SSA will then version registers, stack slots, and memory regions while keeping
the original address as provenance for semantic reconstruction.

## Replay a captured TPIDR_EL0 input

```powershell
tigrrev decompile-name INPUT.so SYMBOL work/candidate.tg --replay-tpidr-el0
.\scripts\test-android-tpidr-replay.ps1 -DeviceSerial SERIAL
```

The opt-in export requires an exact file-backed, named AArch64 ELF leaf
with straight-line control flow and a single `MRS TPIDR_EL0` writing an
ordinary register. The last Tigr argument is the value observed in the
reference invocation. The replay signature is separate from the
original callable ABI. Normal exports retain the runtime-adapter warning.

The device test runs a source-backed ARM64 shared-library function and
passes its observed thread pointer and input word to the reconstructed
Tigr executable. Both produced the same bits on six cases, including
high-bit inputs. The observation file stays in the temporary directory
on the test device until cleanup. This verifies the replayed computation.
Live access to the original process's TLS and TLS memory effects require
separate evidence.
