"""Compare A32 or RV64 fixture results to the packaged Tigr export."""

import ctypes
from pathlib import Path
import struct
import sys


def main() -> None:
    if len(sys.argv) != 4 or sys.argv[1] not in ("a32", "rv64"):
        raise SystemExit("usage: verify-compiler-arithmetic.py a32|rv64 QEMU_RESULTS CANDIDATE.so")

    architecture = sys.argv[1]
    signed_result = architecture == "rv64"
    record_format = "<IIq" if signed_result else "<III"
    records = list(struct.iter_unpack(record_format, Path(sys.argv[2]).read_bytes()))
    if len(records) != 1073 or len({(left, right) for left, right, _ in records}) != len(records):
        raise SystemExit("expected 1073 distinct original input pairs")

    library = ctypes.CDLL(str(Path(sys.argv[3]).resolve()))
    function = library.arithmetic
    function.argtypes = [ctypes.c_int64, ctypes.c_int64]
    function.restype = ctypes.c_int64
    for left, right, expected in records:
        oracle = ((left + right) ^ (left - right)) & 0xFFFFFFFF
        if signed_result and oracle >= 0x80000000:
            oracle -= 1 << 32
        actual = function(left, right)
        if expected != oracle or actual != expected:
            raise SystemExit(f"input {left}, {right}: {architecture}={expected}, Tigr={actual}, oracle={oracle}")
    print(f"{architecture} to Tigr arithmetic: {len(records)} pairs matched")


if __name__ == "__main__":
    main()
