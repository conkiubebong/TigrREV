# Thin Mach-O inspection

`tigrrev inspect FILE` reads little-endian thin Mach-O 32-bit and 64-bit
files. It reports sections as `segment,section` pairs with virtual address
and size, file offset, and file-backed byte count. Zero-fill sections keep
their virtual size with zero file-backed bytes. Sectionless segments such as
`__PAGEZERO` and `__LINKEDIT` appear as segment metadata.

`entry` is the virtual address resolved from `LC_MAIN`. The offset must
point to a unique file-backed instruction section in `__TEXT` and agree with
that section's virtual-to-file mapping. Files without `LC_MAIN` report
`entry=0`. `tigrrev symbols` uses each `nlist` section ordinal and address
to distinguish code and data. Function sizes remain unknown in this table.
Apple documents the section records and load commands in its
[Mach-O loader header](https://github.com/apple-oss-distributions/xnu/blob/main/EXTERNAL_HEADERS/mach-o/loader.h).

Universal Mach-O containers, big-endian images, and entry addresses from
`LC_UNIXTHREAD` are outside this loader's current coverage.

## Compare with LLVM

From the repository root in a shell with Clang, LLD, and LLVM tools available:

```bash
mkdir -p work/macho-sections
for arch in x86_64 arm64; do
    clang --target="$arch-apple-macos11" -O1 -ffreestanding -c \
        tests/fixtures/macho_sections.c -o "work/macho-sections/$arch.o"
    ld64.lld -arch "$arch" -platform_version macos 11.0 11.0 -e _main \
        -o "work/macho-sections/$arch.macho" "work/macho-sections/$arch.o"
    llvm-objdump --macho --private-headers --section-headers --syms \
        "work/macho-sections/$arch.macho"
    ./out/tigrrev-linux inspect "work/macho-sections/$arch.macho"
    ./out/tigrrev-linux symbols "work/macho-sections/$arch.macho"
    ./out/tigrrev-linux analyze-section "work/macho-sections/$arch.macho" "__TEXT,__text"
done
clang --target=i386-apple-macos10.13 -O1 -ffreestanding -c \
    tests/fixtures/macho_sections.c -o work/macho-sections/i386.o
llvm-objdump --macho --section-headers --syms work/macho-sections/i386.o
./out/tigrrev-linux inspect work/macho-sections/i386.o
./out/tigrrev-linux symbols work/macho-sections/i386.o
```

For the linked files, compare the LLVM address of `_main` with TigrRev's
`entry` and the `__TEXT,__text` virtual address and file offset with the
section table. Verify that the constants and zero-filled variables appear as
objects. The i386 file exercises 32-bit section and symbol records, including
a valid code symbol at address zero. Only the x86-64 and ARM64 samples
exercise instruction analysis.
