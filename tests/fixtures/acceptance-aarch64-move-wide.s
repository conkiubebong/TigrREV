.text
.global arm64_word_insert
.type arm64_word_insert, %function
arm64_word_insert:
    movk w0, #0, lsl #16
    cbz x0, 1f
    ret
1:
    mov x0, #7
    ret
.size arm64_word_insert, .-arm64_word_insert

.global arm64_word_constant
.type arm64_word_constant, %function
arm64_word_constant:
    movn w0, #0x1234, lsl #16
    movk w0, #0x789a
    ret
.size arm64_word_constant, .-arm64_word_constant

.global arm64_wide_constant
.type arm64_wide_constant, %function
arm64_wide_constant:
    movz x0, #0x8000, lsl #48
    movk x0, #1
    ret
.size arm64_wide_constant, .-arm64_wide_constant

.global _start
.type _start, %function
_start:
    mov x0, #0x100000000
    bl arm64_word_insert
    cmp x0, #7
    b.ne 1f
    mov x0, #0x100000000
    movk x0, #1
    bl arm64_word_insert
    cmp x0, #1
    b.ne 1f
    bl arm64_word_constant
    movz x1, #0xedcb, lsl #16
    movk x1, #0x789a
    cmp x0, x1
    b.ne 1f
    bl arm64_wide_constant
    movz x1, #0x8000, lsl #48
    add x1, x1, #1
    cmp x0, x1
    b.ne 1f
    mov x0, #0
    b 2f
1:
    mov x0, #1
2:
    mov x8, #93
    svc #0
.size _start, .-_start
