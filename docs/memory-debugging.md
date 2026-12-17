# TigrRev memory and register debugging

TigrRev will support explicit, authorized process inspection on Windows PC,
Linux PC, and Android. The operation is a debugger-style capability, not a
system-wide RAM scanner.

## Portable model

`engine/memory.tg` defines:

- `MemoryRange`: mapped address interval, permissions, file offset, device,
  inode, and path;
- `RegisterSnapshot`: architecture name plus named register values;
- `can_read`: verifies that a requested address range is fully inside a
  readable mapping before a backend syscall is attempted;
- `parse_maps`: bounded parser for Linux/Android `/proc/<pid>/maps` text.

Every read operation will require an explicit PID/process handle, address and
length. CLI numeric arguments accept decimal or `0x` hexadecimal notation.
Reads are bounded and must not cross an unreadable mapping. Errors such
as access denied, process exit, ptrace restrictions, or a non-debuggable Android
process remain explicit backend errors.

## Backends

### Windows PC

- enumerate/open only the requested PID;
- obtain mappings through the Windows virtual-memory query APIs;
- read bytes with `ReadProcessMemory`;
- obtain thread registers with `GetThreadContext` after an explicit suspended
  or debugger-attached context is available;
- request only `PROCESS_QUERY_INFORMATION | PROCESS_VM_READ` by default.

### Linux PC and Android

- read and parse `/proc/<pid>/maps`;
- use `process_vm_readv` when permitted, with a ptrace/read fallback where the
  target and policy allow it;
- obtain registers through an explicit ptrace attach/getregset session;
- use AArch64 register layouts for Android ARM64 and x86-64 layouts for PC;
- detach/close every session on success and failure.

Android additionally requires a debuggable application, matching UID or root,
or an authorized adb/debugger environment. TigrRev will not bypass SELinux,
ptrace policy, sandboxing, or application permissions.

## Verification plan

1. Test parsers with captured text and no live process.
2. Test Windows against a TigrRev-owned child process and known byte buffer.
3. Test Linux/Android against a debuggable fixture process with a known marker
   and register checkpoint.
4. Compare map ranges and register names/values with platform-native tools.
5. Record target, permissions, fixture hash and exact command for every claim.

The portable model, live byte readers, and platform-specific register readers
are kept separate so an unavailable privilege or target policy is reported as
an explicit backend error rather than being confused with an empty snapshot.

The three frontends share the bounded renderers in `engine/memory.tg` for read
status, bytes, register values, and map ranges. Output retains source
platform, PID/TID, address, requested length, transfer count, and native error
so failed or partial reads are never presented as successful snapshots.

The `regions PID` command also reports `alias=` records when a writable and an
executable mapping share a proven device/inode and overlapping file-offset
interval, or when one mapping is explicitly RWX. This is provenance evidence
for JIT/unpacking analysis; it does not authorize reading outside the selected
mapping.

The Windows byte-reader is now present in `platform/windows_memory.tg`. It is
explicitly PID-scoped, limits one read to 16 MiB, requests only query/read
access, checks the requested range with `VirtualQueryEx` for committed and
readable protection (rejecting `PAGE_NOACCESS`/`PAGE_GUARD`), closes its process
handle, and has a native self-buffer smoke test in
`tests/windows_memory_test.tg`. A Windows x86-64 `GetThreadContext` reader is
now present as well; it returns named
general-purpose registers and `rip`, and reports an explicit error when the
thread cannot be opened, suspended, or queried. Its invalid-thread smoke test
is `tests/windows_register_test.tg`. The Windows backend also exposes
`regions PID`, backed by bounded `VirtualQueryEx` enumeration. It reports only
committed regions and preserves readable/writable/executable protection flags,
so PC memory capture can use the same range guards as Linux and Android. The
enumerator never reads region bytes and stops on malformed/non-progressing
query results or its explicit range bound.

Windows `capture-code`, `code-digest`, and `watch-code` pass the live
`VirtualQueryEx` range list into the trace capture contract. A trace digest is
therefore accepted only when the requested bytes are inside a currently
committed readable/executable mapping; the CLI no longer substitutes the
requested interval as synthetic proof of executability.

The Linux reader is in `platform/linux_memory.tg` and first verifies that the
requested range is wholly contained in a readable `/proc/<pid>/maps` entry,
then uses one explicit `process_vm_readv` request. If that syscall is denied,
the backend retries the same bounded read through `/proc/<pid>/mem` after an
explicit seek; both paths remain PID-scoped and report partial reads. The
procfs path is also directly exercised by the Linux native smoke test. Procfs maps are read through
bounded native `open`/`read`/`close` calls because procfs does not expose a
regular file size; native `calloc`/`free` buffers are used for ELF FFI calls.
`platform/linux_registers.tg` attaches only to the
requested TID, waits for the stop, reads the x86-64 `user_regs_struct`, and
detaches on every path. `tests/linux_memory_test.tg` and the register compile
smoke are intended for `linux-x64` in WSL. The
`tests/linux_register_runtime_test.tg` gate creates a short-lived child,
attaches while it is sleeping, verifies the register snapshot, and waits for
cleanup. The Android ARM64 counterparts use
bionic `libc.so` with the same bounded procfs/native-allocation contract in
`platform/android_memory.tg` and
`platform/android_registers.tg`; the latter reads `NT_PRSTATUS` through
`PTRACE_GETREGSET`. Both require a debuggable or otherwise authorized target
process and must be verified on an Android target, not inferred from a Linux
host build.

