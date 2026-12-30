# Semantic knowledge index

- [AArch64 signed comparison and return](verified-patterns/aarch64-cmp-signed.json) records three differential i64 cases on a source-backed CMP and B.LT fixture.
- [AArch64 pair loads on Android](../docs/repackaging.md#compare-reconstructed-code-on-android-arm64) records 337 cases spanning stack-slot aliasing, wrapping subtraction and zero extension. The Android linker loads the reference ELF while a Tigr executable replays the exported functions.
- [JNI registration and helper replay](../docs/architecture/apk-context.md#executable-jni-replay-fixture) records two overload registrations, six explicit ABI calls and a seeded 64-bit subtraction corpus on Linux OpenJDK and Android ART x86-64. The [APK trace join](../docs/architecture/apk-context.md#join-an-installed-replay-trace-to-the-apk-graph) binds runtime registrations to the installed APK's digest, DEX declarations and executable callback RVAs.
- [APK member reconstruction](../docs/architecture/apk-context.md#reconstruct-a-function-directly-from-an-apk) ties the reconstruction input to the exact ELF member digest and reuses the standalone native decompiler before rebuilding the reference fixture's helper.
- [JNI callback reconstruction](../docs/architecture/apk-context.md#reconstruct-a-callback-from-a-jni-registration-trace) uses an exact DEX descriptor and a trace-matched ELF entry. For stripped code, an inferred function end remains an explicit reconstruction warning.
- [x86-64 dword sign extension](#x86-64-dword-sign-extension) records the register and memory forms used by the stripped JNI fixture.
- [x86-64 import thunks](#x86-64-import-thunks) records import-name recovery from the encoded GOT jump, including the sectionless JNI bridge case.
- [Declared APK import ABI](../docs/architecture/apk-context.md#declare-the-abi-of-an-imported-call) records the exact GOT slot, callee and register positions used by the JNI callback fixture, with a host-native adapter check over 1,073 pairs.
- [Installed callback replay](../docs/architecture/apk-context.md#run-both-reconstructed-callbacks-inside-an-installed-apk) verifies the reconstructed `int` and `long` callbacks through ART with a C JNI ABI adapter and evidence for each loaded Tigr library's path and hash.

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
.\tools\package-tigr-candidate.ps1 -CandidatePath "$work/candidate.tg" `
    -FunctionName fixture_movsxd -Arity 1 -ProjectDir "$work/project" -OutputPath "$work/rebuilt.so"
wsl.exe -- sh -c "daomai build $wslRepo/tests/fixtures/x86-dword-sign-extension.tg --path modules/tigr_process --path modules/tigr_posix -o /tmp/x86-dword-sign-extension && /tmp/x86-dword-sign-extension $wslRepo/$work/original.so $wslRepo/$work/rebuilt.so"
```

The memory form keeps the four-byte access and sign extension explicit.
A plain dword load zero-extends the register result, and a dword store
writes only the low 32 bits. Generated memory adapter functions remain
stubs. A function that also uses legacy dword aliases carries an
unresolved subregister warning.

## x86-64 import thunks

The x86-64 JNI bridge calls `jni_subtract` at thunk RVA `0xCE0`. The RIP-relative
jump there addresses GOT slot `0x4F18`, where the `JUMP_SLOT` relocation names
the symbol. That same link was recovered after removing section headers. The
emitter keeps the unknown prototype and preserves the ABI register values as
evidence for subsequent reconstruction.

GNU binutils can independently construct and inspect the CET variants:

```powershell
New-Item -ItemType Directory -Force work\x86-plt-cet | Out-Null
$wslRepo = (wsl.exe wslpath -a ($PWD.Path.Replace('\', '/'))).Trim()
wsl.exe as --64 -o "$wslRepo/work/x86-plt-cet/cet.o" "$wslRepo/tests/fixtures/x86-plt-cet.s"
wsl.exe ld -shared -z ibtplt -o "$wslRepo/work/x86-plt-cet/cet.so" "$wslRepo/work/x86-plt-cet/cet.o"
wsl.exe objdump -d -j .plt.sec -j .plt.got "$wslRepo/work/x86-plt-cet/cet.so"
.\out\tigrrev.exe symbols work\x86-plt-cet\cet.so
```

The fixture has one CET thunk backed by a `JUMP_SLOT` relocation and one
backed by `GLOB_DAT`. The test suite checks both a classic thunk and a
CET thunk, including reordered relocations, unsupported types and
conflicting names.

See [the semantic research workflow](../docs/architecture/semantic-research.md) for adding and verifying records.
