"""Compare two fixture libraries over full-width inputs to a dword operation."""

import ctypes
import itertools
import random
import sys

if len(sys.argv) != 3:
    raise SystemExit("usage: x86-dword-sign-extension.py ORIGINAL_SO REBUILT_SO")

functions = [ctypes.CDLL(path).fixture_movsxd for path in sys.argv[1:]]
for function in functions:
    function.argtypes = [ctypes.c_int64]
    function.restype = ctypes.c_int64

low = [0, 1, 0x7FFFFFFF, 0x80000000, 0xFFFFFFFE, 0xFFFFFFFF]
high = [0, 1, 0x7FFFFFFF, 0x80000000, 0xFFFFFFFF]
boundary = [(upper << 32) | lower for upper, lower in itertools.product(high, low)]
rng = random.Random(12345)
seeded = [rng.getrandbits(64) for _ in range(1024)]
for bits in boundary + seeded:
    expected = ctypes.c_int32(bits & 0xFFFFFFFF).value
    observed = [function(ctypes.c_int64(bits)) for function in functions]
    if observed != [expected, expected]:
        raise SystemExit(f"input={bits:#018x} expected={expected} observed={observed}")

print(f"MOVSXD native differential: ok boundary={len(boundary)} seeded={len(seeded)}")
