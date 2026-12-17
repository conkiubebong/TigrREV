"""Supply test-local adapters to the emitted int callback and build a native oracle check."""

import itertools
import random
import re
import sys
from pathlib import Path


def replace_function(source: str, name: str, body: str) -> str:
    updated, count = re.subn(
        rf"(?m)^(def {re.escape(name)}\([^\n]*\) -> [^:]+:\n)(?:    [^\n]*\n)+",
        lambda match: match[1] + body,
        source,
    )
    if count != 1:
        raise ValueError(f"expected exactly one adapter definition for {name}")
    return updated


if len(sys.argv) != 3:
    raise SystemExit("usage: write_callback_smoke.py CANDIDATE OUTPUT.tg")

source = Path(sys.argv[1]).read_text(encoding="utf-8")
callback = re.search(r"(?m)^def (jni_callback_[0-9]+)\(", source)
callee = re.search(r"(?m)^def (tigr_import_[0-9]+)\(arg0: int, arg1: int\) -> int:", source)
if callback is None or callee is None:
    raise SystemExit("missing int callback or declared two-argument import")

# This fixture models the callback's private frame and supplies the known
# helper behavior for sign-extended i32 arguments. It never accesses process memory.
source = "import sys\n\nfixture_dwords: dict[str, int] = {}\n\n" + source
source = replace_function(source, "memory_read_u32_slot", "    return fixture_dwords[slot]\n")
source = replace_function(source, "memory_write_u32_slot", "    fixture_dwords[slot] = value\n")
source = replace_function(source, callee[1], "    return arg0 - arg1\n")


def signed32(value: int) -> int:
    return (value & 0x7FFFFFFF) - (value & 0x80000000)


edges = [-(2**63), -(2**31), -1, 0, 1, 2**31 - 1, 2**63 - 1]
rng = random.Random(12345)
pairs = list(itertools.product(edges, repeat=2))
pairs.extend((rng.randrange(-(2**63), 2**63), rng.randrange(-(2**63), 2**63)) for _ in range(1024))
source += "\ncases: list[int] = [\n"
for left, right in pairs:
    # Write the minimum i64 as an expression with a representable literal.
    operands = ["(-9223372036854775807 - 1)" if value == -(2**63) else str(value) for value in (left, right)]
    source += f"    {operands[0]}, {operands[1]}, {signed32(left) - signed32(right)},\n"
source += "]\nfor index in range(len(cases) // 3):\n"
source += "    offset: int = index * 3\n"
source += f"    if {callback[1]}(0, 0, cases[offset], cases[offset + 1]) != cases[offset + 2]:\n"
source += "        sys.exit(1)\n"
source += f'print("Callback adapter differential: {len(pairs)} pairs passed")\n'
Path(sys.argv[2]).write_text(source, encoding="utf-8")
