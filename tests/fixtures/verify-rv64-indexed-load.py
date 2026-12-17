"""Bind the fixture's guest memory and compare the native and Tigr results."""

import argparse
import ast
import ctypes
from pathlib import Path
import struct


GUEST_BASE = 0x100000000
MASK = 0xFFFFFFFF
EDGES = [0, 1, 0x7FFFFFFF, 0x80000000, 0x80000001, 0xFFFFFFFE, 0xFFFFFFFF]


def bind(source_path: Path, bound_path: Path) -> None:
    source = source_path.read_text(encoding="utf-8")
    if [line for line in source.splitlines() if line.startswith("# - ")] != [
        "# - memory operations require a target runtime adapter"
    ]:
        raise SystemExit("expected only the fixture memory adapter warning")
    functions = [node for node in ast.parse(source).body if isinstance(node, ast.FunctionDef)]
    stubs = [node for node in functions if node.name == "memory_read_u32_at"]
    entries = [node for node in functions if node.name == "indexed_load"]
    if len(stubs) != 1 or len(entries) != 1:
        raise SystemExit("expected one indexed_load entry and one memory adapter stub")
    stub = stubs[0]
    if [arg.arg for arg in stub.args.args] != ["base", "displacement", "address_bits"] or [
        ast.unparse(statement) for statement in stub.body
    ] != ["return 0"]:
        raise SystemExit("unexpected memory adapter signature or body")
    reads = [
        node for node in ast.walk(entries[0])
        if isinstance(node, ast.Call) and isinstance(node.func, ast.Name)
        and node.func.id == stub.name
    ]
    if len(reads) != 1 or len(reads[0].args) != 3 or ast.unparse(reads[0].args[2]) != "64":
        raise SystemExit("expected one RV64 memory read in the candidate")
    adapter = f"""def memory_read_u32_at(base: int, displacement: int, address_bits: int) -> int:
    offset: int = base + displacement - {GUEST_BASE}
    if address_bits != 64 or offset < 0 or offset >= 128 or offset % 4 != 0:
        raise ValueError("read outside the fixture word buffer")
    index: int = offset // 4
    edges: list[int] = {EDGES}
    if index < len(edges):
        return edges[index]
    return ((index * 2654435769) ^ 2164195584) & 4294967295
"""
    lines = source.splitlines(keepends=True)
    lines[stub.lineno - 1:stub.end_lineno] = [adapter]
    bound_path.write_text("".join(lines), encoding="utf-8")


def verify(results_path: Path, library_path: Path) -> None:
    records = list(struct.iter_unpack("<IIq", results_path.read_bytes()))
    if [(base, index) for base, index, _ in records] != [
        (base, index) for base in range(16) for index in range(16)
    ]:
        raise SystemExit("expected the complete reference input grid")
    library = ctypes.CDLL(str(library_path.resolve()))
    candidate = library.indexed_load
    candidate.argtypes = [ctypes.c_int64, ctypes.c_int64]
    candidate.restype = ctypes.c_int64
    for base, index, reference in records:
        entry = base + index
        word = EDGES[entry] if entry < len(EDGES) else ((entry * 0x9E3779B9) ^ 0x80FF0100) & MASK
        expected = (word + 1) & MASK
        if expected >= 0x80000000:
            expected -= 1 << 32
        actual = candidate(GUEST_BASE + 4 * base, index)
        if actual != reference or actual != expected:
            raise SystemExit(f"base={base} index={index}: RV64={reference}, Tigr={actual}, expected={expected}")
    callback = library.tigr_i64_call_0
    callback.argtypes = [ctypes.c_int64, ctypes.c_int64, ctypes.c_void_p, ctypes.c_int]
    callback.restype = ctypes.c_int
    sentinel = b"\xA5" * 8
    buffer = ctypes.create_string_buffer(sentinel, 8)
    if callback(GUEST_BASE, 32, buffer, 8) != 1 or buffer.raw != sentinel:
        raise SystemExit("the bound adapter did not reject a read outside its fixture buffer")
    print(f"RV64 indexed load: {len(records)} pairs matched")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=("bind", "verify"))
    parser.add_argument("input", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    (bind if args.action == "bind" else verify)(args.input, args.output)
