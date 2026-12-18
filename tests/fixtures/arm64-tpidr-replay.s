.text

.ifndef replay_runner
.global tls_replay
.type tls_replay, %function
tls_replay:
    mrs x1, tpidr_el0
    eor x0, x0, x1
    ret
.size tls_replay, .-tls_replay
.else
.global _start
.type _start, %function
_start:
    sub sp, sp, #32
    adr x19, inputs
    adr x20, inputs_end
.Lnext:
    ldr x0, [x19], #8
    str x0, [sp]
    mrs x21, tpidr_el0
    cbz x21, .Lfail
    bl tls_replay
    mrs x1, tpidr_el0
    cmp x1, x21
    b.ne .Lfail
    stp x21, x0, [sp, #8]
    mov x22, sp
    mov x23, #24
.Lwrite:
    mov x0, #1
    mov x1, x22
    mov x2, x23
    mov x8, #64
    svc #0
    cmn x0, #4                  // EINTR
    b.eq .Lwrite
    cmp x0, #0
    b.le .Lfail
    add x22, x22, x0
    subs x23, x23, x0
    b.ne .Lwrite
    cmp x19, x20
    b.lo .Lnext
    mov x0, #0
    b .Lexit
.Lfail:
    mov x0, #1
.Lexit:
    add sp, sp, #32
    mov x8, #93
    svc #0
.size _start, .-_start

.section .rodata
.p2align 3
inputs:
    .quad 0, 1, 0xffffffff, 0x8000000000000000
    .quad 0xffffffffffffffff, 0x89abcdef01234567
inputs_end:
.endif

.section .note.GNU-stack,"",%progbits
