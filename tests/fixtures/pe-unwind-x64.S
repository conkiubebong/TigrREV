.text
.macro covered name, value
    .globl \name
    .seh_proc \name
\name:
    subq $40, %rsp
    .seh_stackalloc 40
    .seh_endprologue
    movl $\value, %eax
    addq $40, %rsp
    ret
    .seh_endproc
.endm

covered fixture_entry, 17
.p2align 4
covered fixture_anonymous, 31
