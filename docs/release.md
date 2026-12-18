# Release target matrix

Run the release gate from the repository root:

```powershell
.\scripts\release-check.ps1
```

It runs the portable/target test gate, builds the native DaoMaiUI desktop
binary, and verifies the documented CLI outputs:

- Windows x64 CLI and desktop;
- Linux x64 CLI;
- Android ARM64 and ARMv7 CLI;
- macOS x64 and ARM64 CLI;
- WASM test and decompiler test entrypoints.

All outputs remain in ignored `out/`. The gate checks the format, machine,
bitness and native entry point of each artifact and records its byte count
and SHA-256 in `out/release-manifest.json`. The manifest captures the source
commit, whether the checkout was clean, and the DaoMai version. It also
records the Windows desktop startup check and separate CLI receipts under
`windows_runtime_receipts` and `posix_runtime_receipts`. Each portable test
stages the exact artifact under a Unicode path with spaces, runs it outside
the checkout with a system-only PATH, and checks version, self-inspection,
plugin output, and a rejected byte range. The receipts record the tested
artifact's SHA-256 and the host OS and architecture. The Windows receipt
identifies the CLI role because the same target also has a desktop artifact.

To verify the Windows CLI from an existing release directory, run:

```powershell
.\scripts\test-release-windows.ps1 -ArtifactDirectory out |
    ConvertTo-Json | Set-Content -Encoding UTF8 work/windows-x64-receipt.json
.\scripts\verify-release-runtime-receipt.ps1 -ManifestPath out/release-manifest.json `
    -ReceiptPath work/windows-x64-receipt.json
```

The Windows release gate checks the macOS load commands and recomputes every
SHA-256 page hash in the ad-hoc CodeDirectory of both Mach-O files. Each
artifact record includes `macho_code_directory` with the page size, slot
count and signed byte count. This check covers the embedded integrity
metadata emitted by DaoMai. Publisher identity, notarization and execution
on macOS require separate evidence.
[Apple XNU CodeDirectory format](https://github.com/apple-oss-distributions/xnu/blob/main/osfmk/kern/cs_blobs.h)

To gather runtime evidence, copy the artifact and
`scripts/test-release-posix.sh` to a matching macOS environment, then run
the appropriate command:

```sh
sh scripts/test-release-posix.sh out macos-arm64 > macos-arm64-receipt.json
sh scripts/test-release-posix.sh out macos-x64 > macos-x64-receipt.json
```

Back with the original build, verify each receipt against both the manifest
and the local artifact bytes. The command takes an existing manifest, so the
artifact can be verified after transfer without rebuilding.

```powershell
.\scripts\verify-release-runtime-receipt.ps1 -ManifestPath out/release-manifest.json -ReceiptPath work/macos-arm64-receipt.json
```

With `-AndroidDeviceSerial SERIAL`, the gate stages both Android CLI
artifacts on the specified ADB device. Each CLI runs from the staging
directory, verifies its version and ELF metadata, exercises the strings
plugin on a synthetic byte fixture, and rejects a range outside the fixture.
The gate verifies the staged SHA-256, removes the temporary files, and
records each result in `android_runtime_receipts`. A receipt includes the
tested ABI and Android API level. It omits the device serial.

The full gate requires a device supporting both `arm64-v8a` and
`armeabi-v7a`. To verify one ABI from an existing build, select it with
`-Target` and export the receipt using `-PassThru`:

```powershell
.\scripts\test-release-android.ps1 -DeviceSerial SERIAL -ArtifactDirectory out `
    -Target android-arm64 -PassThru |
    ConvertTo-Json | Set-Content -Encoding UTF8 work/android-arm64-receipt.json
.\scripts\verify-release-runtime-receipt.ps1 -ManifestPath out/release-manifest.json `
    -ReceiptPath work/android-arm64-receipt.json
```

Use `-Adb PATH` when the ADB executable is outside `PATH`. Without a device
serial the full gate records build and header verification for Android.
With `-RunWasmTarget`, Node.js runs the two compiled WASM test modules and
the manifest records the Node.js version. The check runs each module's
`_start` and requires its test completion line. Without this switch the WASM
entries have build and header verification.

`-SkipTests` rebuilds the same matrix and retains the runtime smoke checks.
It skips the full regression suite and records `full_test_suite=false`.
To inspect a copy of the matrix or recompute its digests, run
`.\scripts\verify-release-artifacts.ps1 -ArtifactDirectory PATH` and compare
the returned records with the manifest from the build. The verifier uses
the locally built CLI to read the copy as data. Both commands work locally
and create no Git tags or remote release.
