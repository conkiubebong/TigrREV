"""Pack two local thin Mach-O fixtures for LLVM and TigrRev comparison."""

import argparse
from pathlib import Path
from struct import pack, unpack_from


def pack_fixture(images: list[bytes], wide: bool) -> bytes:
    magic = 0xCAFEBABF if wide else 0xCAFEBABE
    table = bytearray(pack(">II", magic, len(images)))
    payload = bytearray()
    alignment = 14
    table_size = 8 + len(images) * (32 if wide else 20)
    for image in images:
        thin_magic, cpu, subtype = unpack_from("<III", image)
        if thin_magic != 0xFEEDFACF:
            raise ValueError("fixture requires little-endian 64-bit Mach-O files")
        current = table_size + len(payload)
        padding = (-current) % (1 << alignment)
        offset = current + padding
        if wide:
            table.extend(pack(">IIQQII", cpu, subtype, offset, len(image), alignment, 0))
        else:
            table.extend(pack(">IIIII", cpu, subtype, offset, len(image), alignment))
        payload.extend(bytes(padding))
        payload.extend(image)
    return bytes(table + payload)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("work_dir", type=Path)
    args = parser.parse_args()
    inputs = [(args.work_dir / name).read_bytes() for name in ("x86_64.macho", "arm64.macho")]
    for wide in (False, True):
        output = args.work_dir / ("universal64.macho" if wide else "universal32.macho")
        output.write_bytes(pack_fixture(inputs, wide))
