.text

.ifndef replay_only

.macro load_x_lane name, result:vararg
    .global \name
    .type \name, %function
\name:
    sub sp, sp, #32
    stp x0, x1, [sp, #16]
    ldp x1, x0, [sp, #16]
    \result
    add sp, sp, #32
    ret
    .size \name, .-\name
.endm

load_x_lane pair_load_x_first, mov x0, x1
load_x_lane pair_load_x_second

.global pair_load_x_cross
.type pair_load_x_cross, %function
pair_load_x_cross:
    sub sp, sp, #32
    str x0, [sp, #16]
    str x1, [sp, #24]
    // Both loaded destinations name registers whose old values backed the slots.
    ldp x1, x0, [sp, #16]
    sub x0, x0, x1
    add sp, sp, #32
    ret
.size pair_load_x_cross, .-pair_load_x_cross

.macro load_w_lane name, result:vararg
    .global \name
    .type \name, %function
\name:
    sub sp, sp, #32
    str x0, [sp, #16]
    // Both lanes come from the same spill, even though W0 overwrites X0.
    ldp w0, w1, [sp, #16]
    \result
    add sp, sp, #32
    ret
    .size \name, .-\name
.endm

load_w_lane pair_load_w_low
load_w_lane pair_load_w_high, mov x0, x1

.endif
.ifndef leaves_only

.macro pair_result function, offset
    ldp x0, x1, [sp]
    bl \function
    str x0, [sp, #\offset]
.endm

// Linux stdin takes two little-endian i64 arguments per record.
// Stdout returns five little-endian i64 results in leaf declaration order.
// Replay with tests/fixtures/verify-arm64-stack-pair-load.py.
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

    pair_result pair_load_x_first, 16
    pair_result pair_load_x_second, 24
    pair_result pair_load_x_cross, 32
    pair_result pair_load_w_low, 40
    pair_result pair_load_w_high, 48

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
.endif

.section .note.GNU-stack,"",%progbits
