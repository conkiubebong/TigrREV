"""Compare the GNU/Linux ARM fixture results to the packaged Tigr export."""

import ctypes
from pathlib import Path
import struct
import sys


def main() -> None:
    if len(sys.argv) != 3:
        raise SystemExit("usage: verify-a32-arithmetic.py QEMU_RESULTS CANDIDATE.so")

    records = list(struct.iter_unpack("<III", Path(sys.argv[1]).read_bytes()))
    if len(records) != 1073 or len({(left, right) for left, right, _ in records}) != len(records):
        raise SystemExit("expected 1073 distinct original input pairs")

    library = ctypes.CDLL(str(Path(sys.argv[2]).resolve()))
    function = library.arithmetic
    function.argtypes = [ctypes.c_int64, ctypes.c_int64]
    function.restype = ctypes.c_int64
    for left, right, expected in records:
        oracle = ((left + right) ^ (left - right)) & 0xFFFFFFFF
        actual = function(left, right)
        if expected != oracle or actual != expected:
            raise SystemExit(f"input {left}, {right}: ARM={expected}, Tigr={actual}, oracle={oracle}")
    print(f"A32 to Tigr arithmetic: {len(records)} pairs matched")


if __name__ == "__main__":
    main()
