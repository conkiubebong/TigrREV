.text
.global rv_shift
.type rv_shift, @function
rv_shift:
    slliw a3, a0, 31
    srliw a4, a1, 31
    sraiw a5, a2, 31
    c.slli a0, 63
    c.srli a1, 63
    c.srai a2, 63
    xor a0, a0, a1
    xor a0, a0, a2
    xor a0, a0, a3
    xor a0, a0, a4
    xor a0, a0, a5
    c.jr ra
.size rv_shift, .-rv_shift

.macro check_shift left, logical, arithmetic, expected
    li a0, \left
    li a1, \logical
    li a2, \arithmetic
    call rv_shift
    li t0, \expected
    bne a0, t0, .Lfail
.endm

.global _start
.type _start, @function
_start:
    check_shift 0, 0, 0, 0
    check_shift 1, 0, 0, 9223372034707292160
    check_shift -1, 0, 0, 9223372034707292160
    check_shift 2, 0, 0, 0
    check_shift 0, -9223372036854775808, 0, 1
    check_shift 0, 2147483648, 0, 1
    check_shift 0, 0, -9223372036854775808, -1
    check_shift 0, 0, 2147483648, -1
    check_shift 0, 0, -9223372034707292160, 0
    li a0, 0
    j .Lexit
.Lfail:
    li a0, 1
.Lexit:
    li a7, 93
    ecall
.size _start, .-_start
