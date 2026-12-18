"""Verify AArch64 stack pair stores under QEMU, optionally against Linux x64 candidates."""

import argparse
import ctypes
import itertools
from pathlib import Path
import random
import struct
import subprocess


SYMBOLS = ("pair_x_first", "pair_x_second", "pair_w_first", "pair_w_second",
           "pair_w_second_signed_half")
INPUT = struct.Struct("<qq")
OUTPUT = struct.Struct("<5q")
EDGES = (
    0, 1, 0xFFFF, 0x1_0000, 0x7FFE_FFFF, 0x7FFF_0000, 0x7FFF_FFFF,
    0x8000_0000, 0x8001_0000, 0xFFFF_FFFF, 0x1_0000_0000,
    0x7FFF_FFFF_FFFF_FFFF, 0x8000_0000_0000_0000, 0xFFFF_FFFF_FFFF_FFFF,
    0x89AB_CDEF_7FFF_0135, 0x0123_4567_8000_80A5, 0xFEDC_BA98_8000_80A5,
)


def signed_i64(value: int) -> int:
    return value - (1 << 64) if value >= (1 << 63) else value


def operand_pairs() -> list[tuple[int, int]]:
    rng = random.Random(0x535450)
    edges = [signed_i64(value) for value in EDGES]
    pairs = list(itertools.product(edges, repeat=2))
    pairs.extend((signed_i64(rng.getrandbits(64)), signed_i64(rng.getrandbits(64)))
                 for _ in range(256))
    return pairs


def expected(first: int, second: int) -> tuple[int, ...]:
    signed_half = struct.unpack_from("<h", INPUT.pack(first, second), 10)[0]
    return first, second, first & 0xFFFFFFFF, second & 0xFFFFFFFF, signed_half


def verify(original: Path, candidate_dir: Path | None = None) -> None:
    pairs = operand_pairs()
    inputs = b"".join(INPUT.pack(*pair) for pair in pairs)
    result = subprocess.run(["qemu-aarch64", str(original.resolve())],
                            input=inputs, check=True, stdout=subprocess.PIPE)
    if len(result.stdout) != len(pairs) * OUTPUT.size:
        raise SystemExit(f"unexpected QEMU output length: {len(result.stdout)} bytes")

    candidates = []
    if candidate_dir is not None:
        for symbol in SYMBOLS:
            library = ctypes.CDLL(str((candidate_dir / f"{symbol}.so").resolve()))
            function = getattr(library, symbol)
            function.argtypes = [ctypes.c_int64, ctypes.c_int64]
            function.restype = ctypes.c_int64
            candidates.append(function)

    for (first, second), actual in zip(pairs, OUTPUT.iter_unpack(result.stdout)):
        for index, (symbol, reference, model) in enumerate(zip(SYMBOLS, actual, expected(first, second))):
            if reference != model:
                raise SystemExit(f"{symbol}({first}, {second}): QEMU={reference}, expected={model}")
            if candidates:
                candidate = candidates[index](first, second)
                if candidate != reference:
                    raise SystemExit(f"{symbol}({first}, {second}): candidate={candidate}, QEMU={reference}")

    compared = "QEMU, Python and candidates" if candidates else "QEMU and Python"
    print(f"{compared} agree on {len(pairs)} operand pairs and {len(pairs) * len(SYMBOLS)} results")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("original", type=Path, help="statically linked Linux AArch64 fixture ELF")
    parser.add_argument("--candidate-dir", type=Path, help="directory containing pair_x_first.so, etc.")
    args = parser.parse_args()
    verify(args.original, args.candidate_dir)
