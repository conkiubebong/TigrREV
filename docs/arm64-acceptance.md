# ARM64 acceptance fixture

The authorized Android shared-library fixture is used as a decoder and
semantic-lifting acceptance case:

```text
E:\REA_APP\workspace\comv\libnzxkjmfw.so
SHA-256: AD10EA46930FA48E19DCF55E90F4980B8DDB98EF2137B03FC72CA5B1CAE04541
```

The first sized symbol is `JNI_OnLoad`, address `1394216`, size `196`. The
independent reference command used during development is:

```text
aarch64-linux-gnu-objdump -d -j .text \
  --start-address=0x154628 --stop-address=0x1546ec \
  libnzxkjmfw.so
```

The TigrRev equivalent is:

```text
tigrrev decompile libnzxkjmfw.so 1394216
```

The acceptance check is intentionally semantic rather than text-identical:
the function must retain the observed `eor`, `and`, `neg`, shifted `add`,
stack memory operations, indirect call, comparison, and conditional branch.
Register names and formatting may differ from objdump, but an unsupported
instruction must not silently become a fabricated high-level operation.

The same 49-instruction window also passed the strict multi-architecture
acceptance validator on 2026-12-18. It matched GNU `objdump` boundaries,
mnemonics, and system-register operands for the SHA-256 recorded above.

## Native decoder build

The ARM64 decoder uses separate instruction-family functions to keep native
bootstrap stack frames within DaoMai 0.2.29 limits. The decoder reads each
word once, tries the families in the original match order, and emits
`word` if no family matches. The Windows CLI matched the output of commit
`6cd5132` line for line, including operands, on both the 49- and
937-instruction windows in this document and 33,376 generated words.

```powershell
.\scripts\test.ps1 -IncludeTargetSpecific -RunLinuxTarget
```

This gate builds the Android ARM64, Android ARMv7, and macOS ARM64
executables. It runs the ARM64 decoder fixtures on the Windows host and the
Linux runtime smoke tests under WSL.

## Obfuscated ARM64 fixture

The authorized `libmediapage.so` fixture provides a larger acceptance window
around its exported `JNI_OnLoad` symbol:

```text
E:\REA_APP\workspace\comx\libmediapage.so
SHA-256: BE7BF7F56309CF6109A6574C5E5FCDC60AC5FD141B0D79771715F83016F938AC
JNI_OnLoad: address/file offset 5932748 (0x5a86cc)
size: 3748 bytes / 937 ARM64 instructions
```

The independently reproducible command is:

```text
aarch64-linux-gnu-objdump -d -j .text \
  --start-address=0x5a86cc --stop-address=0x5a95a0 \
  libmediapage.so
```

On 2026-12-18, `scripts\analyze-external-fixture.ps1` ran TigrRev's bounded
decompilation and strict comparator against this complete symbol window. The
result was `instructions=937`, `boundaries and mnemonics: match`, and
`system-register operands: match`. The generated decompilation still reports
five conservative warnings (external runtime calls, memory effects, undefined
SSA input, condition evaluation, and unstructured control flow); decoder
agreement is not a claim
that the obfuscated function has been reconstructed to source-level semantic
equivalence.

