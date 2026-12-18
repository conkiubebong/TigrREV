"""Verify the QEMU RV64 M division oracle, optionally against Linux x64 candidates."""

import argparse
import ctypes
import itertools
from pathlib import Path
import random
import struct
import subprocess


SYMBOLS = ("rv_div", "rv_divu", "rv_rem", "rv_remu",
           "rv_divw", "rv_divuw", "rv_remw", "rv_remuw")
INPUT = struct.Struct("<qq")
OUTPUT = struct.Struct("<8q")
EDGES = (
    -(1 << 63), -(1 << 63) + 1, -(1 << 32), -(1 << 31) - 1,
    -(1 << 31), -(1 << 31) + 1, -7, -3, -2, -1, 0, 1, 2, 3, 7,
    (1 << 31) - 1, 1 << 31, (1 << 32) - 1, 1 << 32, (1 << 32) + 2,
    (1 << 63) - 1,
)


def signed(value: int, bits: int) -> int:
    value &= (1 << bits) - 1
    sign = 1 << (bits - 1)
    return (value ^ sign) - sign


def quotient_and_remainder(left: int, right: int, bits: int, unsigned: bool) -> tuple[int, int]:
    if unsigned:
        mask = (1 << bits) - 1
        left &= mask
        right &= mask
    else:
        left = signed(left, bits)
        right = signed(right, bits)
    if right == 0:
        return -1, signed(left, bits)

    quotient = abs(left) // abs(right)
    if (left < 0) != (right < 0):
        quotient = -quotient
    remainder = left - quotient * right
    # This also handles signed MIN/-1, and sign-extends unsigned word results.
    return signed(quotient, bits), signed(remainder, bits)


def expected(left: int, right: int) -> tuple[int, ...]:
    results = []
    for bits in (64, 32):
        div, rem = quotient_and_remainder(left, right, bits, unsigned=False)
        divu, remu = quotient_and_remainder(left, right, bits, unsigned=True)
        results.extend((div, divu, rem, remu))
    return tuple(results)


def verify(original: Path, candidate_dir: Path | None) -> None:
    rng = random.Random(0x52563634)
    cases = list(itertools.product(EDGES, repeat=2))
    cases.extend((signed(rng.getrandbits(64), 64), signed(rng.getrandbits(64), 64))
                 for _ in range(256))
    inputs = b"".join(INPUT.pack(*case) for case in cases)
    result = subprocess.run(["qemu-riscv64", str(original.resolve())],
                            input=inputs, check=True, stdout=subprocess.PIPE)
    if len(result.stdout) != len(cases) * OUTPUT.size:
        raise SystemExit(f"unexpected QEMU output length: {len(result.stdout)} bytes")

    candidates = []
    if candidate_dir is not None:
        for symbol in SYMBOLS:
            library = ctypes.CDLL(str((candidate_dir / f"{symbol}.so").resolve()))
            function = getattr(library, symbol)
            function.argtypes = [ctypes.c_int64, ctypes.c_int64]
            function.restype = ctypes.c_int64
            candidates.append(function)

    for (left, right), actual in zip(cases, OUTPUT.iter_unpack(result.stdout)):
        for index, (reference, model) in enumerate(zip(actual, expected(left, right))):
            symbol = SYMBOLS[index]
            if reference != model:
                raise SystemExit(f"{symbol}({left}, {right}): QEMU={reference}, expected={model}")
            if candidates:
                candidate = candidates[index](left, right)
                if candidate != reference:
                    raise SystemExit(f"{symbol}({left}, {right}): candidate={candidate}, QEMU={reference}")

    compared = "QEMU, Python and candidates" if candidates else "QEMU and Python"
    print(f"{compared} agree on {len(cases)} operand pairs and {len(cases) * len(SYMBOLS)} results")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("original", type=Path, help="statically linked RV64 fixture ELF")
    parser.add_argument("--candidate-dir", type=Path, help="directory containing rv_div.so, etc.")
    args = parser.parse_args()
    verify(args.original, args.candidate_dir)
