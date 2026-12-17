"""Compare the RV64 memory fixtures against their bound Tigr exports."""

import argparse
import ast
import ctypes
from pathlib import Path
import re
import struct


GUEST_BASE = 0x100000000
MASK = 0xFFFFFFFF
EDGES = [0, 1, 0x7FFFFFFF, 0x80000000, 0x80000001, 0xFFFFFFFE, 0xFFFFFFFF]


MEMORY_WARNING = "# - memory operations require a target runtime adapter"


def functions_in(source: str) -> dict[str, ast.FunctionDef]:
    functions: dict[str, ast.FunctionDef] = {}
    for node in ast.parse(source).body:
        if isinstance(node, ast.FunctionDef):
            if node.name in functions:
                raise SystemExit(f"duplicate definition for {node.name}")
            functions[node.name] = node
    return functions


def lines_of(nodes: list[ast.stmt]) -> list[str]:
    return [ast.unparse(node) for node in nodes]


def bind_memory(source: str, functions: dict[str, ast.FunctionDef], entry: ast.FunctionDef) -> str:
    stub = functions.get("memory_read_u32_at")
    if stub is None:
        raise SystemExit("missing memory reader stub")
    if ([arg.arg for arg in stub.args.args] != ["base", "displacement", "address_bits"]
            or lines_of(stub.body) != ["return 0"]):
        raise SystemExit("unexpected memory adapter signature or body")
    reads = [
        node for node in ast.walk(entry)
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
    return "".join(lines)


def bind_indexed(source_path: Path, bound_path: Path) -> None:
    source = source_path.read_text(encoding="utf-8")
    if [line for line in source.splitlines() if line.startswith("# - ")] != [MEMORY_WARNING]:
        raise SystemExit("expected only the fixture memory adapter warning")
    functions = functions_in(source)
    bound_path.write_text(bind_memory(source, functions, functions["indexed_load"]), encoding="utf-8")


def bind_sum(source_path: Path, mix_path: Path, bound_path: Path) -> None:
    source = source_path.read_text(encoding="utf-8")
    warnings = {line for line in source.splitlines() if line.startswith("# - ")}
    if warnings != {
        MEMORY_WARNING,
        "# - external call stub requires a target runtime adapter",
        "# - undefined SSA input remains in source",
        "# - conflicting memory values remain at a CFG join",
    }:
        raise SystemExit("unexpected sum_calls warnings")
    functions = functions_in(source)
    entry = functions["sum_calls"]
    adapters = [name for name in functions if re.fullmatch(r"tigr_local_\d+", name)]
    if len(adapters) != 1:
        raise SystemExit("expected a single declared local call")
    adapter = functions[adapters[0]]
    if not re.search(
        rf"(?m)^\s*\w+ = {adapter.name}\(\w+\) # ELF direct call ABI contract: i64 mix\(i64\)\s*$",
        source,
    ):
        raise SystemExit("the local call does not carry the mix declaration")
    if [arg.arg for arg in adapter.args.args] != ["arg0"] or lines_of(adapter.body) != ["return 0"]:
        raise SystemExit("unexpected local call stub")
    mix_source = mix_path.read_text(encoding="utf-8")
    mix = functions_in(mix_source)["mix"]
    if [arg.arg for arg in mix.args.args] != ["arg_x10"] or lines_of(mix.body) != [
        "x10_v1 = arg_x10 ^ 5",
        "return x10_v1",
    ] or any(line.startswith("# - ") for line in mix_source.splitlines()):
        raise SystemExit("expected the warning-free, register-only mix export")

    # The verified fixture saves four registers and restores them only at exit.
    # The guest word buffer is separate from this private ABI frame.
    body = entry.body
    if lines_of(body[:5]) != [
        "x2_v1 = stack_entry + -32",
        "memory_write_slot('memory[x2, 24]', return_link)",
        "memory_write_slot('memory[x2, 16]', undef)",
        "memory_write_slot('memory[x2, 8]', undef)",
        "memory_write_slot('memory[x2, 0]', undef)",
    ] or lines_of(body[-6:-1]) != [
        "x1_v3 = memory_read(0)",
        "x8_v6 = memory_read(0)",
        "x9_v5 = memory_read(0)",
        "x18_v4 = memory_read(0)",
        "x2_v4 = x2_v1 + 32",
    ]:
        raise SystemExit("sum_calls no longer has the verified private frame")
    scalar_body = body[5:-6] + body[-1:]
    allowed_calls = {adapter.name, "memory_read_u32_at", "sign_extend_i32"}
    if any(
        (isinstance(node, ast.Name) and node.id in
         {"undef", "stack_entry", "return_link", "x2_v1", "x2_v4", "x1_v3", "x8_v6", "x9_v5", "x18_v4"})
        or (isinstance(node, ast.Call) and
            (not isinstance(node.func, ast.Name) or node.func.id not in allowed_calls))
        for statement in scalar_body for node in ast.walk(statement)
    ):
        raise SystemExit("the private frame is referenced by the remaining body")
    if sum(
        isinstance(node, ast.Call) and isinstance(node.func, ast.Name) and node.func.id == adapter.name
        for statement in scalar_body for node in ast.walk(statement)
    ) != 1:
        raise SystemExit("expected one call to the declared local helper")
    lines = source.splitlines(keepends=True)
    del lines[body[-6].lineno - 1:body[-2].end_lineno]
    del lines[body[0].lineno - 1:body[4].end_lineno]
    extracted_mix = ast.get_source_segment(mix_source, mix)
    lines[adapter.lineno - 1:adapter.end_lineno] = [
        extracted_mix + f"\n\ndef {adapter.name}(arg0: int) -> int:\n    return mix(arg0)\n"
    ]
    edited = "".join(lines)
    edited_functions = functions_in(edited)
    bound_path.write_text(
        bind_memory(edited, edited_functions, edited_functions["sum_calls"]), encoding="utf-8"
    )


def fixture_word(index: int) -> int:
    return EDGES[index] if index < len(EDGES) else ((index * 0x9E3779B9) ^ 0x80FF0100) & MASK


def verify(results_path: Path, library_path: Path, function: str) -> None:
    records = list(struct.iter_unpack("<IIq", results_path.read_bytes()))
    if [(base, index) for base, index, _ in records] != [
        (base, index) for base in range(16) for index in range(16)
    ]:
        raise SystemExit("expected the complete reference input grid")
    library = ctypes.CDLL(str(library_path.resolve()))
    candidate = getattr(library, function)
    candidate.argtypes = [ctypes.c_int64, ctypes.c_int64]
    candidate.restype = ctypes.c_int64
    for base, index, reference in records:
        if function == "sum_calls":
            expected = sum(fixture_word(entry) ^ 5 for entry in range(base, base + index)) & MASK
        else:
            expected = (fixture_word(base + index) + 1) & MASK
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
    if callback(GUEST_BASE + 128, 1, buffer, 8) != 1 or buffer.raw != sentinel:
        raise SystemExit("the bound adapter did not reject a read outside its fixture buffer")
    print(f"RV64 {function}: {len(records)} pairs matched")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=("bind", "verify"))
    parser.add_argument("input", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--function", choices=("indexed_load", "sum_calls"), default="indexed_load")
    parser.add_argument("--mix", type=Path)
    args = parser.parse_args()
    if args.action == "verify":
        verify(args.input, args.output, args.function)
    elif args.function == "indexed_load":
        bind_indexed(args.input, args.output)
    elif args.mix is None:
        parser.error("binding sum_calls requires the mix export")
    else:
        bind_sum(args.input, args.mix, args.output)