The Android reader applies the same preflight map check before calling
`process_vm_readv`; if the syscall is unavailable or denied, it attempts the
same bounded `/proc/<pid>/mem` fallback. An unavailable map or denied fallback
remains an explicit read error. Android policy still controls whether either
authorized path is permitted.

The Android `/proc/<pid>/maps` reader uses a 4 MiB bounded buffer and fails
closed if the read reaches its limit. It never parses a silently truncated map
list, because a missing later executable mapping could otherwise turn a valid
RAM read into a false permission failure or unsafe provenance decision.

The target-specific CLI entry points expose the same read-only operations:
`apps/cli/windows_memory.tg` supports `read`, `capture`, `capture-code`,
`code-digest`, `watch-code`, and `regs`, while
`apps/cli/linux_memory.tg` and `apps/cli/android_memory.tg` support `read`,
`maps`, and `regs`. They also support `regions`, which only classifies
executable mappings from `/proc/<pid>/maps`; it does not read process bytes.
Anonymous, `memfd:` and deleted executable mappings are surfaced as candidates
for a later authorized runtime unpacking trace. Each command requires an
explicit PID/TID, address, and length where applicable; none performs a
system-wide memory scan.

The target-specific Linux gate was run successfully on 2026-12-18 with a
TigrRev-owned child process: memory read, register attach/getregset, and
single-step trace cleanup all passed. The trace fixture reported
`observed_calls=266` within the bounded `steps=500` limit. This is runtime
evidence for the Linux PC backend only; Android remains compile-gated until an
authorized debuggable device or emulator is available.

They additionally support `trace-regions PID OUTPUT [PATH]`. This writes a
local ignored metadata trace containing executable map regions and, when `PATH`
is provided, the proven file-backed image span. It does not claim that a region
executed and does not include memory bytes; a debugger or instrumentation
adapter must append call, return, and memory-effect events.

Linux x86-64 additionally supports `trace-calls TID OUTPUT MAX_STEPS`. It uses
an explicit ptrace attach, bounded single-step loop, TigrRev's x86-64 decoder,
and guaranteed detach to record only observed direct-call edges. Indirect calls,
unsupported instructions, permission failures, and step limits remain explicit
limitations; this is not a general-purpose tracer.

The Android ARM64 CLI exposes the same command through bionic and the AArch64
decoder. Its compile gate verifies the FFI/error path; execution still requires
an authorized debuggable Android process because host Linux cannot prove an
Android ptrace session.

Linux and Android native CLIs also support `code-digest PID ADDRESS LENGTH
OUTPUT [PATH]`; Windows uses the same command without the optional image path.
The adapter reads the bounded range, requires it to be readable and
executable, and writes only a digest event to the ignored trace output. This
is the preferred evidence path for runtime-decrypted code when retaining raw
RAM bytes is unnecessary.

For an explicitly authorized target, `capture PID ADDRESS LENGTH OUTPUT` adds
one bounded byte snapshot. The output must be under an ignored local-work path
or an explicitly external absolute path, and the complete mapped range is
validated before reading. A capture is evidence for a later decoder pass, not
proof that the region is safe or semantically equivalent to the original file.

For runtime-unpacked or JIT code, use the stricter `capture-code` form. Linux
and Android accept an optional trace and image path; Windows accepts the
optional trace and validates the range through `VirtualQueryEx`:

```text
tigrrev-memory-linux capture-code PID ADDRESS LENGTH RAW_OUTPUT [TRACE] [PATH]
tigrrev-memory-android capture-code PID ADDRESS LENGTH RAW_OUTPUT [TRACE] [PATH]
tigrrev-memory-windows capture-code PID ADDRESS LENGTH RAW_OUTPUT [TRACE]
```

It refuses ranges that are not simultaneously readable and executable. When
`TRACE` is supplied, it records the executable region and its digest while the
raw bytes remain only in `RAW_OUTPUT`; `PATH` optionally identifies the
file-backed image used for ASLR normalization. Feed the raw output to
`disasm-raw`, `analyze-raw`, or `decompile-raw` with the runtime base address.

For lazy code that changes after startup, `watch-code PID ADDRESS LENGTH
SAMPLES INTERVAL_US OUTPUT [PATH]` records a bounded sequence of code digests
from the same verified executable range. Windows uses the same form without
the optional image path. It reports digest changes without retaining sampled
bytes; use `capture-code` after a change to preserve a specific local snapshot
for decoding.

The core CLI can join such a capture with the original image and a saved maps
listing using `dispatch-runtime`. The join maps runtime pointers through the
captured address range and file-backed map offsets. It does not infer a target
when the pointer is outside the capture, the mapping is anonymous, or the
image section cannot be matched.

The DaoMaiUI workspace now exposes a `Memory / Registers` panel. It shows
verified file-backed image ranges immediately and explicitly reports when no
live process is attached; live reads remain delegated to the platform readers
above rather than being silently simulated by the UI.

The Windows desktop accepts explicit attach options when launched with a
binary path:

```text
tigrrev-desktop.exe app.dll --pid PID --tid TID --address ADDRESS --length N
```

`--pid` plus `--address/--length` performs one bounded read, while `--tid`
requests one named register snapshot. Permission, mapping, and API errors are
shown in the panel; the UI does not scan or write target memory.
Runtime memory-effect capture additionally requires readable mappings for
reads and writable mappings for writes, and never stores captured bytes in the
metadata trace.
