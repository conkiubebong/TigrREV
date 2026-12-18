.text

.global dispatch_fixture
.type dispatch_fixture, %function
dispatch_fixture:
    adr x8, dispatch_target
    neg x2, x0
    eor x3, x0, x2
    and x4, x2, x0
    add x8, x8, x3
    add x8, x8, x4, lsl #1
    br x8
.size dispatch_fixture, .-dispatch_fixture

.global dispatch_target
.type dispatch_target, %function
dispatch_target:
    add x0, x0, #1
    ret
.size dispatch_target, .-dispatch_target

.global _start
.type _start, %function
_start:
    adr x19, inputs
    adr x20, inputs_end
.Lnext:
    ldr x0, [x19], #8
    add x21, x0, #1
    bl dispatch_fixture
    cmp x0, x21
    b.ne .Lfail
    cmp x19, x20
    b.lo .Lnext
    mov x0, #0
    b .Lexit
.Lfail:
    mov x0, #1
.Lexit:
    mov x8, #93
    svc #0
.size _start, .-_start

.section .rodata
.p2align 3
inputs:
    .quad 0, 1, -1, 0x7fffffffffffffff, 0x8000000000000000, 0x89abcdef01234567
inputs_end:

.section .note.GNU-stack,"",%progbits
