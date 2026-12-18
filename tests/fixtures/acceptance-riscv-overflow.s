# Replay with scripts/test-riscv-reconstruction.ps1.
# Keep these four entry points in order for the runner's disassembly windows.
.text
.option norvc
.global rv_overflow_add
.type rv_overflow_add, @function
rv_overflow_add:
    add a0, a0, a1
    ret
.size rv_overflow_add, .-rv_overflow_add

.global rv_overflow_addi_positive
.type rv_overflow_addi_positive, @function
rv_overflow_addi_positive:
    addi a0, a0, 1
    ret
.size rv_overflow_addi_positive, .-rv_overflow_addi_positive

.global rv_overflow_addi_negative
.type rv_overflow_addi_negative, @function
rv_overflow_addi_negative:
    addi a0, a0, -1
    ret
.size rv_overflow_addi_negative, .-rv_overflow_addi_negative

.global rv_overflow_sub
.type rv_overflow_sub, @function
rv_overflow_sub:
    sub a0, a0, a1
    ret
.size rv_overflow_sub, .-rv_overflow_sub

.macro check function, left, expected, right=
    li a0, \left
    .ifnb \right
        li a1, \right
    .endif
    call \function
    li t0, \expected
    bne a0, t0, .Lfail
.endm

.global _start
.type _start, @function
_start:
    check rv_overflow_add, 9223372036854775807, -9223372036854775808, 1
    check rv_overflow_add, -9223372036854775808, 9223372036854775807, -1
    check rv_overflow_add, 4294967296, 4294967303, 7

    check rv_overflow_addi_positive, 9223372036854775807, -9223372036854775808
    check rv_overflow_addi_positive, 9223372036854775806, 9223372036854775807

    check rv_overflow_addi_negative, -9223372036854775808, 9223372036854775807
    check rv_overflow_addi_negative, -9223372036854775807, -9223372036854775808

    check rv_overflow_sub, 9223372036854775807, -9223372036854775808, -1
    check rv_overflow_sub, -9223372036854775808, 9223372036854775807, 1
    check rv_overflow_sub, 4294967296, 4294967289, 7

    li a0, 0
    j .Lexit
.Lfail:
    li a0, 1
.Lexit:
    li a7, 93
    ecall
.size _start, .-_start
