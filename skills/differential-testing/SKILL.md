---
name: differential-testing
description: Compare original and candidate behavior on declared inputs using replayable, source-backed fixtures.
---

Run both versions on the same inputs and compare the full-width outputs and any effects relevant to the claim. Include cases that distinguish common failure modes. Record the checked cases and delimit the untested input and environment domain.

For an Android ARM64 scalar candidate, the [device replay](../../docs/repackaging.md#compare-reconstructed-code-on-android-arm64)
compares an Android executable calling the original fixture's shared library
with a Tigr executable built from its exported functions. Include operands
that set bit 63 and produce arithmetic wraparound. Preserve the 64-bit
payload when decoding corpus records so the harness itself can handle
negative inputs.

For an SSA-computed AArch64 call, use [dispatch-trace](../../docs/callgraph.md#verify-an-aarch64-call-target-with-a-trace)
with observed addresses, maps from the capture, and the matching ELF build.
Check both a real observation and a deliberately changed target. Record
address agreement separately from ABI, return-value, and memory-effect
checks.

For trace comparisons under ASLR, record both bounds of each loaded image.
Test equal scalar returns whose values fall inside only one load range,
and different scalar returns that would look equal after base subtraction.
Compare captured register values as recorded unless the test has separate
evidence for pointer identity. The [trace tests](../../tests/trace_compare_test.tg)
cover these cases and distinguish an image offset from an equal absolute address.
