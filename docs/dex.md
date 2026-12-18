# DEX method analysis

`tigrrev symbols FILE` reads method definitions from `class_data_item`,
skipping the encoded static and instance fields. It preserves `code_off` as
the symbol address and reports the size of the `code_item` header plus its
instruction bytes. Native and abstract methods have no instruction body.
The loader checks method ownership, code alignment, and the declared data
section before reporting a body.

`tigrrev decompile FILE CODE_OFF` and the desktop Function Explorer decode
inside the selected method's `insns` range. The desktop also shows the
decoded assembly. Branch labels are emitted for decoded instruction
boundaries. An unresolved target or incomplete decode appears in the
pseudocode. Known opcodes without a renderer retain their encoded width and
appear as `op_N` records. Packed and sparse switches recover signed case
keys, byte-offset case destinations, and default fallthrough. A payload must
match the switch opcode and start at a decoded payload boundary in the same
method. A destination outside the decoded executable instructions stays
unresolved. The desktop previews up to 40 records, and pseudocode expands at
most 4,096 case entries per method. Array-data payloads consume their full
encoded extent. Array contents remain opaque.

For methods with exception metadata, pseudocode annotates the protected
half-open byte ranges, ordered typed catches, and catch-all destinations.
Handlers at decoded executable boundaries receive labels. The table parser
checks padding, non-overlapping ranges, exact handler-list offsets, type
indexes, and code-unit bounds. The next indexed method or mapped data
section limits handler reads, with the DEX data section end as the outer
bound. Malformed metadata produces a diagnostic while the instruction view
remains available. Parsing and display are each limited to 4,096 handler
entries per method. The output records edges as annotations and leaves
source-level `try`, `catch`, and `finally` reconstruction open.

