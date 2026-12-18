"""Compare direct universal analysis with the corresponding thin images."""

import argparse
import re
import subprocess
from pathlib import Path
from struct import pack_into, unpack_from
from tempfile import TemporaryDirectory

from fixtures.macho_universal_fixture import pack_fixture


def check(cli: Path, inputs: Path, artifacts: Path, stripped: bool,
          range_fixtures: Path | None) -> None:
    def run(*args: object, error: str = "") -> list[str]:
        command = [str(cli), *(str(arg) for arg in args)]
        result = subprocess.run(command, capture_output=True, text=True, check=False)
        if error:
            assert result.returncode != 0 and error in result.stdout, (command, result)
        else:
            assert result.returncode == 0, (command, result)
        return result.stdout.splitlines()

    def compare_export(thin: Path, scoped: Path, provenance: str) -> None:
        thin_lines = thin.read_text(encoding="utf-8").splitlines()
        scoped_lines = scoped.read_text(encoding="utf-8").splitlines()
        assert scoped_lines == ["# " + provenance, *thin_lines], scoped

    slices = [inputs / "x86_64.macho", inputs / "arm64.macho"]
    images = [path.read_bytes() for path in slices]
    for wide in (False, True):
        table_bits = 64 if wide else 32
        universal = artifacts / f"universal{table_bits}.macho"
        packed = pack_fixture(images, wide)
        universal.write_bytes(packed)
        inventory = run("inspect", universal)
        assert f"table_bits={table_bits}" in inventory
        for index, (thin, machine) in enumerate(zip(slices, ("x86-64", "arm64"))):
            prefix = ("--slice", index)
            stem = f"fat{table_bits}-{index}"
            info = run("inspect", thin)
            entry = next(line.split("=")[1] for line in info if line.startswith("entry="))
            section = next(line for line in info if line.startswith("section=__TEXT,__text "))
            address, offset = re.search(r"address=(\d+).*file=(\d+) ", section).groups()
            provenance = next(line for line in inventory if line.startswith(f"slice={index} "))
            assert f"machine={machine} " in provenance
            assert f"offset={packed.index(images[index])} " in provenance
            assert f"size={thin.stat().st_size} " in provenance
            commands = [
                ("inspect", ()),
                ("symbols", ()),
                ("function-starts", ()),
                ("function-starts", ("--page", 0, 1)),
                ("disasm", (offset, 3, address)),
                ("analyze", (offset, 3, address)),
                ("analyze-section", ("__TEXT,__text",)),
                ("callgraph", ()),
                ("decompile", (entry,)),
            ]
            if not stripped:
                commands.append(("decompile-name", ("_main",)))
            for command, args in commands:
                assert run(*prefix, command, universal, *args) == [
                    provenance, *run(command, thin, *args)
                ], (stem, command)
            run(*prefix, "function-starts", universal, "--page", 0, 0,
                error="expected a nonnegative page offset and a positive page count")

            thin_source = artifacts / f"{stem}-thin.tg"
            scoped_source = artifacts / f"{stem}-scoped.tg"
            run("export-tigr", thin, entry, thin_source)
            run(*prefix, "export-tigr", universal, entry, scoped_source)
            compare_export(thin_source, scoped_source, provenance)

            thin_index = artifacts / f"{stem}-thin.txt"
            scoped_index = artifacts / f"{stem}-scoped.txt"
            run("export-tigr-index", thin, thin_index, 3)
            run(*prefix, "export-tigr-index", universal, scoped_index, 3)
            thin_manifest = thin_index.read_text(encoding="utf-8")
            if stripped:
                assert len(re.findall(r"^function=.* source=macho-function-start ", thin_manifest,
                                      flags=re.MULTILINE)) == 3, thin_manifest
            expected = thin_manifest.replace(
                str(thin_index), str(scoped_index)
            ).replace(f"input={thin}\n", f"input={universal}\n{provenance}\n")
            assert scoped_index.read_text(encoding="utf-8") == expected, scoped_index
            candidates = list(artifacts.glob(f"{thin_index.name}.*.tg"))
            assert candidates, thin_index
            for candidate in candidates:
                suffix = candidate.name[len(thin_index.name):]
                compare_export(candidate, Path(f"{scoped_index}{suffix}"), provenance)
            run(*prefix, "disasm", universal, thin.stat().st_size, 1,
                error="outside selected Mach-O slice")
            run(*prefix, "analyze", universal, thin.stat().st_size, 1,
                error="outside selected Mach-O slice")

        run("--slice", 2, "symbols", universal, error="invalid Mach-O slice index")
        run("--slice", -1, "symbols", universal, error="invalid Mach-O slice index")
        run("--slice", 0, "inspect", universal, 1, error="either --slice or a positional")
        run("--slice", 0, "version", universal, error="does not support --slice")
        truncated = artifacts / f"truncated{table_bits}.macho"
        truncated.write_bytes(packed[:-1])
        # Even a valid first slice must not be accepted when the sibling's range is invalid.
        run("--slice", 0, "symbols", truncated, error="error=")

    run("--slice", 0, "symbols", slices[0], error="not a Mach-O universal file")

    left = artifacts / "universal32.macho"
    right = artifacts / "reordered64.macho"
    x86_info = run("inspect", slices[0])
    text = next(line for line in x86_info if line.startswith("section=__TEXT,__text "))
    code_offset = int(re.search(r" file=(\d+) ", text).group(1))
    changed_x86 = bytearray(images[0])
    changed_x86[code_offset] ^= 1
    changed_thin = artifacts / "changed-x86.macho"
    changed_thin.write_bytes(changed_x86)
    right.write_bytes(pack_fixture([images[1], bytes(changed_x86)], wide=True))

    def diff_body(lines: list[str]) -> list[str]:
        return [line for line in lines if not line.startswith(("left_slice=", "right_slice="))]

    arm_diff = run("diff", left, right, "--right-slice", 0, "--match-functions",
                   "--left-slice", 1)
    assert "file_content=equal" in arm_diff
    assert any(line.startswith("left_slice=1 machine=arm64 ") for line in arm_diff)
    assert any(line.startswith("right_slice=0 machine=arm64 ") for line in arm_diff)
    assert diff_body(arm_diff) == run("diff", slices[1], slices[1], "--match-functions")

    x86_diff = run("diff", left, right, "--left-slice", 0, "--right-slice", 1)
    assert "file_content=different" in x86_diff
    assert any(line.startswith("section_change=changed name=__TEXT,__text ")
               and line.endswith(" content=different") for line in x86_diff)
    assert diff_body(x86_diff) == run("diff", slices[0], changed_thin)
    assert diff_body(run("diff", left, changed_thin, "--left-slice", 0)) == diff_body(x86_diff)
    assert diff_body(run("diff", slices[0], right, "--right-slice", 1)) == diff_body(x86_diff)

    run("diff", left, right, "--left-slice", 0, "--left-slice", 1, error="repeated diff option")
    run("diff", left, right, "--right-slice", error="missing Mach-O slice index")
    run("diff", left, right, "--right-slice", -1, error="invalid Mach-O slice index")
    run("diff", left, right, "--left-slice", 2, error="error_input=left")
    run("diff", slices[0], artifacts / "truncated64.macho", "--right-slice", 0,
        error="error_input=right")

    if range_fixtures is None:
        return
    for arch, size, immediate_offset, immediate_mask in (
        ("x86_64", 16, 5, 1),
        ("arm64", 20, 4, 0x20),
    ):
        original = range_fixtures / f"{arch}-paths.macho"
        info = run("inspect", original)
        text = next(line for line in info if line.startswith("section=__TEXT,__text "))
        address, file_offset = map(int, re.search(r"address=(\d+).*file=(\d+) ", text).groups())
        symbols = run("symbols", original)
        branch = next(line for line in symbols if line.startswith("symbol=_fixture_branch "))
        branch_address = int(re.search(r" address=(\d+) ", branch).group(1))
        body_offset = file_offset + branch_address - address
        original_bytes = original.read_bytes()
        changed = artifacts / f"{arch}-changed.macho"
        changed_bytes = bytearray(original_bytes)
        changed_bytes[body_offset + immediate_offset] ^= immediate_mask
        changed.write_bytes(changed_bytes)
        changes = run("diff", original, changed)
        branch_change = next(line for line in changes if "name=_fixture_branch " in line)
        assert branch_change.startswith("change=changed ")
        assert f"left_size={size} right_size={size} " in branch_change
        assert "content=different left_size_source=reachable-return right_size_source=reachable-return" in branch_change
        indirect = next(line for line in changes if "name=_fixture_indirect " in line)
        assert "left_size=0 right_size=0 " in indirect and indirect.endswith("content=unavailable")

        renamed = artifacts / f"{arch}-renamed.macho"
        assert original_bytes.count(b"_fixture_branch\0") == 1
        renamed_bytes = bytearray(original_bytes.replace(b"_fixture_branch\0", b"_renamed_branch\0"))
        renamed_bytes[body_offset + size] ^= 1  # Alignment after the last reachable return.
        renamed.write_bytes(renamed_bytes)
        matches = run("diff", original, renamed, "--match-functions")
        match = next(line for line in matches if line.startswith("function_match=identical-bytes "))
        assert "left_name=_fixture_branch right_name=_renamed_branch " in match
        assert match.endswith(f"size={size} left_size_source=reachable-return right_size_source=reachable-return")

        stripped_image = range_fixtures / f"{arch}-paths-stripped.macho"
        stripped_info = run("inspect", stripped_image)
        stripped_section = next(line for line in stripped_info if line.startswith("section=__TEXT,__text "))
        stripped_offset = int(re.search(r" file=(\d+) ", stripped_section).group(1))
        branch_offset = branch_address - address
        stripped_bytes = bytearray(stripped_image.read_bytes())
        stripped_bytes[stripped_offset + branch_offset + immediate_offset] ^= immediate_mask
        stripped_changed = artifacts / f"{arch}-stripped-changed.macho"
        stripped_changed.write_bytes(stripped_bytes)
        anonymous = run("diff", stripped_image, stripped_changed, "--match-functions")
        assert "entries=0" in anonymous and "linker_entries=3" in anonymous
        assert "function_matches=0" in anonymous
        changed_entry = next(line for line in anonymous if line.startswith("linker_entry=different "))
        assert f"section=__TEXT,__text section_offset={branch_offset} " in changed_entry
        assert f"left_size={size} right_size={size} " in changed_entry
        assert changed_entry.endswith("left_size_source=reachable-return right_size_source=reachable-return")
        assert sum(line.startswith("linker_entry=equal ") for line in anonymous) == 1
        unresolved = next(line for line in anonymous if line.startswith("linker_entry=unavailable "))
        assert "left_size=0 right_size=0 " in unresolved
        mixed = run("diff", original, stripped_image)
        assert "linker_entries=3" in mixed
        assert sum(line.startswith("linker_entry=equal ") for line in mixed) == 2
        assert not any(line.startswith("linker_entry=") for line in changes)

        # Remove the right-hand linker evidence while retaining its section bytes.
        without_starts = artifacts / f"{arch}-no-starts.macho"
        image = bytearray(stripped_image.read_bytes())
        command = 32  # mach_header_64
        command_count, = unpack_from("<I", image, 16)
        for _ in range(command_count):
            kind, command_size = unpack_from("<II", image, command)
            if kind == 0x26:  # LC_FUNCTION_STARTS
                pack_into("<I", image, command, 0x7FFFFFFF)
                break
            command += command_size
        else:
            raise AssertionError("range fixture is missing LC_FUNCTION_STARTS")
        without_starts.write_bytes(image)
        unavailable_starts = run("diff", stripped_image, without_starts)
        assert "file_content=different" in unavailable_starts
        assert not any(line.startswith("linker_") for line in unavailable_starts)

        # The assembly aligns each entry to 32 bytes. Move the two local-branch
        # bodies between their established linker slots without altering the table.
        stripped_address = int(re.search(r"address=(\d+) ", stripped_section).group(1))
        first = stripped_offset + branch_offset
        second = first + 32
        source_bytes = stripped_image.read_bytes()
        moved = artifacts / f"{arch}-stripped-moved.macho"
        moved.write_bytes(source_bytes[:first] + source_bytes[second:second + 32]
                          + source_bytes[first:second] + source_bytes[second + 32:])
        assert not any(line.startswith("linker_match=") for line in run("diff", stripped_image, moved))
        moved_comparison = run("diff", stripped_image, moved, "--match-functions")
        expected = (f"linker_match=identical-bytes left_address={stripped_address + branch_offset} "
                    f"right_address={stripped_address + branch_offset + 32} "
                    f"size={size} size_source=reachable-return")
        assert "linker_matches=1" in moved_comparison and expected in moved_comparison
        assert expected in run("diff", original, moved, "--match-functions")

        duplicate = artifacts / f"{arch}-stripped-duplicate.macho"
        duplicate.write_bytes(source_bytes[:second] + source_bytes[first:second] + source_bytes[second + 32:])
        for lhs, rhs in ((stripped_image, duplicate), (duplicate, stripped_image),
                         (original, stripped_image), (stripped_image, stripped_image)):
            assert not any(line.startswith("linker_match=")
                           for line in run("diff", lhs, rhs, "--match-functions"))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("cli", type=Path)
    parser.add_argument("thin_fixture_dir", type=Path)
    parser.add_argument("--stripped", action="store_true",
                        help="expect three linker function starts in each stripped slice")
    parser.add_argument("--range-fixtures", type=Path,
                        help="also compare both named and stripped Mach-O range fixtures")
    args = parser.parse_args()
    work = Path("work")
    work.mkdir(exist_ok=True)
    with TemporaryDirectory(prefix="macho-slice-validation-", dir=work) as directory:
        check(args.cli.resolve(), args.thin_fixture_dir.resolve(),
              Path(directory).resolve(), args.stripped, args.range_fixtures)
    print("Mach-O slice CLI validation passed for FAT32/FAT64, x86-64 and ARM64")
