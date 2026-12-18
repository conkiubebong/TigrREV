.text

.global trace_fixture
.type trace_fixture, %function
trace_fixture:
    stp x29, x30, [sp, #-16]!
    adr x8, observed_callee
    neg x2, x0
    eor x3, x0, x2
    and x4, x2, x0
    add x8, x8, x3
    add x8, x8, x4, lsl #1
    blr x8
    ldp x29, x30, [sp], #16
    ret
.size trace_fixture, .-trace_fixture

.global observed_callee
.type observed_callee, %function
observed_callee:
    sub x0, x30, #4
    adr x1, observed_callee
    ret
.size observed_callee, .-observed_callee

.global _start
.type _start, %function
_start:
    sub sp, sp, #4096
    mov x0, #73
    bl trace_fixture
    stp x0, x1, [sp]
    mov x1, sp
    mov x2, #16
    bl .Lwrite_all

    mov x0, #-100
    adr x1, maps_path
    mov x2, #0
    mov x3, #0
    mov x8, #56
    svc #0
    cmp x0, #0
    b.lt .Lfail
    mov x22, x0
.Lread:
    mov x0, x22
    mov x1, sp
    mov x2, #4096
    mov x8, #63
    svc #0
    cmn x0, #4
    b.eq .Lread
    cbz x0, .Lsuccess
    cmp x0, #0
    b.lt .Lfail
    mov x1, sp
    mov x2, x0
    bl .Lwrite_all
    b .Lread
.Lwrite_all:
    mov x19, x1
    mov x20, x2
.Lwrite:
    mov x0, #1
    mov x1, x19
    mov x2, x20
    mov x8, #64
    svc #0
    cmn x0, #4
    b.eq .Lwrite
    cmp x0, #0
    b.le .Lfail
    add x19, x19, x0
    subs x20, x20, x0
    b.ne .Lwrite
    ret
.Lsuccess:
    mov x0, #0
    b .Lexit
.Lfail:
    mov x0, #1
.Lexit:
    add sp, sp, #4096
    mov x8, #93
    svc #0
.size _start, .-_start

.section .rodata
maps_path:
    .asciz "/proc/self/maps"

.section .note.GNU-stack,"",%progbits
