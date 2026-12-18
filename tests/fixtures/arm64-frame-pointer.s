.text

.global fp_mix
.type fp_mix, %function
fp_mix:
.ifdef displaced_frame
    sub sp, sp, #32
    stp x29, x30, [sp, #16]
    add x29, sp, #16
    str x0, [sp]
    stur x1, [x29, #-8]
    ldur x0, [x29, #-16]
    ldr x1, [sp, #8]
.else
    stp x29, x30, [sp, #-32]!
    mov x29, sp
    str x0, [sp, #16]
    str x1, [x29, #24]
    ldr x0, [x29, #16]
    ldr x1, [sp, #24]
.endif
    sub x0, x0, x1
    mov x30, #0                // The epilogue must recover the live return link.
.ifdef displaced_frame
    ldp x29, x30, [sp, #16]
    add sp, sp, #32
.else
    ldp x29, x30, [sp], #32
.endif
    ret
.size fp_mix, .-fp_mix

.global fp_narrow_half
.type fp_narrow_half, %function
fp_narrow_half:
.ifdef displaced_frame
    sub sp, sp, #32
    stp x29, x30, [sp, #16]
    add x29, sp, #16
    stur x0, [x29, #-16]
    ldrsh x0, [sp, #4]
    ldp x29, x30, [sp, #16]
    add sp, sp, #32
.else
    stp x29, x30, [sp, #-32]!
    mov x29, sp
    str x0, [x29, #16]
    ldrsh x0, [sp, #20]
    ldp x29, x30, [sp], #32
.endif
    ret
.size fp_narrow_half, .-fp_narrow_half

.macro frame_result function, offset
    ldp x0, x1, [sp]
    adr x21, .Lreturned\@
    bl \function
.Lreturned\@:
    cmp sp, x20
    b.ne .Lbad_frame
    cmp x29, x22
    b.ne .Lbad_frame
    cmp x30, x21
    b.ne .Lbad_frame
    str x0, [sp, #\offset]
.endm

// Linux stdin takes two little-endian i64 arguments per record.
// Stdout returns fp_mix then fp_narrow_half, each as a little-endian i64.
// Replay with tests/fixtures/verify-arm64-frame-pointer.py.
.global _start
.type _start, %function
_start:
    sub sp, sp, #32
    mov x20, sp
    mov x22, #0x2929
    movk x22, #0xfeed, lsl #48
    mov x29, x22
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

    frame_result fp_mix, 16
    frame_result fp_narrow_half, 24

    mov x19, #0
.Lwrite:
    mov x0, #1
    add x1, sp, #16
    add x1, x1, x19
    mov x2, #16
    sub x2, x2, x19
    mov x8, #64
    svc #0
    cmp x0, #0
    b.le .Lwrite_error
    add x19, x19, x0
    cmp x19, #16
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
    mov x0, #3                 // A leaf did not restore SP, FP, or LR.
    b .Lexit
.Leof:
    cbz x19, .Lexit
    mov x0, #2                 // Truncated input record.
.Lexit:
    add sp, x20, #32
    mov x8, #93
    svc #0
.size _start, .-_start

.section .note.GNU-stack,"",%progbits
