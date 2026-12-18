.text

.global signed_byte_x
.type signed_byte_x, %function
signed_byte_x:
    sub sp, sp, #16
    strb w0, [sp, #8]
    ldrsb x0, [sp, #8]
    add sp, sp, #16
    ret
.size signed_byte_x, .-signed_byte_x

.global signed_byte_w
.type signed_byte_w, %function
signed_byte_w:
    sub sp, sp, #16
    sturb w0, [sp, #9]
    ldursb w0, [sp, #9]
    add sp, sp, #16
    ret
.size signed_byte_w, .-signed_byte_w

.global signed_half_x
.type signed_half_x, %function
signed_half_x:
    sub sp, sp, #16
    sturh w0, [sp, #10]
    ldursh x0, [sp, #10]
    add sp, sp, #16
    ret
.size signed_half_x, .-signed_half_x

.global signed_half_w
.type signed_half_w, %function
signed_half_w:
    sub sp, sp, #16
    strh w0, [sp, #8]
    ldrsh w0, [sp, #8]
    add sp, sp, #16
    ret
.size signed_half_w, .-signed_half_w

.global signed_word_x
.type signed_word_x, %function
signed_word_x:
    sub sp, sp, #16
    str w0, [sp, #12]
    ldrsw x0, [sp, #12]
    add sp, sp, #16
    ret
.size signed_word_x, .-signed_word_x

.macro narrow_result function, offset
    ldr x0, [sp]
    bl \function
    str x0, [sp, #\offset]
.endm

// Each little-endian stdin i64 produces five little-endian stdout i64s.
// Order: signed_byte_x, signed_byte_w, signed_half_x, signed_half_w, signed_word_x.
// The stack frame holds the input followed by the five outputs.
.global _start
.type _start, %function
_start:
    sub sp, sp, #48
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

    narrow_result signed_byte_x, 8
    narrow_result signed_byte_w, 16
    narrow_result signed_half_x, 24
    narrow_result signed_half_w, 32
    narrow_result signed_word_x, 40

    mov x19, #0
.Lwrite:
    mov x0, #1
    add x1, sp, #8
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
    add sp, sp, #48
    mov x8, #93
    svc #0
.size _start, .-_start

.section .note.GNU-stack,"",%progbits
