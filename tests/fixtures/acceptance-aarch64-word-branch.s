.text
.global arm64_cbz_word
.type arm64_cbz_word, %function
arm64_cbz_word:
    cbz w0, 1f
    mov x0, #2
    ret
1:
    mov x0, #1
    ret
.size arm64_cbz_word, .-arm64_cbz_word

.global arm64_cbnz_word
.type arm64_cbnz_word, %function
arm64_cbnz_word:
    cbnz w0, 1f
    mov x0, #1
    ret
1:
    mov x0, #2
    ret
.size arm64_cbnz_word, .-arm64_cbnz_word

.global _start
.type _start, %function
_start:
    mov x0, #0x100000000
    bl arm64_cbz_word
    cmp x0, #1
    b.ne 1f
    mov x0, #0x100000000
    movk x0, #1
    bl arm64_cbz_word
    cmp x0, #2
    b.ne 1f
    mov x0, #0x100000000
    bl arm64_cbnz_word
    cmp x0, #1
    b.ne 1f
    mov x0, #0x100000000
    movk x0, #1
    bl arm64_cbnz_word
    cmp x0, #2
    b.ne 1f
    mov x0, #0
    b 2f
1:
    mov x0, #1
2:
    mov x8, #93
    svc #0
.size _start, .-_start
