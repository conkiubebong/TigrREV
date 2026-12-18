"""Verify AArch64 stack slices under QEMU, optionally against Linux x64 candidates."""

import argparse
import ctypes
from pathlib import Path
import random
import struct
import subprocess


SYMBOLS = ("slice_byte", "slice_half", "slice_word")
INPUT = struct.Struct("<q")
OUTPUT = struct.Struct("<3q")
EDGES = (
    0, 1, 0xFF, 0x100, 0x7F00, 0x8000, 0xFF00,
    0x0000_0000_7FFF_0000, 0x0000_0000_8000_0000, 0x0000_0000_FFFF_0000,
    0x0000_0001_0000_0000, 0x7FFF_FFFF_FFFF_FFFF, 0x8000_0000_0000_0000,
    0xFFFF_FFFF_FFFF_FFFF, 0x89AB_CDEF_7FFF_0135, 0x0123_4567_8000_80A5,
    0xFFFF_FFFF_0001_FFA5, 0x8000_0000_FFFF_7F42,
)


def signed_i64(value: int) -> int:
    return value - (1 << 64) if value >= (1 << 63) else value


def samples() -> list[int]:
    rng = random.Random(0x534C4943)
    return [signed_i64(value) for value in EDGES] + [
        signed_i64(rng.getrandbits(64)) for _ in range(256)
    ]


def expected(value: int) -> tuple[int, int, int]:
    stored = INPUT.pack(value)
    return (stored[1], int.from_bytes(stored[2:4], "little", signed=True),
            int.from_bytes(stored[4:8], "little"))


def verify(original: Path, candidate_dir: Path | None = None) -> None:
    values = samples()
    inputs = b"".join(INPUT.pack(value) for value in values)
    result = subprocess.run(["qemu-aarch64", str(original.resolve())],
                            input=inputs, check=True, stdout=subprocess.PIPE)
    if len(result.stdout) != len(values) * OUTPUT.size:
        raise SystemExit(f"unexpected QEMU output length: {len(result.stdout)} bytes")

    candidates = []
    if candidate_dir is not None:
        for symbol in SYMBOLS:
            library = ctypes.CDLL(str((candidate_dir / f"{symbol}.so").resolve()))
            function = getattr(library, symbol)
            function.argtypes = [ctypes.c_int64]
            function.restype = ctypes.c_int64
            candidates.append(function)

    for value, actual in zip(values, OUTPUT.iter_unpack(result.stdout)):
        for index, (symbol, reference, model) in enumerate(zip(SYMBOLS, actual, expected(value))):
            if reference != model:
                raise SystemExit(f"{symbol}({value}): QEMU={reference}, expected={model}")
            if candidates:
                candidate = candidates[index](value)
                if candidate != reference:
                    raise SystemExit(f"{symbol}({value}): candidate={candidate}, QEMU={reference}")

    compared = "QEMU, Python and candidates" if candidates else "QEMU and Python"
    print(f"{compared} agree on {len(values)} inputs and {len(values) * len(SYMBOLS)} results")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("original", type=Path, help="statically linked Linux AArch64 fixture ELF")
    parser.add_argument("--candidate-dir", type=Path, help="directory containing slice_byte.so, etc.")
    args = parser.parse_args()
    verify(args.original, args.candidate_dir)
