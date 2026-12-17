"""Bind the known fixture's private frame and reconstructed scalar helper."""

import ast
import re
import sys
from pathlib import Path


def read_functions(path: str) -> tuple[str, dict[str, ast.FunctionDef]]:
    source = Path(path).read_text(encoding="utf-8")
    return source, {item.name: item for item in ast.parse(source).body if isinstance(item, ast.FunctionDef)}


if len(sys.argv) != 5 or sys.argv[1] not in ("int", "long"):
    raise SystemExit("usage: bind_callback_fixture.py int|long CALLBACK.tg HELPER.tg OUTPUT.tg")

mode = sys.argv[1]
source, functions = read_functions(sys.argv[2])
helper, helpers = read_functions(sys.argv[3])
callbacks = [function for name, function in functions.items() if re.fullmatch(r"jni_callback_\d+", name)]
imports = [name for name in functions if re.fullmatch(r"tigr_import_\d+", name)]
if len(callbacks) != 1 or len(imports) != 1:
    raise SystemExit("expected one fixture callback and one declared import")

if mode == "int":
    arguments = [
        "memory_write_u32_slot('stack-20', arg_rdx & 4294967295)",
        "memory_write_u32_slot('stack-24', arg_rcx & 4294967295)",
        "rdi_v1 = sign_extend_i32(memory_read_u32_slot('stack-20'))",
        "rsi_v1 = sign_extend_i32(memory_read_u32_slot('stack-24'))",
    ]
else:
    arguments = [
        "memory_write_slot('stack-24', arg_rdx)",
        "memory_write_slot('stack-32', arg_rcx)",
        "rdi_v1 = arg_rdx",
        "rsi_v1 = arg_rcx",
    ]

body = [ast.unparse(statement) for statement in callbacks[0].body]
frame_setup = [
    "stack_push(frame_entry)",
    "rbp_v1 = stack_entry",
    "rsp_v1 = stack_entry - 32",
    "memory_write_slot('stack-8', arg_rdi)",
    "memory_write_slot('stack-16', arg_rsi)",
]
expected = frame_setup + arguments + [
    f"rax_v1 = {imports[0]}(rdi_v1, rsi_v1)",
    "rsp_v2 = rsp_v1 + 32",
    "rbp_v2 = stack_pop()",
    "return rax_v1",
]
if body[:len(expected)] != expected or any(line not in ("nop", "nop()") for line in body[len(expected):]):
    raise SystemExit(f"fixture callback no longer matches the verified private frame: {body}")

# Lower the verified private dword spills to invocation-local variables.
# The long callback already forwards the full-width arguments in SSA.
parts = []
instructions = arguments[2:]
export = f"tigr_jni_callback_{mode}"
callback = [f"def {export}(arg_rdi: int, arg_rsi: int, arg_rdx: int, arg_rcx: int) -> int:"]
if mode == "int":
    parts.append(ast.get_source_segment(source, functions["sign_extend_i32"]))
    private_slots = {"stack-20": "slot_left", "stack-24": "slot_right"}
    spills = len(frame_setup)
    for statement in callbacks[0].body[spills:spills + 2]:
        slot, value = statement.value.args
        callback.append(f"    {private_slots[slot.value]}: int = {ast.unparse(value)}")
    for slot, local in private_slots.items():
        instructions = [line.replace(f"memory_read_u32_slot('{slot}')", local) for line in instructions]
callback.extend("    " + line for line in instructions)
callback.extend(["    rax_v1 = jni_subtract(rdi_v1, rsi_v1)", "    return rax_v1"])
parts.extend([ast.get_source_segment(helper, helpers["wrap_sub_i64"]),
              ast.get_source_segment(helper, helpers["jni_subtract"]), "\n".join(callback)])
Path(sys.argv[4]).write_text("\n\n".join(parts) + "\n", encoding="utf-8")
