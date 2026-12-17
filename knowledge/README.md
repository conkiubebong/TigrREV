# Semantic knowledge index

- [AArch64 signed comparison and return](verified-patterns/aarch64-cmp-signed.json) records three differential i64 cases on a source-backed CMP and B.LT fixture.
- [JNI registration and helper replay](../docs/architecture/apk-context.md#executable-jni-replay-fixture) records two overload registrations, six explicit ABI calls and a seeded 64-bit subtraction corpus on Linux OpenJDK and Android ART x86-64. The [APK trace join](../docs/architecture/apk-context.md#join-an-installed-replay-trace-to-the-apk-graph) binds runtime registrations to the installed APK's digest, DEX declarations and executable callback RVAs.
- [APK member reconstruction](../docs/architecture/apk-context.md#reconstruct-a-function-directly-from-an-apk) ties the reconstruction input to the exact ELF member digest and reuses the standalone native decompiler before rebuilding the reference fixture's helper.
- [JNI callback reconstruction](../docs/architecture/apk-context.md#reconstruct-a-callback-from-a-jni-registration-trace) uses an exact DEX descriptor and a trace-matched ELF entry. For stripped code, an inferred function end remains an explicit reconstruction warning.
- [x86-64 dword sign extension](#x86-64-dword-sign-extension) records the register and memory forms used by the stripped JNI fixture.

## x86-64 dword sign extension

`MOVSXD` uses the low 32 bits of the source and propagates bit 31 through the
upper destination bits. The standalone fixture reads the low dword of the
first SysV integer argument. The differential fixture checks the original
and reconstructed `.so` against a signed-32 reference on 30 boundary pairs
of upper and lower dwords and 1,024 full-width inputs from seed 12345.

```powershell
$work = 'work/x86-dword-sign-extension'
New-Item -ItemType Directory -Force $work | Out-Null
$wslRepo = (wsl.exe wslpath -a ($PWD.Path.Replace('\', '/'))).Trim()
wsl.exe gcc -shared -nostdlib -o "$wslRepo/$work/original.so" "$wslRepo/tests/fixtures/x86-dword-sign-extension.s"
.\out\tigrrev.exe decompile-name "$work/original.so" fixture_movsxd "$work/candidate.tg"
.\scripts\package-tigr-candidate.ps1 -CandidatePath "$work/candidate.tg" `
    -FunctionName fixture_movsxd -Arity 1 -ProjectDir "$work/project" -OutputPath "$work/rebuilt.so"
wsl.exe python3 "$wslRepo/tests/fixtures/x86-dword-sign-extension.py" "$wslRepo/$work/original.so" "$wslRepo/$work/rebuilt.so"
```

The memory form keeps the four-byte access and sign extension explicit.
A plain dword load zero-extends the register result, and a dword store
writes only the low 32 bits. Generated memory adapter functions remain
stubs. A function that also uses legacy dword aliases carries an
unresolved subregister warning.

See [the semantic research workflow](../docs/architecture/semantic-research.md) for adding and verifying records.
