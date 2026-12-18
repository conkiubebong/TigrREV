// Use x86_64-w64-mingw32-dlltool -m i386:x86-64 -d pe-ordinal-imports.def -l libfixture_peer.a.
// Assemble this file and link the object and import library with -e fixture_entry.
.text
.globl fixture_entry
.seh_proc fixture_entry
fixture_entry:
    sub $40, %rsp
    .seh_stackalloc 40
    .seh_endprologue
    call *__imp_fixture_ordinal_only(%rip)
    add $40, %rsp
    ret
    .seh_endproc

.p2align 4
.globl fixture_call_named
.seh_proc fixture_call_named
fixture_call_named:
    sub $40, %rsp
    .seh_stackalloc 40
    .seh_endprologue
    call *__imp_fixture_named(%rip)
    add $40, %rsp
    ret
    .seh_endproc
