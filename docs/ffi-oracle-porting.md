# Porting ctypes oracles to pure Tigr

TigrRev's differential oracles used to be Python (`ctypes` + `subprocess`). The
project rule is pure Tigr (`.tg`, run with `daomai`), no Python. This note is
the reusable recipe for replacing each Python oracle with a `.tg` one. The
authoritative FFI reference is Tigr's own [`docs/ffi.md`](../../Tigr/docs/ffi.md);
this page is the oracle-specific distillation.

## What the Python oracles did, and the Tigr equivalent

| Python | Purpose | Tigr replacement |
| --- | --- | --- |
| `ctypes.CDLL(path).fn` then `fn(args)` | load a `.so` by runtime path, call an exported function with a fixed signature | `dlopen`/`dlsym` via `@extern("C", dll="libdl.so.2")` + an `@extern("C", indirect=True)` call per signature |
| `struct.pack`/`unpack`/`iter_unpack` | read/write little-endian records | `bytearray`, `buf.read_u32_le(off)` / `buf.write_*`, `fs.read_bytes`/`fs.write_bytes` |
| `subprocess.run([...])` | run gcc/qemu/objdump/the tigrrev CLI | `tigr_process` (spawn + capture) |
| `re` | parse tool text output | `tigr_regex` |
| `random.Random(seed)` | spread of test inputs | any deterministic Tigr RNG — inputs are self-generated and the expected value is computed from the input by formula, so it need NOT reproduce Python's MT19937 |
| `argparse` | CLI args | `sys.argv` parsed by hand |

**FFI is native-only.** `@extern`/`mem`/`indirect` do **not** run under the
interpreter (`daomai run` on Windows). Run a ported oracle with the native
build: on Linux x64 (incl. WSL) `daomai run` is native enough for `mem`, but a
`@extern` call needs `daomai build` to a native binary, then execute it. Build
the oracle once (`daomai build oracle.tg -o oracle`) and run that.

**`sys.argv` in a native build excludes the program name** (unlike `daomai run`
and Python). `./oracle A B` gives `len(sys.argv) == 2`, `sys.argv[0] == "A"`.
Because FFI forces a native build, write the oracle to that convention: check
`len(sys.argv) == <arg count>` and read from `sys.argv[0]`. This bit the first
port; see `tests/fixtures/x86-dword-sign-extension.tg`.

**Integer overflow traps.** Tigr `int` is 64-bit signed and `+`/`*`/`<<` trap on
overflow (no wraparound). Do **not** build a 64-bit value as `(upper << 32) |
lower` when it can exceed 2**63-1. Assemble it in a byte buffer instead:
`buf.write_u32_le(0, lower); buf.write_u32_le(4, upper); bits = buf.read_i64_le(0)`
— the exact bit pattern, negative when the top bit is set, with no trap.

**Proven.** `tests/fixtures/x86-dword-sign-extension.tg` is the first validated
port: it builds, accepts a correct sign-extending `.so`, and rejects a
zero-extending one, matching the Python oracle's output and exit codes on both.

## The runtime-FFI pattern (replaces `ctypes.CDLL`)

```python
import sys

# From libdl on Linux (glibc folds dl* into libc on newer systems; libdl.so.2
# still resolves). On Windows use LoadLibraryA/GetProcAddress from kernel32.
@extern("C", dll="libdl.so.2", name="dlopen")
def dlopen(path: list[u8], flags: i32) -> int:
    pass

@extern("C", dll="libdl.so.2", name="dlsym")
def dlsym(handle: int, symbol: list[u8]) -> int:
    pass

# One indirect declaration per C signature the oracle calls. The first param is
# always the code address (an int) and is NOT passed to C.
@extern("C", indirect=True)
def call_i64_i64(code: int, a: i64) -> i64:   # long long f(long long)
    pass

def load(path: str, symbol: str) -> int:
    handle: int = dlopen(path.encode_utf8z(), i32(2))   # RTLD_NOW = 2
    if handle == 0:
        raise SystemExit("dlopen failed: " + path)
    addr: int = dlsym(handle, symbol.encode_utf8z())
    if addr == 0:
        raise SystemExit("dlsym failed: " + symbol)
    return addr

# Two libraries exporting the same symbol: just two handles, two addresses.
orig: int = load(sys.argv[1], "fixture_movsxd")
rebuilt: int = load(sys.argv[2], "fixture_movsxd")
# result = call_i64_i64(orig, bits)
```

Signature → indirect declaration mapping follows `docs/ffi.md`'s type table:
C `long long`/`int64_t` → `i64`, C `int`/`int32_t` → `i32`, pointer → `int`,
`double` is not callable through FFI (use result files for float cases).

## Running a program (replaces `subprocess`): `tigr_process`

Proven (a native build piped stdin and captured stdout correctly in WSL):

```python
from proc_command import ProcCommand, ProcResult
from proc_linux import proc_run          # proc_windows on Windows

# qemu-aarch64 ORIGINAL, feeding packed input bytes on stdin, reading stdout
payload: list[u8] = bytearray(0)         # fill with write_*_le, or build then pass
r: ProcResult = proc_run(ProcCommand("qemu-aarch64").arg(original_path)
                         .input(payload).timeout(60000))
if not r.success():
    print("qemu failed: " + r.status_text()); sys.exit(1)
out: list[int] = r.stdout                # captured bytes; parse with read_*_le
```

