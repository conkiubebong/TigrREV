# Call graph baseline

`engine/callgraph.tg` builds edges from lifted calls while preserving
uncertainty:

- direct `call`/`bl` edges retain their target address with high confidence
  when the target is inside an executable section; targets outside the image
  remain as `direct-outside` edges with unknown confidence;
- unresolved `blr`/indirect calls create an edge whose callee is `0` and
  whose kind is `indirect`;
- caller selection uses the nearest discovered function start at or before the
  call site within the same executable section, and respects a known function
  size;
- CLI and desktop output annotate resolved direct targets with their symbol
  name when the function table contains one, including bounded AArch64 and
  x86-64 PLT mappings;
- runtime call joins resolve a call-site inside a sized function to its owning
  static function while preserving unknown labels for unmapped code;
- when no discovered function contains the call site, `caller=0` represents an
  unknown caller rather than a fabricated function;
- duplicate edges are removed deterministically.
- x86-64 RIP-relative indirect calls resolve to `indirect-resolved` high-
  confidence edges when the slot address matches a named defined/import symbol;
  this covers evidence-backed IAT/GOT/PLT targets without guessing arbitrary
  pointers.
- A call through an ELF/PE import slot with symbol evidence is labeled
  `indirect-import`. The edge address is the slot address. PE ordinals use
  the label `DLL!#N`, and `symbols` reports the DLL for both named and ordinal
  imports. PE unwind starts help assign the call site to its local caller.
- A call through an exact relative-relocation slot is labeled
  `indirect-relocation` and targets the relocation addend. This is an internal
  image-relative edge with medium evidence, not a recovered source-level name.
- ARM64 register indirect calls can use a bounded backwards slice through
  `address.make`, register-immediate arithmetic, and a memory load. The
  slice is bounded by the current caller's instruction start; the resulting
  slot is resolved only when it matches a named defined/import symbol.

In a bounded, file-backed AArch64 window, the `analyze` command and the
desktop's selected-function call graph also report
`indirect-ssa-candidate` or `tail-indirect-ssa-candidate` at medium confidence.
The proof uses local SSA address arithmetic and stops at known function
starts inside a decoded block. Import-slot and relocation evidence take
precedence. The desktop labels these edges `SSA` and links targets with
a known executable function seed. For an unsized target, a file-backed
frame-record prologue can also open a read-only preview of at most
128 bytes. The preview stops at the next known start, checks that X29
points to the saved X29/X30 pair, and rejects starts inside a sized
function. The UI labels this path `preview=frame-prologue` and the Tigr
candidate remains incomplete with the extent unverified. The original
indirect instruction and call remain in the export.

- ELF RELA `.got`/`.rela.dyn` slots are also named as `import` symbols when
  the relocation's dynamic symbol is a function. A zero file entry remains a
  relocation-pending slot; runtime capture evidence is required for its actual
  pointer value.
- The dispatch evidence renderer reports `slot_symbol` separately from the
  runtime pointer. A named import identifies the call contract, but does not
  claim that the external library's runtime address is inside the analyzed
  image.
- AArch64 `R_AARCH64_RELATIVE` slots retain their ELF addend as an internal
  static target. The addend is evidence for the image-relative target, not a
  runtime pointer until the load bias/capture is observed.
- `br`/indirect tail-dispatch edges are retained as `tail-indirect` when the
  target is unknown, or `tail-indirect-relocation`/`tail-indirect-resolved`
  when the bounded slot slice has evidence. This keeps control-flow-flattened
  function relationships visible without turning every unresolved branch into
  a guessed function.

Vtable discovery and general pointer/data-flow based indirect-call recovery
remain later evidence passes.

### Verify an AArch64 call target with a trace

```text
tigrrev dispatch-trace IMAGE OFFSET COUNT ADDRESS TRACE MAPS MAPPED_PATH
```

Use the AArch64 ELF build that produced the trace and a maps listing from
the same process at capture time. `MAPPED_PATH` is the exact path in that
listing. `OFFSET`, `COUNT`, and `ADDRESS` are decimal values for the file
offset, instruction count, and ELF virtual address of the analysis window.
The window must be file-backed executable code and contain 1 to 4,096
instructions.

The command compares `ssa-computed-register` indirect calls with trace
records marked `kind=call confidence=observed`. It requires one executable
device/inode identity for the named path. A comparison uses the mapped
file offsets of the call site and target, and both must belong to the same
loaded instance. Targets outside that instance are reported as
`unmapped-target`. `match` confirms the recorded addresses at a site.
The call ABI and runtime effects require separate evidence.

