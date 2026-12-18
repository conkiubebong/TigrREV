// Assemble with x86_64-w64-mingw32-as and link with pe-ordinal-exports.def.
.text
.globl fixture_ordinal_only
.seh_proc fixture_ordinal_only
fixture_ordinal_only:
    .seh_endprologue
    mov $42, %eax
    ret
.seh_endproc

.p2align 4
.globl fixture_named
.seh_proc fixture_named
fixture_named:
    .seh_endprologue
    mov $7, %eax
    ret
.seh_endproc
