# Assemble with riscv64-linux-gnu-as -march=rv64g and link statically.
# Replay with tests/fixtures/verify-rv64-division.py.
.text
.option norvc

.macro division_function opcode
    .global rv_\opcode
    .type rv_\opcode, @function
rv_\opcode:
    \opcode a0, a0, a1
    ret
    .size rv_\opcode, .-rv_\opcode
.endm

division_function div
division_function divu
division_function rem
division_function remu
division_function divw
division_function divuw
division_function remw
division_function remuw

.macro replay opcode, offset
    ld a0, 0(sp)
    ld a1, 8(sp)
    call rv_\opcode
    sd a0, \offset(sp)
.endm

# Linux stdin takes two little-endian i64s per record (dividend, divisor).
# Stdout returns eight little-endian i64s in the declaration order above.
.global _start
.type _start, @function
_start:
    addi sp, sp, -80
.Lnext:
    li s0, 0
.Lread:
    li a0, 0
    add a1, sp, s0
    li a2, 16
    sub a2, a2, s0
    li a7, 63
    ecall
    beqz a0, .Leof
    bltz a0, .Lread_error
    add s0, s0, a0
    li t0, 16
    bltu s0, t0, .Lread

    replay div, 16
    replay divu, 24
    replay rem, 32
    replay remu, 40
    replay divw, 48
    replay divuw, 56
    replay remw, 64
    replay remuw, 72

    li s0, 0
.Lwrite:
    li a0, 1
    addi a1, sp, 16
    add a1, a1, s0
    li a2, 64
    sub a2, a2, s0
    li a7, 64
    ecall
    blez a0, .Lwrite_error
    add s0, s0, a0
    li t0, 64
    bltu s0, t0, .Lwrite
    j .Lnext

.Lread_error:
    li t0, -4                  # -EINTR
    beq a0, t0, .Lread
    j .Lio_error
.Lwrite_error:
    li t0, -4
    beq a0, t0, .Lwrite
.Lio_error:
    li a0, 1
    j .Lexit
.Leof:
    beqz s0, .Lexit
    li a0, 2                   # Truncated input record.
.Lexit:
    addi sp, sp, 80
    li a7, 93
    ecall
.size _start, .-_start

.section .note.GNU-stack,"",@progbits
