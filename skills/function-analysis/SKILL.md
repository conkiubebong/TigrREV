---
name: function-analysis
description: Recover function boundaries, CFGs and call relationships with explicit provenance.
---

Check symbols, unwind evidence and decoded control flow before choosing a bounded range. Distinguish CFG predecessors from call graph edges. Preserve unknown targets and verify that a structured transform accounts for all incoming edges.

Label AArch64 SSA-derived call targets as candidates and keep the original
indirect instruction. Respect known function boundaries and prefer a
resolved import or relocation. Use a known executable seed for normal
navigation. At an unsized target, offer a bounded prologue preview only
when the encoded frame record is consistent and the target is outside
sized functions. Keep the extent unverified and the candidate incomplete.

When indexing CFG construction, preserve the first instruction and block at
each address. Keep branches and switch edges in their original order. Verify
that repeated cases, equal destinations, and absent targets leave the
expected predecessor lists. [CFG fixture and benchmark](../../docs/cfg.md)

For an ELF without section headers, locate the unwind search table through
`PT_GNU_EH_FRAME` and require a matching file-backed `PT_LOAD` mapping.
Keep every encoded value within the header extent. Use the resulting
initial locations as start seeds, with an inferred end until other
evidence establishes it. Compare original and sectionless builds against
[the unwind fixture](../../docs/functions.md).

Use an FDE's PC extent only after the FDE starts at a complete record,
references a preceding CIE, matches the table's initial PC, and covers
file-backed executable bytes. Keep this extent as unwind coverage. Use
an exact symbol size where available, and preserve uncertainty about
function extent when exporting from an FDE-bounded preview.
For byte comparisons, report verified FDE spans as unwind coverage. Use
exact byte equality and unique candidates to match coverage at changed
addresses. Exclude overlapping spans on both sides of the overlap, including
all starts covered by an outer span. Preserve unavailable coverage separately
from changed bytes.

For x64 PE, anchor unwind coverage to the exception directory's
`RUNTIME_FUNCTION` records. Require a uniquely mapped span and bounded
unwind info. Label it `pe-pdata-range` and withhold chained entries.
For ARM64 PE, distinguish canonical packed data, bounded version-zero
`.xdata`, fragments and links. Require aligned code, enforce `.xdata`
scope bounds and withhold a span that crosses the next table start.
When reporting starts through the CLI or SDK, attach `coverage_end` only
when the unwind span has passed validation. Keep a verified start visible
when its FDE extent is unavailable. See the
[function-starts report](../../docs/functions.md#function-starts-report).

For Mach-O body comparisons, anchor an unsized symbol to an exact linker
start and require a closed, bounded decoded region with a reachable
return. Record the inferred byte extent separately from a declared
symbol size. Keep unresolved indirect flow out of byte-based function
matches.
For Mach-O compact unwind, keep a separate start source and confidence.
Filter zero encodings and continuation records. A linker can fold entries
across functions, so use decoded control flow or other evidence for ends.
For anonymous starts, a shared section-relative offset provides a
positional comparison only. Require a unique section name and a
validated `LC_FUNCTION_STARTS` or compact unwind start in both images.
Report the source from each image in the comparison.
To pair moved anonymous bodies, require unique fingerprints among
recovered Mach-O ranges on each side and verify exact bytes. Count
named ranges when checking uniqueness. A compact unwind table can omit
some starts, so qualify uniqueness by the recovered ranges.

For WebAssembly body diffs, count imported functions when locating each
module index. Compare locals and instructions together, and compare the
resolved signature separately. Matching indices support a positional
comparison. Table targets and imports still depend on module context.
For reordered WebAssembly modules, pair named function exports by their
exact UTF-8 identity after validating the export section. Retain each
module index and distinguish defined bodies from reexported imports.
Keep index-based body evidence available if the export parser fails.

For DEX method diffs, key bodies by the class descriptor, method name and
full prototype. Bound each body by the next known code or mapped item.
Compare instruction bytes and frame fields separately from the catch list.
Use relative targets and resolved catch descriptors for the latter.

For Dalvik, split blocks at protected-range boundaries, decoded handler
targets, and after each protected instruction that can throw. Record the
throwing instruction's byte offset on the catch edge. Retain conservative
edges for calls or unknown effects. For an exact arithmetic exception, honor
table order and stop after a resolved compatible handler. Keep earlier
candidates with unreadable descriptors. Use `tigrrev dex-cfg FILE CODE_OFF` and the [D8 fixture
workflow](../../docs/dex.md#compare-with-android-build-tools) to check branch,
switch, and catch destinations.

Key Dalvik invocation evidence by member and method ID. Preserve the full
prototype for overloads and JNI matching. Use `dex-calls` to distinguish
local static or direct definitions, native declarations, and symbolic
references whose dispatch needs runtime context.

For static invocations across DEX members, verify an exact owner, name and
prototype match. Carry the target member, digest and member-relative offset
as package evidence. Withhold unique candidates when the scanned DEX class
inventory is incomplete or the referenced owner is duplicated.
Across split APKs, validate the APK set first and carry the archive index
along with each DEX member. Root member names can repeat across archives.

Use `dex-call-dot` for a member-scoped diagram. Keep the static invoke
edge and the trace-backed JNI registration edge distinct, and verify the
APK digest before attaching callback observations.
