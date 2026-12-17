.text
.global rv_loop
.type rv_loop, @function
rv_loop:
    mv a4, a2
    li a3, 0
.Lbody:
    mv a5, a0
    mv a0, a1
    mv a1, a5
    addi a3, a3, 1
    bne a3, a4, .Lbody
    sub a0, a0, a1
    ret
.size rv_loop, .-rv_loop

.global rv_loop_pretest
.type rv_loop_pretest, @function
rv_loop_pretest:
    li a1, 0
.Ltest:
    beq a0, zero, .Ldone
    addi a1, a1, 2
    addi a0, a0, -1
    j .Ltest
.Ldone:
    mv a0, a1
    ret
.size rv_loop_pretest, .-rv_loop_pretest

.macro check left, right, iterations, expected
    li a0, \left
    li a1, \right
    li a2, \iterations
    call rv_loop
    li t0, \expected
    bne a0, t0, .Lfail
.endm

.global _start
.type _start, @function
_start:
    check 19, -7, 1, -26
    check 19, -7, 2, 26
    check -100, -20, 5, 80
    check -100, -20, 128, -80
    li a0, 0
    call rv_loop_pretest
    bne a0, zero, .Lfail
    li a0, 1
    call rv_loop_pretest
    li t0, 2
    bne a0, t0, .Lfail
    li a0, 8
    call rv_loop_pretest
    li t0, 16
    bne a0, t0, .Lfail
    li a0, 0
    j .Lexit
.Lfail:
    li a0, 1
.Lexit:
    li a7, 93
    ecall
.size _start, .-_start