`tigrrev disasm FILE OFFSET COUNT` starts at a byte offset. Use the
`code_off` plus 16 for the first instruction in a standard `code_item`.
This raw view uses the declared file size as its limit. Use `decompile` or
select a desktop method when the boundary should be the individual body.
See [Android's DEX format](https://source.android.com/docs/core/runtime/dex-format#code-item)
and [Dalvik opcode formats](https://source.android.com/docs/core/runtime/dalvik-bytecode).

## Control-flow graph

Run `tigrrev dex-cfg FILE CODE_OFF` with the decimal method offset from
`symbols`. The CLI reports basic blocks as half-open file byte ranges and
prints the destination and status of each branch, fallthrough, switch case,
default, and catch edge. Typed catches retain the DEX `type_ids` index.
The graph ends a protected block at each instruction that may throw and
reports its byte offset as `throw_site` on the catch edge. Integer division
and remainder with a register divisor can throw. An encoded nonzero
divisor, moves, and other nonthrowing arithmetic add no catch edges.
Invocations and unclassified opcodes retain conservative catch edges.
For `monitor-exit`, the try lookup uses the following PC while
`throw_site` still identifies the instruction itself. [Dalvik opcode semantics](https://source.android.com/docs/core/runtime/dalvik-bytecode)

Integer division and remainder attach `exception_type=Ljava/lang/ArithmeticException;`
to catch edges. For a valid DEX with resolved descriptors, the graph selects
the first compatible handler in table order, including a catch-all if needed.
Unreadable descriptors retain candidate edges. The graph models the arithmetic
exception on valid bytecode. It leaves class resolution failures and other
runtime exception types to later analysis. [ArithmeticException hierarchy](https://docs.oracle.com/en/java/javase/21/docs/api/java.base/java/lang/ArithmeticException.html)
Graph nodes cover decoded executable instructions. A missing target
remains an unresolved edge or, for a missing switch payload, a diagnostic.

The desktop CFG panel draws resolved adjacency for its decoded preview.
The CLI preserves separate edge labels even when several cases or catches
reach the same block.

For an APK, use the member-qualified `dex-symbols`, `dex-cfg`, and
`decompile-dex` commands from the [APK CLI](architecture/apk-context.md#analyze-a-dex-method-directly-from-an-apk).

## Call sites

`tigrrev dex-calls FILE CODE_OFF` reports the file offset, DEX method
index, opcode, and full owner, name, and prototype for each supported
invoke site. The desktop Call Graph uses the same evidence for its preview.
Static and direct calls can identify an exact local body by method ID and
compatible access flags. A native declaration is matched by its member-local
method ID and reported using the full identity available in JNI reports.
APK/JNI analysis can then relate the declaration to an implementation.
Virtual, interface and super
calls keep the symbolic reference with a runtime-dispatch status.

Reports start from one DEX member and cover up to 4,096 standard invoke
sites, including range forms. The [APK CLI](architecture/apk-context.md#analyze-a-dex-method-directly-from-an-apk)
can match unresolved static calls to package candidates in other DEX
members. Polymorphic invokes and dynamic call-site bootstraps remain open.
Unreadable identities and out-of-range method IDs remain explicit.

## Dalvik TigrIL and SSA

Run `tigrrev dex-ir FILE CODE_OFF` on a bounded method, or
`tigrrev-apk dex-ir APK MEMBER CODE_OFF` for a packaged DEX. TigrIL lines
carry file byte addresses and explicit 32-bit or 64-bit arithmetic
semantics. Dalvik wide values use adjacent SSA register words in
low-to-high order. Phi operands record which predecessor supplies each
word.

The pass supports 32-bit moves, constants, integer arithmetic with wrap
semantics, bitwise operations, masked shifts, comparisons, branches,
packed and sparse switches, and returns. The pass also handles `long`
moves, constants, add, subtract, multiply, bitwise operations, masked
shifts, signed comparison, conversions between `int` and `long`, and the
`int-to-byte`, `int-to-short`, and `int-to-char` operations.
Signed division and remainder carry truncation and zero-divisor effects
for both widths.
The synthetic `reg.input` record has size zero at `code_off`.
It defines the incoming words in register order so a back edge to the
first decoded instruction can merge with the actual entry path.

The limit is 256 registers and 4,096 code units. The pass excludes
unreachable blocks and payload records from SSA. Reachable opaque
operations, unresolved edges, unsupported exception regions and malformed switch
tables receive diagnostics. For supported same-class static calls,
`dex-ir` prints the target method ID, prototype, and its SSA argument and
result words. A resolved arithmetic handler adds a `control.dex_divisor_zero`
branch at the original instruction offset. Its zero edge reads the old
register state. The normal edge leads to a synthetic block that performs the
operation and defines the destination. The relocated operation retains its
file offset in the `dex_offset` effect. Handler joins therefore retain the
correct incoming words even when several operations share a handler.

## Export a scalar method to Tigr

```powershell
.\out\tigrrev.exe export-tigr work\classes.dex CODE_OFF work\scalar.tg
.\out\tigrrev-apk.exe export-dex-tigr work\app.apk classes2.dex CODE_OFF work\scalar-apk.tg
daomai build --strict work\scalar.tg -o work\scalar.exe
```

Export requires a defined static method whose exact DEX prototype uses
`byte`, `char`, `short`, `int`, or `long` arguments and return values. It validates the bounded
SSA body and rejects undefined values or operations outside the scalar
subset before writing the file. The exported function name combines
the sanitized class and method with the decimal `code_off`.

The exporter also bundles an acyclic chain of `invoke-static` and
`invoke-static/range` targets with supported integral arguments and returns.
Each target must have a bounded body in the same DEX member.
Arguments follow the encoded register-word order and each `long` uses an
adjacent pair. The result width must match `move-result` or
`move-result-wide` when the bytecode consumes it. For a call to another
class, the exporter checks method and class access and verifies that the
target and each in-member superclass through `java.lang.Object` have
no initializer, encoded static values or interfaces needing analysis.
The root method runs with its class assumed initialized. The bundle
limit is 64 methods and 16 levels including the root. Missing class
metadata, synchronized calls, recursion and non-scalar calls produce
diagnostics before a source file is written.
[DEX class definitions](https://source.android.com/docs/core/runtime/dex-format#class-def-item)
· [Java class initialization](https://docs.oracle.com/javase/specs/jls/se26/html/jls-12.html#jls-12.4.1)

The [class initialization fixture](../tests/fixtures/DalvikClassInitialization.java)
includes a cross-class scalar chain, a caught arithmetic exception across
a call, and targets with direct or inherited initialization and a monitor.
Compile it with `javac` and D8, then find `entry` and `caught` via
`tigrrev symbols classes.dex`. Export those offsets and replay the same
arguments against the fixture's Java entry point and generated Tigr.
The three `guarded` methods exercise rejection before source is written.

Generated Tigr uses signed 32-bit or 64-bit results inside the Tigr `int`
type and masks shift counts to five or six bits for the corresponding
operation. Narrow conversions and method boundaries use the low 8 bits
for `byte` and the low 16 bits for `short` or `char`. The result is signed
for `byte` and `short` and unsigned for `char`. Wide operations read both SSA words before splitting the
result, so overlapping register pairs preserve their original values.
Multi-block methods use a dispatcher.
Each edge copies its phi inputs through temporaries before updating
destination variables, including on loop back edges. Compile the result
with a caller to exercise the reconstructed function.

Switch dispatch compares the signed selector with the decoded case keys
and preserves the bytecode default destination. Keys that share a
destination share a predecessor at that block's phis.

Division rounds toward zero, and a nonzero remainder takes the dividend's
sign. For the minimum signed integer divided by `-1`, the quotient wraps
to the minimum and the remainder is zero. A zero divisor branches to a
resolved local arithmetic handler when available. An uncaught zero divisor
raises a Tigr `ZeroDivisionError`. A handler may discard its `move-exception`
value and continue with scalar instructions, or throw the captured value.
SSA must trace the `throw` operand directly to an arithmetic `move-exception`.
If the rethrow has a matching handler in the same method, `dex-ir` reports
`control.dex_rethrow_local` with its target. Source export transfers directly
to that handler using the register state at the `throw`. If the exception
leaves the method, export signals `ZeroDivisionError` for the bundled caller
or checked ABI. Managed object identity, stack traces and other uses of the
caught object remain outside the scalar model.
[Dalvik integer instructions](https://source.android.com/docs/core/runtime/dalvik-bytecode#mathematical-operation-details)

A protected same-class static call can transfer a callee's arithmetic
exception to the caller's handler. The scalar export validates the bundled
callee before writing source. It records `control.dex_try_call` at the
invoke and publishes a successful result through `reg.dex_call_result`
before the adjacent `move-result`. The exception edge skips both writes
and preserves the caller's pre-invoke register state. The general `dex-cfg`
view continues to show conservative exception edges for invokes, while
`dex-ir` reports the handler chosen under the scalar call model.

Use [Dalvik shared-library packaging](repackaging.md#package-a-reconstructed-dalvik-method)
to build the exported subset as a Linux x86-64 `.so` and call it through
the repository's checked integer ABI.

### Replay narrow integer methods against the JVM

```powershell
.\scripts\test-dex-narrow-scalars.ps1 -D8Jar 'C:\Android\build-tools\35.0.0\lib\d8.jar' -JdkBin 'C:\Java\jdk\bin' -RunLinuxTarget
```

This test assembles the Java fixture to DEX and compares the exported Tigr
with the JVM on boundary values and seeded inputs. It covers casts, typed
static calls, direct entry to narrow signatures, and the order of
register words for a mixed `long` and `int` signature.

## Compare with Android build tools

From the repository root with a JDK and Android build tools available:

```bash
mkdir -p work/dex-bounds
javac --release 8 -d work/dex-bounds tests/fixtures/DalvikBoundsFixture.java
d8 --min-api 23 --output work/dex-bounds work/dex-bounds/DalvikBoundsFixture.class
dexdump -d work/dex-bounds/classes.dex
./out/tigrrev-linux symbols work/dex-bounds/classes.dex
```

Compare the symbol addresses against the `code_off` headings in
`dexdump`. The fixture contains static and instance fields, direct methods,
and a public instance method. In `bounded`, compare the conditional branch
target and the five argument registers of `invoke-static` with the
pseudocode. The fifth register is encoded separately from the first four.

Pass the symbol offsets for `denseSwitch` and `sparseSwitch` to
`tigrrev decompile`. Compare the signed case keys and check that each
destination points to the assignment for its return value in the Java
fixture. In `dexdump`, payload and case displacements are measured in
16-bit code units from the corresponding switch instruction. TigrRev
prints absolute file byte offsets. For either switch, the default starts
six bytes after the switch opcode.

For `guardedDivide`, compare the protected ranges and handler destinations
with the `catches` block in `dexdump`. Convert a method-relative code-unit
offset to a file byte offset using `code_off + 16 + 2 * offset`. The fixture
has a typed `ArithmeticException` handler and a catch-all shared by two
protected ranges. The catch-all begins with `move-exception` and ends by
rethrowing the saved exception.

Use `dex-cfg` to check the same switch cases and catches as graph edges.
For `guardedDivide`, the block covering the division has a normal
fallthrough, a typed catch edge, and a catch-all edge. The block covering
the invocation in the typed handler can reach the catch-all. The division
reaches only the earlier matching typed handler. Match each `throw_site`
with the division or invocation offset shown by `dexdump`.

For `invokeShapes`, compare the two `adjust` overloads, virtual call to
`readInstance`, and native declaration for `nativeStep` against
`dexdump -d`. The two overloads have distinct prototypes and code offsets.

For `scalarJoin`, compare the signed branch, XOR, multiply, and loop
updates from `dexdump -d` with `dex-ir`. D8 places the merge at the loop
header. Its phis retain the values from both arms and the updated values
from the back edge.

Export `denseSwitch`, `sparseSwitch`, and `switchJoin` to check negative
case keys, default fallthrough, and the merged result when several
cases enter the same loop.

Export `scalarJoin`, `scalarBits`, and `scalarSwap` to check branching
and arithmetic, signed and unsigned shifts, and simultaneous loop
assignments. Use the Java fixture as the reference for the exported
functions. Export `scalarCalls` to replay those helpers and a
six-word `invoke-static/range` call as a single Tigr source file.

Export `wideMix`, `wideLoop`, `wideNarrow`, and `wideSelect` to check
64-bit overflow, signed and unsigned shifts, overlapping register pairs,
wide phis, and conversion to and from 32-bit values. Export `wideCallChain`
to replay their bundled calls and the mixed-width range invocation of
`wideRangeHelper`.

Export `divisionChain` and `divByNegativeSeven` to check register and
literal divisors, mixed operand signs, and the 32-bit and 64-bit
minimum-value cases. Compare a zero divisor with Java's
`ArithmeticException` through the checked library callback.

Export `caughtDivide` and `caughtWide` to check the scalar handler path.
Use a zero divisor at each possible throw site, two nonzero divisors, and
the minimum signed value. Compare the resulting integers with the original
Java methods. `caughtWide` uses one handler for both operations, so a zero
second divisor must preserve the successful first quotient before recovery.

Export `caughtWideCall` to exercise the same rules across a call boundary.
Replay the successful wide result and the recovered dividend from the zero
divisor path against Java.

Export `conditionalRethrow` and `catchRethrown` to replay three paths.
A nonzero divisor returns the quotient. A zero divisor with a nonnegative
dividend recovers in the inner handler. A negative dividend with a zero
divisor produces an uncaught arithmetic exception from `conditionalRethrow`
and an outer recovery value from `catchRethrown`.

Export `nestedRethrow` to replay the same three paths with both handlers in
one method. Inspect its `dex-ir` report to confirm the local rethrow targets
the second `move-exception`.
