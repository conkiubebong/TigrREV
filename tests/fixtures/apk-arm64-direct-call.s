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
caller arm_shift_suite_call, arm_shift_suite
caller arm_flagged_call, arm_flagged

.global arm_scalar_framed
.type arm_scalar_framed, %function
arm_scalar_framed:
    stp x29, x30, [sp, #-32]!
    mov x29, sp
    orr x0, x0, x1
    bl arm_xor
    nop
    ldp x29, x30, [sp], #32
    ret
.size arm_scalar_framed, .-arm_scalar_framed

.global arm_stack_reader
.type arm_stack_reader, %function
arm_stack_reader:
    stp x29, x30, [sp, #-16]!
    ldr x0, [sp, #8]
    bl arm_xor
    ldp x29, x30, [sp], #16
    ret
.size arm_stack_reader, .-arm_stack_reader

.global arm_mismatched_frame
.type arm_mismatched_frame, %function
arm_mismatched_frame:
    stp x29, x30, [sp, #-16]!
    bl arm_xor
    ldp x29, x30, [sp], #32
    ret
.size arm_mismatched_frame, .-arm_mismatched_frame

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

.type arm_shift_suite, %function
arm_shift_suite:
    eor x2, x0, x1, lsr #63
    orn x3, x2, x1, asr #63
    eon x4, x3, x1, ror #1
    bic w0, w4, w0, lsl #31
    ret
.size arm_shift_suite, .-arm_shift_suite

.type arm_flagged, %function
arm_flagged:
    ands x0, x0, x1, lsr #1
    ret
.size arm_flagged, .-arm_flagged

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
    mov x0, #6
    mov x1, #3
    bl arm_scalar_framed
    cmp x0, #4
    b.ne fail
    mov x0, #0x8000000000000000
    mov x1, #-1
    bl arm_scalar_framed
    cbnz x0, fail
    mov x0, #0x100000000
    mov x1, #3
    bl arm_scalar_framed
    mov x9, #0x100000000
    cmp x0, x9
    b.ne fail
    mov x0, #6
    mov x1, #3
    bl arm_shifted_call
    cbnz x0, fail
    mov x0, #0x8000000000000000
    mov x1, #-1
    bl arm_shifted_call
    mov x9, #0x7ffffffffffffffe
    cmp x0, x9
    b.ne fail
    mov x0, #0x100000000
    mov x1, #3
    bl arm_shifted_call
    mov x9, #0x100000000
    add x9, x9, #6
    cmp x0, x9
    b.ne fail
    mov x0, #6
    mov x1, #3
    bl arm_shift_suite_call
    cmp x0, #1
    b.ne fail
    mov x0, #0x8000000000000000
    mov x1, #-1
    bl arm_shift_suite_call
    cmp x0, #1
    b.ne fail
    mov x0, #0x100000000
    mov x1, #3
    bl arm_shift_suite_call
    cmp x0, #1
    b.ne fail
    mov x0, #0
    mov x1, #0x100000000
    bl arm_scalar_call
    mov x9, #0x100000000
    cmp x0, x9
    b.ne fail
    mov x0, #0
    mov x1, #0x100000000
    bl arm_scalar_framed
    cbnz x0, fail
    mov x0, #0
    mov x1, #0x100000000
    bl arm_shifted_call
    mov x9, #0x200000000
    cmp x0, x9
    b.ne fail
    mov x0, #0
    mov x1, #0x100000000
    bl arm_shift_suite_call
    mov x9, #0x80000000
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
