.text

.macro slice_function name, load, destination, offset
    .global \name
    .type \name, %function
\name:
    sub sp, sp, #16
    str x0, [sp, #8]
    \load \destination, [sp, #\offset]
    add sp, sp, #16
    ret
    .size \name, .-\name
.endm

slice_function slice_byte, ldrb, w0, 9
slice_function slice_half, ldrsh, x0, 10
slice_function slice_word, ldr, w0, 12

.macro slice_result function, offset
    ldr x0, [sp]
    bl \function
    str x0, [sp, #\offset]
.endm

// Each little-endian stdin i64 produces three little-endian stdout i64s.
// Order: slice_byte, slice_half, slice_word. The frame holds one input and
// three outputs. Replay with tests/fixtures/verify-arm64-stack-slice.py.
.global _start
.type _start, %function
_start:
    sub sp, sp, #32
.Lnext:
    mov x19, #0
.Lread:
    mov x0, #0
    add x1, sp, x19
    mov x2, #8
    sub x2, x2, x19
    mov x8, #63
    svc #0
    cmp x0, #0
    b.eq .Leof
    b.lt .Lread_error
    add x19, x19, x0
    cmp x19, #8
    b.lo .Lread

    slice_result slice_byte, 8
    slice_result slice_half, 16
    slice_result slice_word, 24

    mov x19, #0
.Lwrite:
    mov x0, #1
    add x1, sp, #8
    add x1, x1, x19
    mov x2, #24
    sub x2, x2, x19
    mov x8, #64
    svc #0
    cmp x0, #0
    b.le .Lwrite_error
    add x19, x19, x0
    cmp x19, #24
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
    add sp, sp, #32
    mov x8, #93
    svc #0
.size _start, .-_start

.section .note.GNU-stack,"",%progbits
