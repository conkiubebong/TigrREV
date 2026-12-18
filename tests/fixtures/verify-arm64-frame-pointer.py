"""Verify AArch64 frame-pointer locals under QEMU and optionally on Linux x64."""

import argparse
import ctypes
import itertools
from pathlib import Path
import random
import struct
import subprocess


SYMBOLS = ("fp_mix", "fp_narrow_half")
ARITIES = (2, 1)
INPUT = struct.Struct("<qq")
OUTPUT = struct.Struct("<2q")
MASK64 = (1 << 64) - 1
EDGES = (
    0, 1, 2, 0xFFFF_FFFF, 0x1_0000_0000, 0x0000_7FFF_FFFF_FFFF,
    0x0000_8000_0000_0000, 0x0000_FFFF_0000_0000, 0x7FFF_FFFF_FFFF_FFFF,
    0x8000_0000_0000_0000, 0xFFFF_FFFF_FFFF_FFFF, 0x89AB_CDEF_7FFF_0135,
    0x0123_4567_8000_80A5, 0x7FFF_8001_1234_5678,
)


def signed_i64(value: int) -> int:
    value &= MASK64
    return value - (1 << 64) if value >= (1 << 63) else value


def operand_pairs() -> list[tuple[int, int]]:
    rng = random.Random(0x4650)
    edges = [signed_i64(value) for value in EDGES]
    pairs = list(itertools.product(edges, repeat=2))
    pairs.extend((signed_i64(rng.getrandbits(64)), signed_i64(rng.getrandbits(64)))
                 for _ in range(256))
    return pairs


def expected(first: int, second: int) -> tuple[int, int]:
    halfword = struct.unpack_from("<h", INPUT.pack(first, second), 4)[0]
    return signed_i64(first - second), halfword


def verify(original: Path, candidate_dir: Path | None = None) -> None:
    pairs = operand_pairs()
    inputs = b"".join(INPUT.pack(*pair) for pair in pairs)
    result = subprocess.run(["qemu-aarch64", str(original.resolve())],
                            input=inputs, stdout=subprocess.PIPE)
    if result.returncode == 3:
        raise SystemExit("QEMU leaf did not restore SP, x29, or x30")
    result.check_returncode()
    if len(result.stdout) != len(pairs) * OUTPUT.size:
        raise SystemExit(f"unexpected QEMU output length: {len(result.stdout)} bytes")

    candidates = []
    if candidate_dir is not None:
        for symbol, arity in zip(SYMBOLS, ARITIES):
            library = ctypes.CDLL(str((candidate_dir / f"{symbol}.so").resolve()))
            function = getattr(library, symbol)
            function.argtypes = [ctypes.c_int64] * arity
            function.restype = ctypes.c_int64
            candidates.append(function)

    for (first, second), actual in zip(pairs, OUTPUT.iter_unpack(result.stdout)):
        for index, (symbol, reference, model) in enumerate(zip(SYMBOLS, actual, expected(first, second))):
            if reference != model:
                raise SystemExit(f"{symbol}({first}, {second}): QEMU={reference}, expected={model}")
            if candidates:
                candidate_args = (first, second)[:ARITIES[index]]
                candidate = candidates[index](*candidate_args)
                if candidate != reference:
                    raise SystemExit(f"{symbol}({first}, {second}): candidate={candidate}, QEMU={reference}")

    compared = "QEMU, Python and candidates" if candidates else "QEMU and Python"
    print(f"{compared} agree on {len(pairs)} operand pairs and {len(pairs) * len(SYMBOLS)} results")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("original", type=Path, help="statically linked Linux AArch64 fixture ELF")
    parser.add_argument("--candidate-dir", type=Path, help="directory containing fp_mix.so and fp_narrow_half.so")
    args = parser.parse_args()
    verify(args.original, args.candidate_dir)