The fixture also contains optimized 32-bit register sequences. Regression
coverage in `tests/arm64_real_fixture_test.tg` verifies `str w`, `ldr w`,
`add w`, `lsr w`, `mov w`, and W-register `stp/ldp` encodings observed in the
same `.so`. SIMD encodings that are not yet lifted remain explicit unknown
words rather than being assigned incorrect scalar semantics. Scalar logical
immediates, register-offset byte loads/stores, and `ror` aliases are also
covered by the fixture regression test. The same test covers conditional
`cset`, flag-setting `subs`, and `madd` so their data-flow effects are retained
in TigrIL. Byte/halfword operations and `ldrsw`, `ldrsb`, and `ldrsh` retain
their width and sign-extension effects through TigrIL into pseudocode. Common SIMD `qN`
loads/stores are retained as vector registers, and `xzr/wzr` operands are
normalized to the semantic zero value rather than a mutable register. The
fixture-derived scalar set also covers conditional select (`csel`/`csinc`
family), `mul`, `umulh`, and inverted logical operations such as `bics`; their
operands remain explicit in TigrIL and pseudocode. Bit-manipulation aliases
`extr`, `sxtw`, `ubfx`, `clz`, `rev`, and `cinc` are also covered by the
regression fixture. `tbz`/`tbnz` bit-test branches retain their tested
register, bit index, and target through CFG and pseudocode instead of falling
back to an unknown instruction. Carry arithmetic (`adc`/`adcs`/`sbc`/`sbcs`)
retains carry and flag effects, while `cmn` remains an additive comparison.
Signed bitfield aliases such as `asr` and `ubfiz` are preserved separately
from logical `lsr`/`ubfm` operations.
Signed extraction and insertion aliases (`sbfx`, `sxtb`, `sxth`, `bfxil`, and
`bfi`) retain sign extension or bit insertion semantics as appropriate.
Scalar `fmov` transfers between `xN` and `dN` retain their register classes
as opaque `float_bits_move` operations; floating-point/SIMD arithmetic remains
explicit future scope.
Logical-immediate masks use a signed-safe 64-bit path, so valid masks that
temporarily involve bit 63 do not crash the bounded decoder.
Q-register register-offset loads/stores and scalar-to-vector `dup` forms are
also retained as vector operations; lane arithmetic remains explicit future
scope.
Common Q-register lane moves and byte-wise vector `and`/`orr`/`eor`/`bsl`
operations are preserved as vector IR rather than being reduced to scalar
integer expressions.
Conditional compare immediate (`ccmp`/`ccmn`) retains its condition and
fallback NZCV value, and `msr nzcv, xN` remains an explicit flag write.
Unscaled Q-register loads/stores, Q-register pairs, and zero `movi` forms are
also retained; unsupported SIMD arithmetic remains explicit unknown words.
Two-lane vector `shl`/`add`/`sub` and Q-register lane extraction are retained
as vector operations with explicit lane provenance.
The fixture-derived vector set also includes 32-bit and lane `dup`, `uxtl`,
`cmlt`, and variable-shift `ushl`; conditional compare register forms retain
both source registers and fallback NZCV data.
Byte-vector `ext` and `umov` lane extraction are preserved as vector/lane
operations, including their byte offset and lane index.
AdvSIMD modified-immediate byte broadcasts (`movi vN.16b, #imm8`) decode the
architectural `abcdefgh` field directly and retain the broadcast value.
Variable register shifts (`lsl`, `lsr`, `asr`, and `ror`) preserve both source
registers through decoding, TigrIL, and pseudocode; this covers shift amounts
computed at runtime rather than encoded as immediates.
The fixture's single-table `tbl`, low-half `xtn`, and four-register interleaved
`ld4` forms are also retained as bounded vector operations; unsupported SIMD
forms remain explicit unknown words.
The common vector `ushr` immediate and `zip1` interleave forms are lifted with
their shift amount and both vector sources preserved.
Acquire/release byte atomics (`ldarb` and `stlrb`) preserve their memory
ordering in TigrIL and pseudocode instead of being treated as ordinary loads
and stores.
The word and doubleword `ldar`/`stlr` forms retain their transfer width and
ordering as well.
The scalar arithmetic aliases `smaddl`, `umull`, `udiv`, and `ngc`, together
with conditional `cneg`/`csetm`, are preserved with explicit operand flow.
Vector `bif` and modified-immediate `mvni` are also lifted; the decoder keeps
the overlapping `mvni`/`ushr` encoding classes ordered by their architectural
`immh` range so a right shift is not misclassified as an immediate mask.
Signed division (`sdiv`) and bit/byte-reversal aliases (`rbit`, `rev16`) now
retain their register width and semantic operation through TigrIL and
pseudocode.
The vector set now also retains high-half widening (`uxtl2`), 64-bit lane
reversal (`rev64`), high-half interleave (`zip2`), and pairwise addition
(`addp`) as explicit vector IR operations.
Single-lane `ld1` loads retain the vector lane, element width, and base
address as a bounded `vector.ld1_lane` operation; scalar vector loads are not
classified as lane loads.
The fixture's structure-transfer forms `ld2`, `st2`, post-indexed `ld2`, and
`ld1r` retain their vector lists, interleaving/replication semantics, memory
effect, and `#32` write-back in TigrIL and pseudocode.
Exclusive `ldxr`/`ldaxr` and `stxr`/`stlxr` primitives retain the exclusive
transaction, acquire/release ordering, transfer width, and store-status
register so lock-free Android code is not reduced to ordinary loads/stores.
Compare-and-swap (`casl`/`casal`) and acquire-release swap (`swpal`) retain
both memory effects and the observed-value destination register in the same
semantic model.
Scalar floating-point `fadd`, `fsub`, `fmul`, `fdiv`, `fcmp`, and `fcsel`
retain S/D register classes and comparison/select conditions; unsupported
floating instructions remain explicit unknown words.
Scalar conversions `ucvtf`, `scvtf`, and `fcvt`, plus `fmin`, `fmaxnm`, and
`fminnm`, now retain source/destination register classes and explicit
conversion or numeric-min/max semantics.
Float-to-integer conversions `fcvtzs` and `fcvtzu` preserve signedness,
source precision, and W/X destination width in the semantic lift.
The fixture's AdvSIMD arithmetic set also retains signed min/max, multiply-add,
unsigned widening add, shift-left-long, shift-right-accumulate, compare-against
zero, and add-across forms (`smin`, `smax`, `mla`, `uaddw`, `shll`, `usra`,
`cmge`, and `addv`) as explicit vector IR and pseudocode operations.
The next fixture-derived set retains scalar signed-long multiply (`smull`),
across-vector signed extrema (`smaxv`/`sminv`), and vector register compare
equal (`cmeq`) with their source/destination register classes.
The unscaled signed-halfword load `ldursh` is also decoded explicitly and
retains its 16-bit sign-extension effect instead of becoming an unknown word.
Scalar unscaled byte/halfword/word/doubleword transfers (`ldurb`, `ldurh`,
`ldursb`, `ldursh`, `ldursw`, `ldur`, `sturb`, `sturh`, and `stur`) preserve
their addressing form. Atomic `swpal` is excluded from that family and keeps
its atomic semantics.
Vector unscaled transfers retain the `ldur`/`stur` mnemonic as well, including
the 128-bit Q-register form.
The observed LSE atomic-add forms `ldadd` and `ldaddal` are lifted as atomic
read-modify-write operations with their respective ordering effects.
Register flag arithmetic (`adds`/`subs`) retains its NZCV-producing semantics;
logical-immediate `tst`, `lsl` bitfield aliases, `bti j`, and the `add ...,
sp, #0` to `mov ..., sp` alias are also covered.
