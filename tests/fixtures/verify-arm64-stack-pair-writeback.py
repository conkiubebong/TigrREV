"""Verify AArch64 stack pair writeback under QEMU, optionally against Linux x64 candidates."""

import argparse
import ctypes
import itertools
from pathlib import Path
import random
import struct
import subprocess


SYMBOLS = ("pair_wb_cross", "pair_wb_pre", "pair_wb_post", "pair_wb_word")
INPUT = struct.Struct("<qq")
OUTPUT = struct.Struct("<4q")
MASK64 = (1 << 64) - 1
EDGES = (
    0, 1, 2, 0x7FFF_FFFF, 0x8000_0000, 0xFFFF_FFFF, 0x1_0000_0000,
    0x7FFF_FFFF_FFFF_FFFF, 0x8000_0000_0000_0000, 0xFFFF_FFFF_FFFF_FFFF,
    0x89AB_CDEF_7FFF_0135, 0x0123_4567_8000_80A5,
)


def signed_i64(value: int) -> int:
    value &= MASK64
    return value - (1 << 64) if value >= (1 << 63) else value


def operand_pairs() -> list[tuple[int, int]]:
    rng = random.Random(0x5752424B)
    edges = [signed_i64(value) for value in EDGES]
    pairs = list(itertools.product(edges, repeat=2))
    pairs.extend((signed_i64(rng.getrandbits(64)), signed_i64(rng.getrandbits(64)))
                 for _ in range(256))
    return pairs


def expected(first: int, second: int) -> tuple[int, int, int, int]:
    return signed_i64(second - first), first ^ second, signed_i64(first - second), second & 0xFFFF_FFFF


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
    parser.add_argument("--candidate-dir", type=Path, help="directory containing pair_wb_cross.so, etc.")
    args = parser.parse_args()
    verify(args.original, args.candidate_dir)
