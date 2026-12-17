.text
.global rv_difference
.type rv_difference, @function
rv_difference:
    sub a0, a2, a0
    ret
.size rv_difference, .-rv_difference

.global _start
.type _start, @function
_start:
    li a0, 7
    li a1, 777
    li a2, 40
    call rv_difference
    li t0, 33
    bne a0, t0, 1f
    li a0, -7
    li a1, 8
    li a2, 19
    call rv_difference
    li t0, 26
    bne a0, t0, 1f
    li a0, 100
    li a1, -12
    li a2, -5
    call rv_difference
    li t0, -105
    bne a0, t0, 1f
    li a0, 0
    j 2f
1:
    li a0, 1
2:
    li a7, 93
    ecall
.size _start, .-_start
