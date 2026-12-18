"""Point PE32+ data directory 13 at the two descriptors at the start of .didat."""
import struct
import sys
from pathlib import Path

source, output = map(Path, sys.argv[1:])
image = bytearray(source.read_bytes())
pe = struct.unpack_from("<I", image, 0x3C)[0]
assert image[pe:pe + 4] == b"PE\0\0"
machine, count = struct.unpack_from("<HH", image, pe + 4)
assert machine == 0x8664
optional_size = struct.unpack_from("<H", image, pe + 20)[0]
optional = pe + 24
directory = optional + 112 + 13 * 8
assert struct.unpack_from("<H", image, optional)[0] == 0x20B
assert struct.unpack_from("<I", image, optional + 108)[0] > 13
assert directory + 8 <= optional + optional_size
assert struct.unpack_from("<II", image, directory) == (0, 0)

section_table = optional + optional_size
for index in range(count):
    section = section_table + index * 40
    if image[section:section + 8].rstrip(b"\0") != b".didat":
        continue
    virtual_size, rva, raw_size, raw = struct.unpack_from("<IIII", image, section + 8)
    descriptor_size = 64
    assert min(virtual_size, raw_size) >= descriptor_size
    assert raw + raw_size <= len(image)
    attrs, dll, module, iat, int_rva, bound, unload, stamp = struct.unpack_from("<8I", image, raw)
    assert (attrs, bound, unload, stamp) == (1, 0, 0, 0)
    assert all(rva + descriptor_size <= field < rva + virtual_size for field in (dll, module, iat, int_rva))
    assert image[raw + 32:raw + descriptor_size] == bytes(32)
    struct.pack_into("<II", image, directory, rva, descriptor_size)
    output.write_bytes(image)
    print(f"Delay directory: RVA 0x{rva:x}, size 0x{descriptor_size:x}")
    break
else:
    raise SystemExit("missing .didat section")
