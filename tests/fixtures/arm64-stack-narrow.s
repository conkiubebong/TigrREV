.text

.global narrow_byte
.type narrow_byte, %function
narrow_byte:
    sub sp, sp, #16
    strb w0, [sp, #8]
    ldrb w0, [sp, #8]
    add sp, sp, #16
    ret
.size narrow_byte, .-narrow_byte

.global narrow_half
.type narrow_half, %function
narrow_half:
    sub sp, sp, #16
    sturh w0, [sp, #8]
    ldurh w0, [sp, #8]
    add sp, sp, #16
    ret
.size narrow_half, .-narrow_half

.global narrow_word
.type narrow_word, %function
narrow_word:
    sub sp, sp, #16
    str w0, [sp, #8]
    ldr w0, [sp, #8]
    add sp, sp, #16
    ret
.size narrow_word, .-narrow_word

# Linux runner. Each little-endian i64 on stdin produces three little-endian
# i64s on stdout, in byte, halfword, word order. The frame holds one input
# followed by the three outputs. EOF between records is success.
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

    ldr x0, [sp]
    bl narrow_byte
    str x0, [sp, #8]
    ldr x0, [sp]
    bl narrow_half
    str x0, [sp, #16]
    ldr x0, [sp]
    bl narrow_word
    str x0, [sp, #24]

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
