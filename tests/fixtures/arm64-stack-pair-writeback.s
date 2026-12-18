.text

.global pair_wb_cross
.type pair_wb_cross, %function
pair_wb_cross:
    stp x0, x1, [sp, #-16]!
    ldp x1, x0, [sp], #16
    sub x0, x0, x1
    ret
.size pair_wb_cross, .-pair_wb_cross

.global pair_wb_pre
.type pair_wb_pre, %function
pair_wb_pre:
    stp x0, x1, [sp, #-16]!
    ldr x0, [sp]
    ldr x1, [sp, #8]
    add sp, sp, #16
    eor x0, x0, x1
    ret
.size pair_wb_pre, .-pair_wb_pre

.global pair_wb_post
.type pair_wb_post, %function
pair_wb_post:
    sub sp, sp, #16
    stp x0, x1, [sp]
    ldp x0, x1, [sp], #16
    sub x0, x0, x1
    ret
.size pair_wb_post, .-pair_wb_post

.global pair_wb_word
.type pair_wb_word, %function
pair_wb_word:
    stp w0, w1, [sp, #-16]!
    ldp w1, w0, [sp], #16
    ret
.size pair_wb_word, .-pair_wb_word

.macro pair_result function, offset
    ldp x0, x1, [sp]
    bl \function
    cmp sp, x20
    b.ne .Lbad_frame
    str x0, [sp, #\offset]
.endm

// Linux stdin takes two little-endian i64 arguments per record.
// Stdout returns four little-endian i64 results in leaf declaration order.
// Replay with tests/fixtures/verify-arm64-stack-pair-writeback.py.
.global _start
.type _start, %function
_start:
    sub sp, sp, #48
    mov x20, sp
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
    b.eq .Leof
    b.lt .Lread_error
    add x19, x19, x0
    cmp x19, #16
    b.lo .Lread

    pair_result pair_wb_cross, 16
    pair_result pair_wb_pre, 24
    pair_result pair_wb_post, 32
    pair_result pair_wb_word, 40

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
    cmn x0, #4                 // -EINTR
    b.eq .Lread
    b .Lio_error
.Lwrite_error:
    cmn x0, #4
    b.eq .Lwrite
.Lio_error:
    mov x0, #1
    b .Lexit
.Lbad_frame:
    mov x0, #3                 // A leaf did not restore SP.
    b .Lexit
.Leof:
    cbz x19, .Lexit
    mov x0, #2                 // Truncated input record.
.Lexit:
    add sp, x20, #48
    mov x8, #93
    svc #0
.size _start, .-_start

.section .note.GNU-stack,"",%progbits
