"""Replay the stack loops with QEMU and optional Linux x64 candidates."""

import argparse
import ctypes
import itertools
from pathlib import Path
import random
import struct
import subprocess


SYMBOLS = (
    "stack_loop_sp", "stack_loop_fp", "stack_loop_scratch", "stack_loop_fp_scratch",
    "stack_loop_cmp_signed", "stack_loop_cmp_unsigned",
    "stack_loop_tail_cbnz", "stack_loop_tail_cmp", "stack_loop_pairs",
)
INPUT = struct.Struct("<qq")
OUTPUT = struct.Struct("<qqqqqqqqq")


def cases() -> list[tuple[int, int]]:
    rng = random.Random(0x53504C50)
    edges = (-(1 << 63), -(1 << 47), -1, 0, 1, (1 << 47) - 1, (1 << 63) - 1)
    samples = list(itertools.product(edges, (0, 1, 2, 31, 64)))
    samples.extend((rng.randrange(-(1 << 63), 1 << 63), rng.randrange(65)) for _ in range(128))
    return samples


def signed_i64(value: int) -> int:
    return ((value + (1 << 63)) % (1 << 64)) - (1 << 63)


def candidate_arguments(case: tuple[int, int], symbol: str) -> tuple[int, int]:
    value, count = case
    # The fixture sets a high bit before invoking either W-counter leaf.
    if symbol == "stack_loop_cmp_signed" and value < 0:
        count = -count & 0xFFFFFFFF
    if symbol in ("stack_loop_fp", "stack_loop_cmp_signed"):
        count |= 1 << 32
    if symbol == "stack_loop_tail_cbnz":
        count += 1
    return value, count


def expected(value: int, count: int) -> tuple[int, ...]:
    total = value * count
    half = struct.unpack_from("<h", struct.pack("<q", value), 4)[0]
    scratch = count * (count + 1) // 2
    signed = 0 if value < 0 else signed_i64(total)
    unsigned_iterations = max(0, count - (value & ((1 << 64) - 1)))
    pairs = 0
    for counter in range(count, 0, -1):
        pairs = signed_i64(pairs + value + (pairs & 0xFFFFFFFF) + 2 * counter)
    return (signed_i64(total), half * count, signed_i64(total + scratch),
            signed_i64(total - scratch), signed, count * unsigned_iterations,
            signed_i64(total + value), signed_i64(value * max(1, count) + scratch), pairs)


def verify(original: Path, candidates_dir: Path | None) -> None:
    corpus = cases()
    result = subprocess.run(
        ["qemu-aarch64", str(original.resolve())],
        input=b"".join(INPUT.pack(*case) for case in corpus),
        stdout=subprocess.PIPE,
        check=True,
    )
    if len(result.stdout) != len(corpus) * OUTPUT.size:
        raise SystemExit("unexpected QEMU output length")
    candidates = []
    if candidates_dir is not None:
        for symbol in SYMBOLS:
            library = ctypes.CDLL(str((candidates_dir / f"{symbol}.so").resolve()))
            function = getattr(library, symbol)
            function.argtypes = [ctypes.c_int64] * 2
            function.restype = ctypes.c_int64
            candidates.append(function)
    for case, actual in zip(corpus, OUTPUT.iter_unpack(result.stdout)):
        model = expected(*case)
        if actual != model:
            raise SystemExit(f"{case}: QEMU={actual}, expected={model}")
        if candidates:
            rebuilt = tuple(function(*candidate_arguments(case, symbol))
                            for symbol, function in zip(SYMBOLS, candidates))
            if rebuilt != actual:
                raise SystemExit(f"{case}: Tigr candidates={rebuilt}, QEMU={actual}")
    compared = "QEMU, Python and candidates" if candidates else "QEMU and Python"
    print(f"{compared} agree on {len(corpus)} inputs and {len(corpus) * len(SYMBOLS)} results")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("original", type=Path)
    parser.add_argument("--candidate-dir", type=Path)
    args = parser.parse_args()
    verify(args.original, args.candidate_dir)
