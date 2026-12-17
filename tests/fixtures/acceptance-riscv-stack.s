.text
.global rv_spill
.type rv_spill, @function
rv_spill:
    addi sp, sp, -16
    sub a0, a1, a0
    sd a0, 8(sp)
    addi a0, a0, 7
    ld a2, 8(sp)
    add a0, a0, a2
    addi sp, sp, 16
    ret
.size rv_spill, .-rv_spill

.global _start
.type _start, @function
_start:
    li a0, 41
    li a1, 42
    call rv_spill
    li t0, 9
    bne a0, t0, 1f
    li a0, 27
    li a1, -2
    call rv_spill
    li t0, -51
    bne a0, t0, 1f
    li a0, 0
    j 2f
1:
    li a0, 1
2:
    li a7, 93
    ecall
.size _start, .-_start
