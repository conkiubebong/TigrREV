# Android shared-library audit

Audit date: 2026-12-17

This document records verified facts from the local DaoMai 0.2.29 toolchain.
It does not claim that TigrRev can currently emit an Android `.so`.

## Verified local facts

The installed compiler is:

```text
C:\Users\Admin\AppData\Local\Programs\Tigr\SelfHost\daomai.exe
DaoMai 0.2.29
```

`daomai target list` reports `android-arm64` and `android-armv7` executable
targets. A normal executable build succeeds, for example:

```powershell
daomai build --release tests\arm64_test.tg --path . `
  --target=android-arm64 -o work\android-audit\arm64-test
```

The result is an ELF64 executable. This verifies target code generation only;
it is not evidence of Android shared-library support.

The same minimal library project used by the packaging workflow builds on
Linux:

```powershell
daomai build --manifest-path work\android-audit\tigr.toml `
  --lib=runtime_candidate --release --target=linux-x64 `
  -o work\android-audit\identity-linux.so
```

The Android library command fails before producing an artifact:

```powershell
daomai build --manifest-path work\android-audit\tigr.toml `
  --lib=runtime_candidate --release --target=android-arm64 `
  -o work\android-audit\identity-android.so
```

Observed diagnostic:

```text
daomai build: shared libraries are not supported for android-arm64
```

Therefore the current release gate must continue to describe Android outputs
as executables. `scripts\package-tigr-candidate.ps1` correctly defaults to
`linux-x64`, and `docs\repackaging.md` correctly documents the Android `.so`
limitation.

## TigrRev code and Tigr-anything findings

Relevant TigrRev files:

- `platform/android_memory.tg`: bionic `libc.so` bindings for bounded maps,
  `/proc/<pid>/mem`, and `process_vm_readv` reads.
- `platform/android_registers.tg` and `platform/android_trace.tg`: Android
  ptrace/register and trace support.
- `apps/cli/android_memory.tg`: Android executable CLI entry point.
- `scripts/test.ps1`: cross-compiles Android executable and compile-only tests.
- `scripts/package-tigr-candidate.ps1`: packages only the currently supported
  library target unless a future toolchain adds Android library output.
- `scripts/verify-shared-library-abi.ps1`: host-side `ET_DYN`, machine, export,
  hash and manifest verification for Linux artifacts and NDK-produced Android
  shims.
- `docs/repackaging.md`: ABI and equivalence limitations.

`E:\github\tigr-anything` contains adapters, modules, tests, examples, and
packaging material. It does not contain the DaoMai compiler/linker source or
an Android shared-library backend that can be ported into TigrRev. The current
Python bridge examples demonstrate `--lib` on supported desktop targets only.

## Practical NDK/Clang integration options

### Preferred short-term bridge

Keep Tigr responsible for analysis and Tigr-source reconstruction, and use a
small generated C ABI shim plus the Android NDK linker for the final `.so`.
This avoids pretending that DaoMai's current `--lib` backend can produce one.
The shim must declare the exact recovered ABI, JNI exports, and dependencies;
unknown pointer/structure semantics must remain an explicit blocker.

For a verified C ABI shim, TigrRev provides a bounded NDK wrapper:

```powershell
.\scripts\package-android-shim.ps1 `
  -SourcePath work\candidate-shim.c `
  -OutputPath work\android\arm64-v8a\libcandidate.so `
  -NdkRoot $env:ANDROID_NDK_HOME `
  -Abi arm64-v8a -Api 21
```

Use `-DryRun` to inspect the exact target triple and Clang command even before
the NDK is installed. The wrapper detects `linux-x86_64` automatically when
PowerShell is running inside WSL; on Windows it defaults to
`windows-x86_64`. For an unusual NDK layout or a WSL-mounted toolchain, pass
the executable explicitly with `-ClangPath` (this also avoids requiring
`ANDROID_NDK_HOME`):

```powershell
pwsh ./scripts/package-android-shim.ps1 `
  -SourcePath work/candidate-shim.c `
  -OutputPath work/android/arm64-v8a/libcandidate.so `
  -ClangPath /opt/android-sdk/ndk/27.2.12479018/toolchains/llvm/prebuilt/linux-x86_64/bin/clang `
  -Abi arm64-v8a -Api 21 -DryRun
```

When using `-NdkRoot` instead, `-NdkHostTag linux-x86_64` can be supplied
explicitly. A dry-run only prints the command and does not prove that the
executable exists; a real run reports the exact missing clang path and the
accepted override parameters. This
wrapper packages C ABI source only; it does not translate Tigr source and it
does not establish behavioral equivalence to the original library.

After a real NDK build, run the shared-library verifier with the matching
Android target. This checks the artifact's ELF type, machine and declared
exports on the host. It intentionally records `verification=static-host-only`;
an authorized device/emulator `dlopen` and call harness remains a separate
acceptance gate.

For arm64, the NDK's direct-Clang pattern is equivalent to:

```text
$NDK/toolchains/llvm/prebuilt/<host-tag>/bin/clang \
  --target=aarch64-linux-android21 -fPIC -shared \
  shim.c -o libcandidate.so
```

For armv7 use an API-qualified `armv7a-linux-androideabi<api>-clang` target.
The API level must be selected deliberately; `21` is only an example for
arm64, not a project-wide default.

### Medium-term Tigr backend

Add a distinct `--lib` Android emission mode rather than silently routing an
Android target through the executable path. The backend needs at least:

1. ELF `ET_DYN` output with Android-compatible AArch64/ARM relocations.
2. `PT_LOAD`, `PT_DYNAMIC`, `.dynsym`, `.dynstr`, `.rela.dyn`, `.rela.plt`,
   `DT_NEEDED`, and SONAME generation.
3. PIC code and a configurable Android API level/sysroot.
4. JNI/NDK library dependency declarations and an explicit NDK toolchain
   discovery/configuration contract.
5. An artifact test on a real Android emulator/device using `dlopen` and the
   exported ABI, not only an ELF header check.

The linker can initially be LLVM lld from the NDK. This should be a compiler
project change, not a TigrRev-only patch; the compiler source is not present
in this repository or in the checked-out `tigr-anything` tree.

### Long-term native implementation

Once the compiler exposes a target-independent object/link pipeline, add an
Android shared-library target to DaoMai and keep TigrRev's packaging helper as
the consumer. This is the cleanest route for native Tigr output, but it cannot
be implemented safely from the current TigrRev repository alone.

## Acceptance gates before claiming Android `.so` support

- `daomai build --lib ... --target=android-arm64` produces `ET_DYN`.
- `readelf -h -d -r` or an equivalent TigrRev inspection reports valid Android
  dynamic sections and relocations.
- `nm -D`/`readelf -Ws` shows the intended exports and no accidental private
  exports.
- `adb push` plus a small authorized `dlopen`/JNI harness loads the library on
  the target API level.
- Representative calls, errors, register/side-effect traces, and dependency
  behavior match the original under an authorized test harness.
- The original input, runtime dumps, generated `.so`, traces, and APK material
  remain under ignored local work paths and are never committed.

## References

- Android NDK: use Clang with other build systems:
  <https://developer.android.com/ndk/guides/other_build_systems>
- Android NDK C++/runtime selection:
  <https://developer.android.com/ndk/guides/cpp-support>
- Android CMake shared-library guidance:
  <https://developer.android.com/ndk/guides/cmake>