Build with the module paths (installed under `modules/`):
`daomai build oracle.tg --path modules/tigr_process --path modules/tigr_posix -o out`
(`proc_linux` needs `tigr_posix`). `ProcCommand.input_text(s)` pipes a string;
`ProcResult.out_text()` decodes stdout. Smoke reference: `work/smoke/proc_smoke.tg`
pattern verified 2026-12-31.

The arm64/riscv `verify-*` oracles use this to run the fixture **under qemu**
(ground truth), compare to a pure-Tigr formula, and optionally FFI-call a
host-x86 candidate `.so` (the `--candidate-dir` path, loaded with dlopen as
above). The fixture's arm64/riscv original binary is built with the cross
compilers (`aarch64-linux-gnu-gcc`, `riscv64-linux-gnu-gcc`) from its source.

## Reading a qemu/compiler result file

```python
import fs

data: list[u8] = fs.read_bytes(sys.argv[2])
# records of "<IIq" = u32 left, u32 right, i64 expected  (12 bytes? no: 4+4+8=16)
stride: int = 16
count: int = len(data) // stride
i: int = 0
while i < count:
    left: int = data.read_u32_le(i * stride)
    right: int = data.read_u32_le(i * stride + 4)
    expected: int = data.read_i64_le(i * stride + 8)
    i += 1
```

## Validating a port (differential, the allowed Python exception)

A ported oracle must be proven, not trusted. The only sanctioned Python use is
running the original `.py` as a golden reference (CLAUDE.md exception). For each
port:

1. Run the original: `wsl python3 tests/fixtures/<name>.py <args>` → golden output.
2. Build + run the port: `wsl daomai build <name>.tg -o /tmp/<name> && /tmp/<name> <args>` → port output.
3. They must agree: same "ok ..." line on a good candidate, same rejection
   (message + exit) on a known-bad candidate. Feed both a good and a
   deliberately-wrong `.so` so the port is shown to reject, not only accept.

## Toolchain (WSL, checked 2026-12-31)

Present: `gcc`, `aarch64-linux-gnu-gcc`/`-as`, `riscv64-linux-gnu-gcc`/`-as`,
`ld`, `qemu-aarch64`, `qemu-riscv64`, `objdump`, `python3`,
`daomai` (`/usr/local/bin/daomai`). The arm64/riscv cross compilers were
installed 2026-12-31 (`sudo apt-get install -y gcc-aarch64-linux-gnu
gcc-riscv64-linux-gnu`), so building fixture ELFs under qemu works.

## Lessons from porting all 18 oracles (2026-12-31)

All 18 Python oracles were ported to `.tg` and differentially validated
(good accept + bad reject) against the originals. Gotchas found in practice:

- **FFI + `tigr_process` clash on `dlsym`.** `proc_linux` pulls `tigr_posix`,
  which already declares `@extern(... name="dlsym")`. Declaring your own
  `dlsym`/`dlopen` extern then fails to build: `conflicting @extern signature
  for dlsym`. **Reuse `tigr_posix`'s** dlopen/dlsym (e.g. via `posix_cstr` +
  the module's `c_dlopen`/`c_dlsym`) instead of redeclaring. The riscv ports do
  this and keep the candidate/indirect-call path; two arm64 groups dropped the
  optional `--candidate-dir` branch before this was known — restore them the
  same way if a gate needs candidate checking.
- **`sys.argv` differs by platform in a native build.** Linux native omits the
  program name (`argv[0]` is the first real argument); Windows native keeps the
  exe path at `argv[0]` (matching Python). Pick the convention for where the
  oracle runs (the qemu/FFI ones run on Linux).
- **Byte-buffer API.** `list[u8]` integer accessors start at `u16`: there is no
  `read_u8`/`write_u8` — read one byte with `b[k]` and `int(...)`. `fs.read_bytes`
  returns a `list[int]` (one byte per element), **not** a `list[u8]`; copy into a
  `bytearray` to use `read_u32_le`/`read_i64_le`.
- **Wide integers.** `i128`/`u128` exist for 128-bit products but `>>` is not
  available on them — use `//`. `u64(negative)` traps; build an unsigned value
  from two 32-bit limbs.
- **`str()` takes only `int`** — convert fixed-width values with `int(x)` first.
- **Not portable in pure Tigr: Python-AST source rewriting.** The `bind` action
  of `verify-rv64-memory.py` uses `ast.parse`/`walk`/`unparse` to rewrite
  Python-syntax reconstruction source; that needs a full Python parser+unparser.
  The port implements `verify` and rejects `bind`. Either keep that one action
  in Python, or build a Python-subset parser if it must go.

## Inventory (18 oracles)

- Pure byte generators (no FFI): `macho_universal_fixture.py`, `pe-delay-directory.py`.
- Generators/parsers (no FFI; re/ast/random): `jni-runtime/bind_callback_fixture.py`,
  `jni-runtime/write_callback_smoke.py`.
- Process-driven (subprocess + struct + re): `macho_slice_cli_validation.py`.
- Runtime-FFI differential (ctypes): `x86-dword-sign-extension.py` (x86-64 native),
  `verify-compiler-arithmetic.py`, `candidate_abi_harness.py`, and the arm64/riscv
  set `verify-arm64-*.py` (7), `verify-riscv-multiply.py`, `verify-rv64-division.py`,
  `verify-rv64-memory.py` (need the cross-compilers above to validate).
