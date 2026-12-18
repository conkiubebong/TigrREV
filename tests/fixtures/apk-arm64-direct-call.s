.text
.macro caller name, target
    .global \name
    .type \name, %function
\name:
    stp x29, x30, [sp, #-16]!
    bl \target
    ldp x29, x30, [sp], #16
    ret
    .size \name, .-\name
.endm

caller arm_scalar_call, arm_xor
caller arm_shifted_call, arm_shifted

.global arm_stale_call
.type arm_stale_call, %function
arm_stale_call:
    stp x29, x30, [sp, #-16]!
    bl arm_xor
    mov x0, x1
    bl arm_xor
    ldp x29, x30, [sp], #16
    ret
.size arm_stale_call, .-arm_stale_call

.type arm_xor, %function
arm_xor:
    eor x0, x0, x1
    ret
.size arm_xor, .-arm_xor

.type arm_shifted, %function
arm_shifted:
    eor x0, x0, x1, lsl #1
    ret
.size arm_shifted, .-arm_shifted

.global _start
.type _start, %function
_start:
    mov x0, #6
    mov x1, #3
    bl arm_scalar_call
    cmp x0, #5
    b.ne fail
    mov x0, #0x8000000000000000
    mov x1, #-1
    bl arm_scalar_call
    mov x9, #0x7fffffffffffffff
    cmp x0, x9
    b.ne fail
    mov x0, #0x100000000
    mov x1, #3
    bl arm_scalar_call
    mov x9, #0x100000000
    add x9, x9, #3
    cmp x0, x9
    b.ne fail
    mov x0, #0
    b exit
fail:
    mov x0, #1
exit:
    mov x8, #93
    svc #0
.size _start, .-_start
