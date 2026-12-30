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

Present: `gcc`, `qemu-aarch64`, `qemu-riscv64`, `objdump`, `python3`,
`daomai` (`/usr/local/bin/daomai`). **Missing**: `aarch64-linux-gnu-gcc`,
`riscv64-linux-gnu-gcc` — needed to build the arm64/riscv candidate `.so` the
verify-* oracles load. Install with
`sudo apt-get install -y gcc-aarch64-linux-gnu gcc-riscv64-linux-gnu`.

## Inventory (18 oracles)

- Pure byte generators (no FFI): `macho_universal_fixture.py`, `pe-delay-directory.py`.
- Generators/parsers (no FFI; re/ast/random): `jni-runtime/bind_callback_fixture.py`,
  `jni-runtime/write_callback_smoke.py`.
- Process-driven (subprocess + struct + re): `macho_slice_cli_validation.py`.
- Runtime-FFI differential (ctypes): `x86-dword-sign-extension.py` (x86-64 native),
  `verify-compiler-arithmetic.py`, `candidate_abi_harness.py`, and the arm64/riscv
  set `verify-arm64-*.py` (7), `verify-riscv-multiply.py`, `verify-rv64-division.py`,
  `verify-rv64-memory.py` (need the cross-compilers above to validate).
