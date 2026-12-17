.text
.global rv_join
.type rv_join, @function
rv_join:
    beq a0, a1, 1f
    addi a0, a0, -5
    j 2f
1:
    addi a0, a0, 7
    j 2f
2:
    add a0, a0, a1
    ret
.size rv_join, .-rv_join

.global _start
.type _start, @function
_start:
    li a0, -12
    li a1, -12
    call rv_join
    li t0, -17
    bne a0, t0, 1f
    li a0, 41
    li a1, 42
    call rv_join
    li t0, 78
    bne a0, t0, 1f
    li a0, 0
    j 2f
1:
    li a0, 1
2:
    li a7, 93
    ecall
.size _start, .-_start
