"""Replay the stack diamond fixtures against QEMU and optional Linux libraries."""

import argparse
import ctypes
import itertools
from pathlib import Path
import random
import struct
import subprocess


SYMBOLS = ("branch_stack_sp", "branch_stack_fp", "branch_stack_signed",
           "branch_stack_unsigned", "branch_stack_cmp_live")
INPUT = struct.Struct("<qqq")
OUTPUT = struct.Struct("<5q")


def cases() -> list[tuple[int, int, int]]:
    rng = random.Random(0x43425A)
    edges = (-(1 << 63), -1, 0, 1, (1 << 32) + 1, (1 << 63) - 1)
    pairs = list(itertools.product(edges, repeat=2))
    pairs.extend((rng.randrange(-(1 << 63), 1 << 63), rng.randrange(-(1 << 63), 1 << 63))
                 for _ in range(128))
    flags = (0, 1, -1, 1 << 32, 1 << 31, 4096, 4097, 7, 8, (1 << 32) | 8)
    return [(a, b, flag) for a, b in pairs for flag in flags]


def expected(a: int, b: int, flag: int) -> tuple[int, ...]:
    signed_word = (flag & 0x7FFF_FFFF) - (flag & 0x8000_0000)
    unsigned = flag & 0xFFFF_FFFF_FFFF_FFFF
    return (
        b if flag & 0xFFFF_FFFF else a,
        a if flag else b,
        b if signed_word > 7 else a,
        b if unsigned > 4096 else a,
        b if flag < a else a,
    )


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
            function.argtypes = [ctypes.c_int64] * 3
            function.restype = ctypes.c_int64
            candidates.append(function)
    for case, actual in zip(corpus, OUTPUT.iter_unpack(result.stdout)):
        model = expected(*case)
        if actual != model:
            raise SystemExit(f"{case}: QEMU={actual}, expected={model}")
        if candidates:
            rebuilt = tuple(function(*case) for function in candidates)
            if rebuilt != actual:
                raise SystemExit(f"{case}: Tigr candidates={rebuilt}, QEMU={actual}")
    compared = "QEMU, Python and candidates" if candidates else "QEMU and Python"
    print(f"{compared} agree on {len(corpus)} input triples and {len(corpus) * len(SYMBOLS)} results")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("original", type=Path)
    parser.add_argument("--candidate-dir", type=Path)
    args = parser.parse_args()
    verify(args.original, args.candidate_dir)
