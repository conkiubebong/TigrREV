"""Bind the known fixture's private frame and reconstructed scalar helper."""

import ast
import re
import sys
from pathlib import Path


def read_functions(path: str) -> tuple[str, dict[str, ast.FunctionDef]]:
    source = Path(path).read_text(encoding="utf-8")
    return source, {item.name: item for item in ast.parse(source).body if isinstance(item, ast.FunctionDef)}


if len(sys.argv) != 4:
    raise SystemExit("usage: bind_callback_fixture.py CALLBACK.tg HELPER.tg OUTPUT.tg")

source, functions = read_functions(sys.argv[1])
helper, helpers = read_functions(sys.argv[2])
callbacks = [function for name, function in functions.items() if re.fullmatch(r"jni_callback_\d+", name)]
imports = [name for name in functions if re.fullmatch(r"tigr_import_\d+", name)]
if len(callbacks) != 1 or len(imports) != 1:
    raise SystemExit("expected one fixture callback and one declared import")

body = [ast.unparse(statement) for statement in callbacks[0].body]
expected = [
    "stack_push(frame_entry)",
    "rbp_v1 = stack_entry",
    "rsp_v1 = stack_entry - 32",
    "memory_write_slot('stack-8', arg_rdi)",
    "memory_write_slot('stack-16', arg_rsi)",
    "memory_write_u32_slot('stack-20', arg_rdx & 4294967295)",
    "memory_write_u32_slot('stack-24', arg_rcx & 4294967295)",
    "rdi_v1 = sign_extend_i32(memory_read_u32_slot('stack-20'))",
    "rsi_v1 = sign_extend_i32(memory_read_u32_slot('stack-24'))",
    f"rax_v1 = {imports[0]}(rdi_v1, rsi_v1)",
    "rsp_v2 = rsp_v1 + 32",
    "rbp_v2 = stack_pop()",
    "return rax_v1",
]
if body[:len(expected)] != expected or any(line not in ("nop", "nop()") for line in body[len(expected):]):
    raise SystemExit(f"fixture callback no longer matches the verified private frame: {body}")

# Lower only the two private dword slots proved above. The JNI ABI bridge
# handles pointers and jint conversion, and the generated helper supplies
# the import implementation. Locals are private to each invocation.
private_slots = {"stack-20": "slot_left", "stack-24": "slot_right"}
callback = ["def tigr_jni_callback(arg_rdi: int, arg_rsi: int, arg_rdx: int, arg_rcx: int) -> int:"]
for statement in callbacks[0].body[5:7]:
    slot, value = statement.value.args
    callback.append(f"    {private_slots[slot.value]}: int = {ast.unparse(value)}")
for line in body[7:10]:
    for slot, local in private_slots.items():
        line = line.replace(f"memory_read_u32_slot('{slot}')", local)
    callback.append("    " + line.replace(imports[0], "jni_subtract"))
callback.append("    return rax_v1")
parts = [ast.get_source_segment(source, functions["sign_extend_i32"]),
         ast.get_source_segment(helper, helpers["wrap_sub_i64"]),
         ast.get_source_segment(helper, helpers["jni_subtract"]), "\n".join(callback)]
Path(sys.argv[3]).write_text("\n\n".join(parts) + "\n", encoding="utf-8")
