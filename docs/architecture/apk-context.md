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
Member bodies, ELF headers, binary XML and APK signatures remain
unverified at this stage. The reader performs inventory without extracting
members or modifying the APK.

On Windows, build and run the source-backed inventory smoke test:

```powershell
.\scripts\test-apk-inventory.ps1
.\out\tigrrev-apk.exe inspect work\app.apk
```

The optional CLI uses the existing sibling checkouts `tigr_zip`,
`tigr_deflate`, `tigr_checksums` and `tigr_bytesutil`. Pass `-ModuleRoot`
to the smoke script if they live under a different directory. The default
portable TigrRev CLI continues to build without these ZIP dependencies.
The optional inventory uses a release build. The current ZIP checkout
reports ownership diagnostics under DaoMai's strict mode.

## Dependency and runtime evidence

The next graph layer should give each node an APK identity, member path and
ABI where known. Add separate evidence for package membership, native ELF
dependencies, declared JNI methods, and observed JNI registration. Keep
unresolved graph edges visible when the corresponding file or runtime evidence
is absent. DEX declarations can refer to definitions in other files or in
the Android framework. [Android Developers](https://developer.android.com/studio/debug/apk-analyzer)

For an owned test app, capture the reference behavior on a compatible Android
device and record device model, OS build, app version, ABI, input and observed
effects. A pure native candidate can use the existing scalar ABI harness.
JNI and app-dependent behavior need the relevant app context in their replay.
Record external resources, device-specific inputs and server-dependent behavior
as limitations when that context has not been reproduced.
