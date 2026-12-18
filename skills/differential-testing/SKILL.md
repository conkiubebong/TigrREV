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
