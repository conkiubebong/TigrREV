# Semantic knowledge index

- [AArch64 signed comparison and return](verified-patterns/aarch64-cmp-signed.json) records three differential i64 cases on a source-backed CMP and B.LT fixture.
- [JNI registration and helper replay](../docs/architecture/apk-context.md#executable-jni-replay-fixture) records two overload registrations, six explicit ABI calls and a seeded 64-bit subtraction corpus on Linux OpenJDK and Android ART x86-64. The [APK trace join](../docs/architecture/apk-context.md#join-an-installed-replay-trace-to-the-apk-graph) binds runtime registrations to the installed APK's digest, DEX declarations and executable callback RVAs.

See [the semantic research workflow](../docs/architecture/semantic-research.md) for adding and verifying records.
