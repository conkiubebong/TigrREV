"""Verify RISC-V M multiplication under QEMU and against Linux x64 candidates."""

import argparse
import ctypes
import itertools
from pathlib import Path
import random
import struct
import subprocess


SYMBOLS = ("rv_mul", "rv_mulh", "rv_mulhsu", "rv_mulhu", "rv_mulw")
EDGES = (
    -(1 << 63), -(1 << 63) + 1, -0x7FFF_FFFF_0000_0001,
    -(1 << 32) - 1, -(1 << 32), -(1 << 31) - 1, -(1 << 31),
    -(1 << 31) + 1, -3, -2, -1, 0, 1, 2, 3, 0xFFFF, 0x1_0000,
    (1 << 31) - 1, 1 << 31, (1 << 32) - 1, 1 << 32, (1 << 32) + 1,
    0x4000_0000_8000_0001, 0x7FFF_FFFF_0000_0001, (1 << 63) - 1,
)


def signed(value: int, bits: int) -> int:
    value &= (1 << bits) - 1
    sign = 1 << (bits - 1)
    return (value ^ sign) - sign


def operand_pairs(bits: int) -> list[tuple[int, int]]:
    rng = random.Random(0x4D554C)
    edges = list(dict.fromkeys(signed(value, bits) for value in EDGES))
    cases = list(itertools.product(edges, repeat=2))
    cases.extend((signed(rng.getrandbits(bits), bits), signed(rng.getrandbits(bits), bits))
                 for _ in range(256))
    return cases


def expected(left: int, right: int, bits: int) -> tuple[int, ...]:
    mask = (1 << bits) - 1
    unsigned_left = left & mask
    unsigned_right = right & mask
    product = left * right
    results = (
        signed(product, bits),
        signed(product >> bits, bits),
        signed((left * unsigned_right) >> bits, bits),
        signed((unsigned_left * unsigned_right) >> bits, bits),
    )
    return (*results, signed(product, 32)) if bits == 64 else results


def verify(original: Path, bits: int, candidate_dir: Path | None = None) -> None:
    cases = operand_pairs(bits)
    symbols = SYMBOLS if bits == 64 else SYMBOLS[:-1]
    word = "q" if bits == 64 else "i"
    input_record = struct.Struct("<2" + word)
    output_record = struct.Struct(f"<{len(symbols)}{word}")
    inputs = b"".join(input_record.pack(*case) for case in cases)
    result = subprocess.run([f"qemu-riscv{bits}", str(original.resolve())],
                            input=inputs, check=True, stdout=subprocess.PIPE)
    if len(result.stdout) != len(cases) * output_record.size:
        raise SystemExit(f"unexpected QEMU output length: {len(result.stdout)} bytes")

    candidates = []
    if candidate_dir is not None:
        for symbol in symbols:
            library = ctypes.CDLL(str((candidate_dir / f"{symbol}.so").resolve()))
            function = getattr(library, symbol)
            function.argtypes = [ctypes.c_int64, ctypes.c_int64]
            function.restype = ctypes.c_int64
            candidates.append(function)

    for (left, right), actual in zip(cases, output_record.iter_unpack(result.stdout)):
        for index, (symbol, reference, model) in enumerate(zip(symbols, actual, expected(left, right, bits))):
            if reference != model:
                raise SystemExit(f"{symbol}({left}, {right}): QEMU={reference}, expected={model}")
            if candidates:
                candidate = candidates[index](left, right)
                # RV32 candidates return the register bits in the low 32 bits of i64.
                candidate_expected = reference if bits == 64 else reference & 0xFFFF_FFFF
                if candidate != candidate_expected:
                    raise SystemExit(f"{symbol}({left}, {right}): candidate={candidate}, QEMU={reference}")

    compared = "QEMU, Python and candidates" if candidates else "QEMU and Python"
    print(f"RV{bits}: {compared} agree on {len(cases)} operand pairs and {len(cases) * len(symbols)} results")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("original", type=Path, help="statically linked RISC-V fixture ELF")
    parser.add_argument("--bits", type=int, choices=(32, 64), default=64)
    parser.add_argument("--candidate-dir", type=Path, help="directory containing rv_mul.so, etc.")
    args = parser.parse_args()
    verify(args.original, args.bits, args.candidate_dir)
