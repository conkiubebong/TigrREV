.text

.global stack_loop_sp
.type stack_loop_sp, %function
stack_loop_sp:
    sub sp, sp, #16
    str x0, [sp]
    eor x0, x0, x0
.Lsp_guard:
    cbz x1, .Lsp_exit
    ldr x2, [sp]
    add x0, x0, x2
    sub x1, x1, #1
    b .Lsp_guard
.Lsp_exit:
    add sp, sp, #16
    ret
.size stack_loop_sp, .-stack_loop_sp

.global stack_loop_fp
.type stack_loop_fp, %function
stack_loop_fp:
    stp x29, x30, [sp, #-32]!
    mov x29, sp
    str x0, [sp, #16]
    eor x0, x0, x0
.Lfp_guard:
    cbz w1, .Lfp_exit
    ldrsh x2, [x29, #20]
    add x0, x0, x2
    sub w1, w1, #1
    b .Lfp_guard
.Lfp_exit:
    ldp x29, x30, [sp], #32
    ret
.size stack_loop_fp, .-stack_loop_fp

.global stack_loop_scratch
.type stack_loop_scratch, %function
stack_loop_scratch:
    sub sp, sp, #16
    str x0, [sp]
    eor x0, x0, x0
.Lscratch_guard:
    cbz x1, .Lscratch_exit
    strh w1, [sp, #8]
    ldr x2, [sp]
    ldrh w3, [sp, #8]
    add x0, x0, x2
    add x0, x0, x3
    sub x1, x1, #1
    b .Lscratch_guard
.Lscratch_exit:
    add sp, sp, #16
    ret
.size stack_loop_scratch, .-stack_loop_scratch

.global stack_loop_fp_scratch
.type stack_loop_fp_scratch, %function
stack_loop_fp_scratch:
    stp x29, x30, [sp, #-32]!
    mov x29, sp
    str x0, [sp, #16]
    eor x0, x0, x0
.Lfp_scratch_guard:
    cbz x1, .Lfp_scratch_exit
    strh w1, [x29, #24]
    ldr x2, [sp, #16]
    ldrh w3, [sp, #24]
    add x0, x0, x2
    sub x0, x0, x3
    sub x1, x1, #1
    b .Lfp_scratch_guard
.Lfp_scratch_exit:
    ldp x29, x30, [sp], #32
    ret
.size stack_loop_fp_scratch, .-stack_loop_fp_scratch

.macro replay name, result, high=0
    ldp x0, x1, [sp]
    .if \high
        orr x1, x1, #0x100000000
    .endif
    bl \name
    cmp sp, x20
    b.ne .Lerror
    cmp x29, x21
    b.ne .Lerror
    str x0, [sp, #\result]
.endm

// Each input contains a little-endian signed value and a nonnegative count.
// Output contains four little-endian i64 results in declaration order.
.global _start
.type _start, %function
_start:
    sub sp, sp, #48
    mov x20, sp
    mov x21, #0x5aa5
    mov x29, x21
.Lnext:
    mov x19, #0
.Lread:
    mov x0, #0
    add x1, sp, x19
    mov x2, #16
    sub x2, x2, x19
    mov x8, #63
    svc #0
    cmp x0, #0
    b.lt .Lread_error
    b.eq .Leof
    add x19, x19, x0
    cmp x19, #16
    b.lo .Lread

    replay stack_loop_sp, 16
    replay stack_loop_fp, 24, 1
    replay stack_loop_scratch, 32
    replay stack_loop_fp_scratch, 40

    mov x19, #0
.Lwrite:
    mov x0, #1
    add x1, sp, #16
    add x1, x1, x19
    mov x2, #32
    sub x2, x2, x19
    mov x8, #64
    svc #0
    cmp x0, #0
    b.le .Lwrite_error
    add x19, x19, x0
    cmp x19, #32
    b.lo .Lwrite
    b .Lnext
.Lread_error:
    cmn x0, #4
    b.eq .Lread
    b .Lerror
.Lwrite_error:
    cmn x0, #4
    b.eq .Lwrite
    b .Lerror
.Leof:
    cbnz x19, .Lerror
    mov x0, #0
    b .Lexit
.Lerror:
    mov x0, #1
.Lexit:
    add sp, x20, #48
    mov x8, #93
    svc #0
.size _start, .-_start

.section .note.GNU-stack,"",%progbits
