.text
.global arm64_difference
.type arm64_difference, %function
arm64_difference:
    sub x0, x2, x0
    cbz x0, 1f
    add x0, x0, #5
    ret
1:
    add x0, x0, #7
    ret
.size arm64_difference, .-arm64_difference

.global _start
.type _start, %function
_start:
    mov x0, #-11
    mov x1, #77
    mov x2, #-11
    bl arm64_difference
    cmp x0, #7
    b.ne 1f
    mov x0, #22
    mov x1, #1
    mov x2, #2
    bl arm64_difference
    cmn x0, #15
    b.ne 1f
    mov x0, #0
    b 2f
1:
    mov x0, #1
2:
    mov x8, #93
    svc #0
.size _start, .-_start
