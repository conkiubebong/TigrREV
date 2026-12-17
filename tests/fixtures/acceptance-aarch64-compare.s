.text
.global arm64_signed_less
.type arm64_signed_less, %function
arm64_signed_less:
    cmp x0, x1
    b.lt 1f
    mov x0, #0
    ret
1:
    mov x0, #1
    ret
.size arm64_signed_less, .-arm64_signed_less

.global _start
.type _start, %function
_start:
    movz x0, #0x8000, lsl #48
    mov x1, #-1
    lsr x1, x1, #1
    bl arm64_signed_less
    cmp x0, #1
    b.ne 1f
    mov x0, #-1
    lsr x0, x0, #1
    movz x1, #0x8000, lsl #48
    bl arm64_signed_less
    cmp x0, #0
    b.ne 1f
    mov x0, #-17
    mov x1, #-17
    bl arm64_signed_less
    cmp x0, #0
    b.ne 1f
    mov x0, #0
    b 2f
1:
    mov x0, #1
2:
    mov x8, #93
    svc #0
.size _start, .-_start
