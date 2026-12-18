.text

.macro pair_function name, first, second, load, destination, offset
    .global \name
    .type \name, %function
\name:
    sub sp, sp, #32
    stp \first, \second, [sp, #16]
    \load \destination, [sp, #\offset]
    add sp, sp, #32
    ret
    .size \name, .-\name
.endm

pair_function pair_x_first, x0, x1, ldr, x0, 16
pair_function pair_x_second, x0, x1, ldr, x0, 24
pair_function pair_w_first, w0, w1, ldr, w0, 16
pair_function pair_w_second, w0, w1, ldr, w0, 20
pair_function pair_w_second_signed_half, w0, w1, ldrsh, x0, 22

.macro pair_result function, offset
    ldp x0, x1, [sp]
    bl \function
    str x0, [sp, #\offset]
.endm

// Linux stdin takes two little-endian i64 arguments per record.
// Stdout returns five little-endian i64 results in leaf declaration order.
// Replay with tests/fixtures/verify-arm64-stack-pair.py.
.global _start
.type _start, %function
_start:
    sub sp, sp, #64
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

    pair_result pair_x_first, 16
    pair_result pair_x_second, 24
    pair_result pair_w_first, 32
    pair_result pair_w_second, 40
    pair_result pair_w_second_signed_half, 48

    mov x19, #0
.Lwrite:
    mov x0, #1
    add x1, sp, #16
    add x1, x1, x19
    mov x2, #40
    sub x2, x2, x19
    mov x8, #64
    svc #0
    cmp x0, #0
    b.le .Lwrite_error
    add x19, x19, x0
    cmp x19, #40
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
.Leof:
    cbz x19, .Lexit
    mov x0, #2                 // Truncated input record.
.Lexit:
    add sp, sp, #64
    mov x8, #93
    svc #0
.size _start, .-_start

.section .note.GNU-stack,"",%progbits
