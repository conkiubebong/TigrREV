.text
.global rv_equal
.type rv_equal, @function
rv_equal:
    beq a0, a1, 1f
    addi a0, a0, -5
    ret
1:
    addi a0, a0, 7
    ret
.size rv_equal, .-rv_equal

.global _start
.type _start, @function
_start:
    li a0, -12
    li a1, -12
    call rv_equal
    li t0, -5
    bne a0, t0, 1f
    li a0, 41
    li a1, 42
    call rv_equal
    li t0, 36
    bne a0, t0, 1f
    li a0, 0
    j 2f
1:
    li a0, 1
2:
    li a7, 93
    ecall
.size _start, .-_start
