# APK context for TigrStudio

An APK gives the analyzer package membership and surrounding components for
its native libraries. Android's APK Analyzer documents the ZIP container,
manifest, DEX and resource views. [Android Developers](https://developer.android.com/studio/debug/apk-analyzer)

## Current support

`tigrrev-apk inspect FILE.apk` opens the central directory through the
file-backed `tigr_zip` module and emits `TIGRSTUDIO_APK_INVENTORY/1`.
It requires one regular `AndroidManifest.xml` member, lists canonical
multidex and `lib/<abi>/<library>.so` members, and counts asset and
resource entries. The ABI in the output is a directory declaration.
Inventory reads names and central directory metadata without reading
member bodies.

`tigrrev-apk analyze FILE.apk` emits `TIGRSTUDIO_APK_GRAPH/1`. It reads
bounded manifest, DEX and ELF member bodies in memory. For a compiled
manifest with UTF-8 or UTF-16 string pools, it reports the package,
version name and code, major version code, compile SDK, and declared
min/target/max SDK when available. It reads printable ASCII metadata,
leaves references unresolved, and supplies no SDK defaults.
[AOSP binary resource structures](https://android.googlesource.com/platform/frameworks/base/+/master/libs/androidfw/include/androidfw/ResourceTypes.h)

DEX output reports header
status and native declarations from the class-data method lists, including
class descriptor, name, prototype, and static or instance dispatch. The
analysis recognizes `ACC_NATIVE` with no DEX code body and keeps malformed
and partial scans explicit. [AOSP DEX format](https://source.android.com/docs/core/runtime/dex-format?authuser=84)
ELF output reports the header class and machine, the ABI directory
match and `DT_NEEDED` dependency edges. The `elf_soname` record reports
each library's declared `DT_SONAME` separately from its member path.
A unique, same-ABI member path
matching a dependency basename is labeled `package_candidate`. Missing
or duplicated paths remain explicit. These edges describe package evidence,
while runtime resolution depends on the loader and its environment.
[ELF dynamic linking specification](https://gabi.xinuos.com/elf/09-dynamic.html)

### Native dependencies across split APKs

Pass a base APK first and list the splits to inspect. Both commands check
the package and version metadata and require unique split names. They
identify libraries by archive index and full member path, with a SHA-256
for each verified ELF member. [Android package-set parsing](https://android.googlesource.com/platform/frameworks/base/+/master/core/java/android/content/pm/parsing/ApkLiteParseUtils.java)

```powershell
.\out\tigrrev-apk.exe native-set work\base.apk work\split_config.arm64_v8a.apk
.\out\tigrrev-apk.exe native-set-dot work\base.apk work\split_config.arm64_v8a.apk |
    Set-Content -Encoding utf8 work\native-set.dot
```

Dependency candidates use the same ABI and `DT_NEEDED` basename. A unique
regular ELF with a matching ABI is a `package_candidate`. Duplicate member
paths are `ambiguous` and unreadable, skipped or incompatible targets
are `target_unverified`. Edges describe the APKs supplied on the command
line. Signing and loader namespace resolution require separate evidence.

The native-set scan supports up to 32 APKs, 256 member body reads,
32 MiB per library and 128 MiB combined compressed and uncompressed bytes.
It inventories canonical native paths before reporting edges, including
paths whose bodies exceed the analysis budget.
Run `scripts\test-apk-inventory.ps1 -RunNativeSet` for a source-backed
base and split replay.

Analysis attempts at most 64 bodies, with an 8 MiB limit for either
compressed or uncompressed size, a 1 MiB manifest limit, and a 32 MiB
combined budget. It reports
budget skips and unreadable bodies. Both commands leave the APK unchanged.

On Windows, build and run the source-backed inventory smoke test:

```powershell
.\scripts\test-apk-inventory.ps1
.\out\tigrrev-apk.exe inspect work\app.apk
.\out\tigrrev-apk.exe analyze work\app.apk
.\out\tigrrev.exe dex-native work\classes.dex
```

Add `-IncludeElfFixture` to the smoke test to assemble and link source-backed
AArch64 libraries in WSL. It checks the DEX header path, a same-ABI
candidate edge, an unresolved dependency and an ABI mismatch. The ordinary
smoke test also checks two overloaded DEX native declarations with distinct
prototypes.

Pass `-WslAapt /path/to/aapt -WslFramework /path/to/framework-res.apk`
to compare a separately packed APK against `aapt dump xmltree`. The
synthetic manifest fixture also checks both string-pool encodings,
truncated input, invalid indices and unresolved version resources.

### Analyze a DEX method directly from an APK

```powershell
.\out\tigrrev-apk.exe dex-symbols work\app.apk classes2.dex
.\out\tigrrev-apk.exe dex-cfg work\app.apk classes2.dex 400
.\out\tigrrev-apk.exe dex-calls work\app.apk classes2.dex 400
.\out\tigrrev-apk.exe dex-ir work\app.apk classes2.dex 400
.\out\tigrrev-apk.exe decompile-dex work\app.apk classes2.dex 400
.\out\tigrrev-apk.exe export-dex-tigr work\app.apk classes2.dex 400 work\scalar.tg
```

Choose the decimal `code_off` from `dex-symbols` for the same member.
The offset is relative to that DEX member. Each report records the full
member name and SHA-256 of its decompressed bytes. The commands require
one regular manifest and one unique regular entry at the requested
canonical `classes*.dex` path. The member is read into memory under the
8 MiB compressed and uncompressed size limits. CFG and pseudocode use the
same bounded method analyzers as standalone DEX. [DEX method analysis](../dex.md)

`export-dex-tigr` uses the same [static integer subset](../dex.md#export-a-scalar-method-to-tigr)
as standalone DEX export.

The call report keeps the full DEX method prototype. For a native
reference, use that identity with `analyze` or `analyze-runtime` to inspect
the evidence connecting the declaration to an ELF library.

For an unresolved `invoke-static`, the APK CLI checks canonical DEX
members for the referenced class and an exact static method body. A
unique match is reported as `apk_static_candidate` with the target member,
its SHA-256, and its own DEX-relative `code_off`. Duplicate definitions
produce `ambiguous_apk_definition`. Unreadable, duplicate-path, or skipped
DEX entries produce `apk_dex_index_incomplete` when they prevent a unique
match. This is package evidence. Runtime class loading and inherited
static resolution remain open. The scan uses the 8 MiB member limit, up
to 64 DEX entries including the source, and a combined 32 MiB budget for
compressed plus uncompressed bytes. The descriptor reader accepts ASCII
class descriptors within its token limit.

The source-backed fixtures `DalvikCrossMemberCaller.java` and
`DalvikCrossMemberTarget.java` can be compiled into separate DEX files
with D8. Package the caller as `classes.dex` and target as `classes2.dex`.
Compare both calls in `invokeOverloads` with `dexdump -d` and the target
member's `dex-symbols` report. The two overloads should select separate
target offsets.

### Find a DEX callee in a split APK

Use the same base-first APK list as `native-set`. The source APK index is
zero-based, so `0` selects the base and `1` selects the first split.

```powershell
.\out\tigrrev-apk.exe dex-set-calls 0 classes.dex 400 work\base.apk work\feature.apk
.\out\tigrrev-apk.exe dex-set-call-dot 0 classes.dex 400 work\base.apk work\feature.apk |
    Set-Content -Encoding utf8 work\split-calls.dot
```

The resolver uses the exact class, method and prototype for unresolved
`invoke-static` calls. A candidate carries its APK index, DEX member,
decompressed SHA-256 and member-relative `code_off`. DOT labels include
the APK index even when both members are named `classes.dex`.
Duplicate class definitions and incomplete scans keep the target unresolved.
The scan uses one shared budget of 64 DEX members, 8 MiB per member, and
32 MiB combined compressed plus uncompressed bytes. Run
`scripts\test-apk-inventory.ps1` for both directions between the base and
a feature split.

### Export a static DEX bundle from a split set

```powershell
.\out\tigrrev-apk.exe export-dex-set-tigr 0 classes.dex CODE_OFF work\bundle.tg work\base.apk work\feature.apk
```

This command packages the reachable, acyclic static calls in the
[scalar Tigr subset](../dex.md#export-a-scalar-method-to-tigr) into one
source file. It uses the same DEX member budget as the split call report.
Every body has an APK index, member name and decompressed SHA-256 in its
source comment. Generated function names include the bundle member
index so DEX-local offsets can repeat. The export report names the root
function and states its exact prototype.

Cross-APK calls require a public class and public method. Each target's
initialization must be proven free of executable initializers across its
verified superclass chain. Duplicate owners, incomplete DEX inventories,
unresolved calls and recursive bundles are rejected before source is
written. The generated source models calls under the supplied package
set and an already initialized root class.

The Java fixture in `tests/fixtures/dex-apk-set` builds one DEX per APK.
The inventory test compares the emitted Tigr with JVM results for a
three-APK call chain and an arithmetic exception caught across splits.
It also checks that missing call targets, executable class initializers
and recursive calls leave no Tigr output.

```powershell
.\scripts\test-apk-inventory.ps1 -D8Jar 'C:\Android\build-tools\35.0.0\lib\d8.jar' -JdkBin 'C:\Java\jdk\bin'
```

### Draw a method's outgoing calls

```powershell
.\out\tigrrev-apk.exe dex-call-dot work\app.apk classes2.dex 400 |
    Set-Content -Encoding utf8 work\method-calls.dot
dot -Tsvg work\method-calls.dot -o work\method-calls.svg
```

`dex-call-dot` emits a standalone Graphviz graph for one method, with edges
labelled by opcode and DEX file byte offset. Each target method includes
its full identity and its member-relative `code_off`. The DEX nodes record
member digests. The graph also shows native declarations, unresolved
dispatch, and incomplete analysis.

Pass a JNI registration trace as the final positional argument to connect
a reached native declaration to a recorded ELF callback. The trace must
match the APK digest. The join checks the exact owner, name and prototype,
the source DEX member, and a packaged ELF target with a verified
executable RVA. Conflicting verified registrations produce an unresolved
node. Call-site edges describe static bytecode, and JNI registration edges
describe the callback binding observed in the trace.

For a Linux x64 build, put the ZIP checkout's `tests/select_linux` directory
first in the DaoMai `--path` list, followed by TigrREV and the dependency
paths from `scripts/test-apk-inventory.ps1`. Build
`apps/cli/apk_inspect.tg` with `--release --target=linux`.

### Reconstruct a function directly from an APK

```powershell
.\out\tigrrev-apk.exe decompile-native work\app.apk lib/x86_64/libjni-logic.so jni_subtract work\jni-subtract.tg
```

The command selects one regular member by its full path, checks the ELF
shared-library type and ABI, and finds a defined function symbol at a
unique executable address. It passes the member bytes directly to the same
decompiler used for a standalone ELF. The command prints the member's
SHA-256, inferred function range and reconstruction warnings. The selected
member has an 8 MiB limit for both compressed and uncompressed size. Function
ranges above 16 KiB are rejected before reconstruction. The export requires
a named function and a `.tg` output under a work path or at an explicitly
selected absolute destination.

For a library with no usable function names, list the ELF unwind starts
and select a decimal address from the same member:

```powershell
.\out\tigrrev-apk.exe native-ranges work\app.apk lib/arm64-v8a/libnative.so
.\out\tigrrev-apk.exe decompile-native-rva work\app.apk lib/arm64-v8a/libnative.so 4096 work\native.tg
```

Use the actual address reported for the member. Address-based export
requires a symbol with a declared size or verified FDE coverage at that
address, a file-backed executable mapping, and a range of at most 16 KiB.
These two commands allow up to 32 MiB of compressed and uncompressed bytes
for the explicitly selected ELF member.
Interior addresses without their own range evidence are rejected. The
exported source records the member path, ABI, and SHA-256. FDE-bounded
output remains an incomplete reconstruction because an FDE may cover a
fragment. [ELF unwind ranges](../functions.md)

Run `scripts\test-apk-inventory.ps1 -RunNativeRanges` to compare a
sectionless AArch64 library inside an APK against GNU `readelf`, compile
the exported Tigr candidate, and verify the size limit and input digest.

## Static JNI candidates

For ABI-matching ELF members, `analyze` enumerates visible, defined JNI
function symbols from the dynamic symbol table. It uses `SHT_DYNSYM`
when available. With section headers removed, it uses file-backed
`PT_DYNAMIC` metadata and a bounded SysV or GNU hash table. The
`jni_exports` line records which source provided the names.
[SysV hash layout](https://gabi.xinuos.com/elf/08-dynamic.html#hash-table),
[GNU hash layout](https://blogs.oracle.com/solaris/gnu-hash-elf-sections)

The analyzer joins
ASCII-compatible DEX owner, method and parameter descriptors to the short
and long JNI spellings. Long names distinguish overloads using the parameter
descriptor. [JNI naming specification](https://docs.oracle.com/en/java/javase/25/docs/specs/jni/design.html#resolving-native-method-names)

An `edge=JNI_SYMBOL` with `status=package_candidate` identifies one
matching symbol in the examined libraries for an ABI. Short names shared
by overloads, multiple exporting libraries, and simultaneous short and
long matches report ambiguity. A `JNI_OnLoad` export is a separate
observation. Native loading order and `RegisterNatives` behavior remain
unverified. Non-ASCII DEX names and sectionless objects without a usable
dynamic hash table remain unresolved. The optional ELF smoke test uses
GNU objcopy to remove section headers and checks that both hash styles
preserve the JNI candidates.

The optional CLI uses the existing sibling checkouts `tigr_zip`,
`tigr_deflate`, `tigr_checksums`, `tigr_bytesutil` and `tigr_sha256`. Pass `-ModuleRoot`
to the smoke script if they live under a different directory. The default
portable TigrRev CLI continues to build without these ZIP dependencies.
The optional inventory uses a release build. The current ZIP checkout
reports ownership diagnostics under DaoMai's strict mode.

## Dependency and runtime evidence

Full binary XML and resource resolution and APK signature verification
remain open. DEX declarations describe interfaces. Keep declared JNI interfaces
separate from observed registration and unresolved graph edges visible
when the corresponding file or runtime evidence is absent.
DEX declarations can refer to definitions in other files or in
the Android framework. [Android Developers](https://developer.android.com/studio/debug/apk-analyzer)

For an owned test app, capture the reference behavior on a compatible Android
device and record device model, OS build, app version, ABI, input and observed
effects. A pure native candidate can use the existing scalar ABI harness.
JNI and app-dependent behavior need the relevant app context in their replay.
Record external resources, device-specific inputs and server-dependent behavior
as limitations when that context has not been reproduced.

## Executable JNI replay fixture

`scripts/test-jni-runtime-replay.ps1` uses OpenJDK 17 or newer and GCC in
x86-64 WSL. It compiles a source-backed native helper, reconstructs that
ELF symbol in Tigr, and runs the same Java program and JNI bridge with
each implementation. The bridge calls `RegisterNatives` for two overloads
and records the actual registration status. `dladdr` and SHA-256 check
which helper supplied the function. The gate compares the ordered
registration and call observations. [JNI registration contract](https://docs.oracle.com/en/java/javase/25/docs/specs/jni/functions.html#registernatives)

The evidence covers six explicit cases (including both signed overflow
directions) and separate 32-bit and 64-bit corpora checked against Java
subtraction. Each corpus combines 49 pairs from seven boundary values and
1,024 pseudorandom pairs from seed 12345. The x86-64 register SUB candidate uses
modular subtraction for the value result. Flags are outside this fixture.
The common bridge stays in C. Both traces and binaries remain in
`work/jni-runtime-replay/`.

### Android ART x86-64

Pass an explicit ADB serial for an x86-64 emulator or authorized device,
and supply the WSL paths for the Android NDK and D8:

```powershell
.\scripts\test-jni-runtime-replay.ps1 -AndroidSerial emulator-5582 `
    -WslNdkRoot /path/to/android-sdk/ndk/VERSION `
    -WslD8 /path/to/android-sdk/build-tools/VERSION/d8
```

D8 compiles the Java fixture to DEX. The NDK builds the reference helper and
the common JNI bridge against the Android ABI. The installed DaoMai emits a
sectionless `linux-x64` shared library for the dependency-free Tigr candidate.
Android 15 rejected that raw ELF because `e_shentsize` was zero. The Tigr
fixture packager adds the missing section metadata for this specific layout
and rejects libraries with dependencies or dynamic relocations. The gate
compares the input and output bytes and permits changes only to the ELF
section directory fields and newly appended bytes.

The gate passed on Android 15 (API 35), ART 2.1.0, emulator x86-64, with
NDK 30.0.16138531 and Build Tools 36.0.0. It runs the DEX with `dalvikvm64`
as the ADB shell user and checks that each library loaded from its expected
path and reported its expected SHA-256. The two registrations, six explicit
calls and 1,073 corpus pairs passed on both variants. The run records the
ABI, API, build fingerprint and ART version alongside the traces.

### Installed APK replay

Add `-WslAndroidJar /path/to/platforms/android-35/android.jar` to the Android
command to build two signed APKs from the same manifest template, DEX, and JNI bridge.
The gate exports the candidate directly from the signed reference APK with
`decompile-native` and packages the rebuilt helper into the second APK.
The installed gate uses the same Tigr modules as the APK CLI and accepts
`-ModuleRoot` when the dependency checkouts live outside the sibling directory.
The build uses `aapt2`, `zipalign` and `apksigner` from the Build Tools directory
that contains the supplied D8. It assigns each variant a unique package name,
signs with a per-run fixture key, installs it, runs instrumentation and
uninstalls it. The device must have Android user 0 unlocked. All generated
packages, keys and traces stay in `work/`.

The gate checks the instrumentation result and app UID, resolves the helper
path against the installed package directory, and compares its SHA-256 and
ordered JNI trace with the expected values. This runs the native dependency
through the installed application's Android linker and class loader. Both
variants passed on the API 35 x86-64 emulator with the same two registrations,
six explicit calls and 1,073 corpus pairs per overload. Running `tigrrev-apk analyze` on
each signed APK identified the two DEX native declarations, `JNI_OnLoad`, and
the `DT_NEEDED` edge from the bridge to its packaged helper. Instrumentation
confirmed both dynamic registrations. Activity lifecycle, ARM64, and general
Android `.so` emission remain separate verification targets.

### Join an installed replay trace to the APK graph

The installed replay writes `apk-jni.trace` beside each signed APK after the
app reports the same SHA-256 as the host file. Each observation comes from
a successful `RegisterNatives` call and records the method owner, name,
descriptor, callback's APK member and image-relative address from `dladdr`.

```powershell
.\out\tigrrev-apk.exe analyze-runtime work\RUN\rebuilt\fixture.apk work\RUN\rebuilt\apk-jni.trace
```

The importer checks the entire APK SHA-256 and joins each tuple to a unique
declaration across the scanned DEX members. `JNI_REGISTER` reports
`trace_matched` when the selected library matches its ABI directory and the
RVA lies in a file-backed executable `PT_LOAD` of a zero-based ELF image.
The output identifies the JNI bridge as the callback owner. The existing
`DT_NEEDED` edge identifies the bridge's dependency on the helper.

The ASCII format starts with `TIGRSTUDIO_APK_JNI_TRACE/1`, followed by the
lowercase APK SHA-256 and one `owner|name|descriptor|member|decimal RVA`
record per line. The reader accepts up to 128 records and 16 KiB. A matched
edge links evidence supplied by the trace producer to the inspected APK.
The hash checks artifact identity. Trust in the observed registration
depends on the trace producer.

### Reconstruct a callback from a JNI registration trace

```powershell
.\out\tigrrev-apk.exe decompile-jni work\RUN\rebuilt\fixture.apk `
    work\RUN\rebuilt\apk-jni.trace 'Lorg/tigrrev/jnifixture/Example;' subtract '(II)I' `
    work\jni-callback.tg
```

The command selects a callback by the exact DEX owner, method and
descriptor. It checks the APK SHA-256, a unique DEX declaration, the
member's declared ABI and the file-backed executable RVA. Repeated trace
rows for the same callback are accepted. Conflicting callbacks for the
same tuple prevent export. The APK and function budgets match
`decompile-native`, with a bounded scan of DEX declarations to establish
uniqueness.

The trace supplies the entry address. Function ranges use the available
symbol, unwind and decoding evidence. A later matched callback in the
same executable section bounds an otherwise unsized range. An export with an inferred end is
marked `complete=False` and includes a boundary warning. ABI adaptation
and unresolved operations also appear in the candidate warnings. The
installed replay strips local symbols from the JNI bridge and captures
both callback addresses from ART. It checks that callback export preserves
the inferred range warning. The separate sectionless AArch64 fixture
checks a scalar callback result with a host-native build.

For the x86-64 `subtract(II)I` bridge, the decoder recognizes the dword
spills, `MOVSXD` reloads and multi-byte alignment NOP. The Tigr candidate
uses four-byte memory adapter calls and preserves the sign extension to
64 bits. All 15 instruction boundaries and mnemonics in the callback
window matched GNU `objdump`. The callback still needs a memory adapter,
the external callee's ABI and implementation, and independent boundary validation.

On x86-64, TigrRev verifies the encoded GOT jump in an import thunk
against its ELF relocation. The `symbols` command prints `link_slot` for
the verified thunk, and generated source preserves the destination name
and ABI register values at the call site. The ELF relocation supplies
the symbol identity. Argument count remains unresolved without a known
prototype. In a sectionless ELF, decompilation checks direct-call targets
against relocations recovered from `PT_DYNAMIC`.

### Declare the ABI of a direct ELF call

`decompile-native` accepts `--call-abi CONTRACT` for packaged RV64 and
AArch64 ELF shared libraries.
Use the SHA-256 of the **ELF member bytes**, followed by one declaration
per direct callee. Each row gives the callee's decimal ELF virtual
address, defined function symbol, return register type, and argument
register types in ABI order. The supported contract covers an `i64`
result and up to eight `i64` argument registers. Use `-` for no arguments.

```text
TIGRSTUDIO_ELF_DIRECT_CALL_ABI/1
<elf-member-sha256>
4834|mix|i64|i64
```

```powershell
.\out\tigrrev-apk.exe decompile-native work\fixture.apk lib/riscv64/libcall-contract.so `
    sum_calls work\sum-calls.tg --call-abi work\rv64-call.abi
```

TigrRev checks the member digest, executable target, matching defined
symbol, decoded direct call and required SSA register values. When the
callee has an exact, file-backed symbol range of at most 128 bytes,
TigrRev can emit its body directly under the bound adapter name.
This path covers straight-line RV64 leaves that use register moves,
bitwise operations, addition or subtraction and finish with a scalar return.
Full-width arithmetic keeps the low 64 bits, and word arithmetic
sign-extends the low 32 bits. The inputs must come
from the declared arguments, the zero register or definitions in that
body. Unsupported callees retain an adapter stub and an explicit warning.
Other unresolved effects in the caller still keep the export incomplete.

AArch64 uses AAPCS64 registers `x0` through `x7`, with a scalar result in
`x0`. The call invalidates the other volatile integer registers, and
TigrRev treats the platform register `x18` as unavailable to the scalar
model after a call. Linking checks the encoding for register moves and
bitwise operations, NOP, or `RET x30`. Register logic supports LSL,
LSR, ASR and ROR, including inverted operands. W-register results
are zero-extended into the corresponding X register. Scalar
addition and subtraction cover immediate, shifted-register and
extended-register forms, including NEG for shifted registers. Extended
operands are sign- or zero-extended from 8, 16, 32 or 64 bits, then
shifted left by up to four bits within the operation width. Arithmetic
keeps the low 32 or 64 result bits without overflowing signed host
arithmetic. Flag-setting arithmetic remains outside the linked leaf model.
For a caller
with an exact ELF symbol range, TigrRev can omit the private AArch64
frame from the scalar reconstruction. It verifies matching pre-index
`STP x29, x30` and post-index `LDP x29, x30`, optionally with
`MOV x29, sp` at entry. The remaining instructions must use scalar
registers, call only linked register leaves, and return through
`x30`. A frame read, an unlinked call or a mismatched stack adjustment
keeps the frame warning. See the
[AAPCS64 general-purpose register rules](https://github.com/ARM-software/abi-aa/blob/main/aapcs64/aapcs64.rst#general-purpose-registers).

For RISC-V scalar calls, SSA evaluates the arguments before the call,
records its scalar result in `a0` and invalidates the other caller-saved
integer registers. A call argument is unresolved when a register
operation or a phi depends on an undefined input. In the loop fixture,
a declaration that also requires `a1` fails because the previous
iteration's call can overwrite it. A separate fixture copies the stale
`a1` through `t0` and adds to it before putting the result in `a0`.
The second call fails ABI binding even though `a0` has a new SSA name.
See the [RISC-V integer register convention](https://riscv-non-isa.github.io/riscv-elf-psabi-doc/#_integer_register_convention).

The APK inventory gate can build the Clang fixture with
`scripts\test-apk-inventory.ps1 -WslRv64Clang PATH`. It checks that
`sum_calls` passes its loaded `a0` value to the declared `mix` target,
builds the generated source, and rejects a wrong hash, address or name.

The ARM64 replay needs GNU AArch64 Binutils, `qemu-aarch64` and Python
in WSL, plus the DaoMai Linux x86-64 target.

```powershell
.\scripts\test-apk-inventory.ps1 -RunArm64DirectCalls
```

The gate verifies matching caller and leaf encodings with GNU objdump.
It checks 78 scalar returns on QEMU and through the rebuilt Linux x86-64
shared libraries. The cases include 16-byte and 32-byte frame variants,
signed and unsigned comparison branches, a join fed by two branches,
and conditional selects in standalone functions and linked leaves.
It rejects
arguments from clobbered registers and verifies a signed extension used
as a call argument. It also checks warnings for a frame read, a mismatched
restore, use of SP as an arithmetic input and flag-setting leaves.

For an AArch64 comparison branch, TigrRev traces the predicate to a
`CMP` in the same basic block across instructions known to preserve
NZCV. It uses the values read by that `CMP`, including the encoded
shift or extension and the operand width. The supported CFGs are two
paths returning directly and simple diamonds with a common return.
A call or flag-setting instruction between the compare and branch
keeps the condition unresolved. See the
[Arm condition-code table](https://support.arm.com/documentation/dui0801/h/Condition-Codes/Condition-code-suffixes-and-related-flags).

AArch64 integer selects use the same local `CMP` evidence. TigrRev
emits explicit Tigr assignments for both outcomes of `CSEL`, `CSINC`,
`CSINV` and `CSNEG`, including the corresponding increment, invert,
negate, set and mask aliases. W-register writes zero-extend to X, and
increment or negation retains the low bits of the instruction width.
A select without a proven predicate keeps its warning and cannot
supply a verified scalar call argument.

### Verify the RV64 APK fixture

Supply the WSL paths of Clang with an RV64 target and GNU RV64 objdump.
WSL also needs Python 3 and `qemu-riscv64`, and the DaoMai toolchain needs
the Linux x86-64 target.

```powershell
.\scripts\test-apk-inventory.ps1 -WslRv64Clang /path/to/clang -WslRv64Objdump /path/to/riscv64-linux-gnu-objdump
```

The gate builds a reference executable from the fixture source and checks
both functions against the RV64 ELF member of the APK. The comparison allows
the direct call to the same named `mix` symbol to move during linking.
It runs the reference on QEMU and calls the rebuilt Tigr shared library on
Linux x86-64. The Tigr exporter links the `mix` body from the same ELF
member. The fixture adapter maps reads to a 32-word test buffer, removes
the verified private stack saves and restores, and rejects a changed
stack slot.

The gate compares the full signed 64-bit result for 256 base/count pairs
against the RV64 reference and a separate expected result. It also checks
that the ABI wrapper reports an out-of-bounds read and preserves the output
slot. These results cover the fixture and its sampled inputs. The gate
exercises the native function outside the Android and JNI runtime.

### Declare the ABI of an imported call

`decompile-jni` accepts `--abi CONTRACT` after the output path. The file's first
three lines identify the format, the APK's lowercase SHA-256, and the
callback's ELF member. Each remaining line gives a decimal GOT slot, the
relocated symbol name, the return type, and the argument types:

```text
TIGRSTUDIO_APK_CALL_ABI/1
<apk-sha256>
lib/x86_64/libjni-bridge.so
20248|jni_subtract|i64|i64,i64
```

The current contract supports x86-64 SysV calls with an `i64` result and up to
six `i64` arguments. Use `-` for zero arguments. TigrRev applies a row only
when a direct call in the callback reaches an import thunk whose verified
slot and symbol both match. A missing register value, conflicting row,
foreign APK or wrong member prevents export.

The emitter forwards the declared register values to a slot-specific
adapter such as `tigr_import_20248(rdi_v1, rsi_v1)`. The supplied ABI is an
assertion by the caller. The emitted adapter remains a stub and the candidate
keeps its runtime and boundary warnings. The installed replay declares the
fixture's two `jlong` arguments from its source, then runs the emitted int
callback with test-local stack and helper adapters in a host-native executable.
That additional gate checks 49 boundary pairs and 1,024 seeded full-width
inputs. The Android A/B replay separately checks the original and rebuilt
helper inside their signed APKs.

### Run both reconstructed callbacks inside an installed APK

The installed replay also builds a third APK. The fixture binder verifies
each emitted callback body before lowering the `(II)I` private dword spills
to invocation-local Tigr values. For `(JJ)J`, the emitted SSA already
forwards the full-width values. Both bodies call the reconstructed scalar
helper. The resulting `libjni-callback-int.so` and `libjni-callback-long.so`
use the same ELF section metadata packaging as the standalone Tigr helper.

The package retains a C adapter for the JNI integer widths and pointer
calling convention. During `JNI_OnLoad`, it loads both libraries from the
installed native library directory and resolves the corresponding exports,
`tigr_jni_callback_int` and `tigr_jni_callback_long`. The replay verifies
each library's resolved path and SHA-256, then checks the same corpus for
each overload across the three APKs. The binder accepts the private frames
and instruction sequences from this fixture and rejects unexpected changes.

### Export the package relationships as a diagram

`graph-dot` emits a Graphviz DOT graph on standard output. Pass the same
optional trace to include observed JNI registrations:

```powershell
$graph = & .\out\tigrrev-apk.exe graph-dot work\RUN\rebuilt\fixture.apk work\RUN\rebuilt\apk-jni.trace
if ($LASTEXITCODE -ne 0) { throw 'APK graph export failed' }
[IO.File]::WriteAllLines((Join-Path $PWD 'work/apk-jni.dot'), [string[]]$graph)
dot -Tsvg work\apk-jni.dot -o work\apk-jni.svg
```

The diagram follows DEX declarations to callbacks, their containing
libraries and `DT_NEEDED` dependencies. Dashed edges mark package candidates
or unresolved relationships, and a solid `JNI_REGISTER` edge marks a matched
trace observation. Library dependencies describe package relationships.
Individual native calls require call-site evidence. Omitting the trace
produces the static package and JNI symbol graph. The DOT export shares the
analyzer's member budgets and reports skipped or ambiguous entries.
