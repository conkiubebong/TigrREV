.text
.global rv_guarded_loop
.type rv_guarded_loop, @function
rv_guarded_loop:
    beq a1, zero, .Lempty
    mv a4, a1
    li a1, 0
.Lloop:
    addw a1, a1, a0
    addi a4, a4, -1
    bne a4, zero, .Lloop
    j .Ljoin
.Lempty:
    li a1, 0
.Ljoin:
    mv a0, a1
    ret
.size rv_guarded_loop, .-rv_guarded_loop

.macro check value, count, expected
    li a0, \value
    li a1, \count
    call rv_guarded_loop
    li t0, \expected
    bne a0, t0, .Lfail
.endm

.global _start
.type _start, @function
_start:
    check -7, 0, 0
    check -7, 1, -7
    check 19, 128, 2432
    check 2147483647, 2, -2
    check 1073741824, 2, -2147483648
    li a0, 0
    j .Lexit
.Lfail:
    li a0, 1
.Lexit:
    li a7, 93
    ecall
.size _start, .-_start