Exit code `0` requires at least one SSA call candidate and a match at every
candidate site. Exit code `1` means no candidates or at least one
`not-observed`, `unmapped-target`, or `conflict` result. Exit code `2`
indicates an invalid window or mapping identity.

```powershell
.\tools\test-android-dispatch-trace.ps1 -DeviceSerial SERIAL
```

The device test builds a source-backed ARM64 PIE fixture with GNU binutils
under WSL and verifies the digest of the copy staged through ADB. The
fixture records the relocated caller and callee addresses and its own maps
listing. The test requires one match, then changes the target in a copy of
the trace and requires one conflict. Build and trace artifacts stay under
the ignored `work/` directory.

### PE ordinal import fixture

```bash
mkdir -p work/pe-ordinal-imports
x86_64-w64-mingw32-dlltool -m i386:x86-64 -d tests/fixtures/pe-ordinal-imports.def \
    -l work/pe-ordinal-imports/libfixture_peer.a
x86_64-w64-mingw32-as -o work/pe-ordinal-imports/fixture.o tests/fixtures/pe-ordinal-imports.S
x86_64-w64-mingw32-ld -e fixture_entry -o work/pe-ordinal-imports/fixture.exe \
    work/pe-ordinal-imports/fixture.o work/pe-ordinal-imports/libfixture_peer.a
x86_64-w64-mingw32-objdump -p -d work/pe-ordinal-imports/fixture.exe
tigrrev symbols work/pe-ordinal-imports/fixture.exe
tigrrev callgraph work/pe-ordinal-imports/fixture.exe
```

The ordinal call refers to `fixture_peer.dll!#5` through its IAT slot.
The named import has a separate slot. TigrRev can read the lookup table
without loading the external DLL or assigning a function signature.
[Microsoft PE import lookup tables](https://learn.microsoft.com/en-us/windows/win32/debug/pe-format#import-lookup-table)

### PE delay import fixture

TigrRev reads the delay import name table and associates each entry with its
file-backed IAT slot. PE32 and PE32+ support RVA-based descriptors. For the
legacy PE32 descriptor, TigrRev subtracts the preferred image base from the
descriptor pointers and named thunk addresses. A slot claimed more than once
across the import tables is left unresolved. The `symbols` command reports
`source=pe-delay-import`, and the call graph reports `indirect-import` with
the slot RVA. Values stored in the IAT may change at load time.
[Microsoft PE delay-load tables](https://learn.microsoft.com/en-us/windows/win32/debug/pe-format#delay-load-import-tables-image-only)

```bash
mkdir -p work/pe-delay-imports
x86_64-w64-mingw32-as -o work/pe-delay-imports/fixture.o tests/fixtures/pe-delay-imports.S
x86_64-w64-mingw32-ld -e fixture_entry -o work/pe-delay-imports/fixture-unpatched.exe \
    work/pe-delay-imports/fixture.o
daomai run tests/fixtures/pe-delay-directory.tg work/pe-delay-imports/fixture-unpatched.exe \
    work/pe-delay-imports/fixture.exe
x86_64-w64-mingw32-objdump -p -d work/pe-delay-imports/fixture.exe
tigrrev symbols work/pe-delay-imports/fixture.exe
tigrrev callgraph work/pe-delay-imports/fixture.exe
```

The fixture has `fixture_named` and `fixture_peer.dll!#5` at slot RVAs
`0x2060` and `0x2068`. Both cells contain the same placeholder address. The
two RIP-relative operands still resolve to different imports. Inspect this
fixture statically. Its placeholder terminates execution with `ud2`.
Run `llvm-readobj --coff-imports` on the fixture to inspect the two lookup
entries independently.

## CLI export

Use the bounded whole-file command to inspect relationships across executable
sections rather than only the currently selected function:

```text
tigrrev callgraph FILE [MAX_BYTES] [arm|thumb]
```

The default scan limit is 8 MiB and the accepted maximum is 64 MiB. The
loader still reads the input image to inspect its metadata; the limit bounds
the executable instruction scan and graph construction. Output includes
function seeds and edges with
`kind` and `confidence`; unresolved indirect calls are retained as
`callee=unknown`. The input file and any captured runtime data remain local
work products.

For large images, relocation parsing is lazy and is performed only when the
scanned instructions contain an indirect call or jump. The callgraph command
does not parse the complete unwind table; use `tigrrev unwind FILE` separately
when unwind-derived function seeds are required.

For ARM32, the command defaults to the A32 decoder. Pass `thumb` to select
the Thumb decoder for a Thumb region; a mixed ARM/Thumb image still needs
separate region analyses because the binary does not provide one universal
instruction mode.
