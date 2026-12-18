# Replay with scripts/test-riscv-reconstruction.ps1.
# Keep the entry points in order for the runner's two-instruction windows.
.text
.option norvc

.macro shift_function opcode
    .global rv_\opcode
    .type rv_\opcode, @function
rv_\opcode:
    \opcode a0, a0, a1
    ret
    .size rv_\opcode, .-rv_\opcode
.endm

shift_function sll
shift_function srl
shift_function sra
shift_function sllw
shift_function srlw
shift_function sraw

.macro check opcode, value, count, expected
    li a0, \value
    li a1, \count
    call rv_\opcode
    li t0, \expected
    bne a0, t0, .Lfail
.endm

.global _start
.type _start, @function
_start:
    # The first six cases per opcode use 0x8000000080000001.
    # The last two use opposite signs in the low word and full register.
    check sll, -9223372034707292159, 0, -9223372034707292159
    check sll, -9223372034707292159, 31, 4611686020574871552
    check sll, -9223372034707292159, 32, -9223372032559808512
    check sll, -9223372034707292159, 63, -9223372036854775808
    check sll, -9223372034707292159, 64, -9223372034707292159
    check sll, -9223372034707292159, -1, -9223372036854775808
    check sll, 6442450947, 1, 12884901894
    check sll, -9223372036854775805, 1, 6

    check srl, -9223372034707292159, 0, -9223372034707292159
    check srl, -9223372034707292159, 31, 4294967297
    check srl, -9223372034707292159, 32, 2147483648
    check srl, -9223372034707292159, 63, 1
    check srl, -9223372034707292159, 64, -9223372034707292159
    check srl, -9223372034707292159, -1, 1
    check srl, 6442450947, 1, 3221225473
    check srl, -9223372036854775805, 1, 4611686018427387905

    check sra, -9223372034707292159, 0, -9223372034707292159
    check sra, -9223372034707292159, 31, -4294967295
    check sra, -9223372034707292159, 32, -2147483648
    check sra, -9223372034707292159, 63, -1
    check sra, -9223372034707292159, 64, -9223372034707292159
    check sra, -9223372034707292159, -1, -1
    check sra, 6442450947, 1, 3221225473
    check sra, -9223372036854775805, 1, -4611686018427387903

    check sllw, -9223372034707292159, 0, -2147483647
    check sllw, -9223372034707292159, 31, -2147483648
    check sllw, -9223372034707292159, 32, -2147483647
    check sllw, -9223372034707292159, 63, -2147483648
    check sllw, -9223372034707292159, 64, -2147483647
    check sllw, -9223372034707292159, -1, -2147483648
    check sllw, 6442450947, 1, 6
    check sllw, -9223372036854775805, 1, 6

    check srlw, -9223372034707292159, 0, -2147483647
    check srlw, -9223372034707292159, 31, 1
    check srlw, -9223372034707292159, 32, -2147483647
    check srlw, -9223372034707292159, 63, 1
    check srlw, -9223372034707292159, 64, -2147483647
    check srlw, -9223372034707292159, -1, 1
    check srlw, 6442450947, 1, 1073741825
    check srlw, -9223372036854775805, 1, 1

    check sraw, -9223372034707292159, 0, -2147483647
    check sraw, -9223372034707292159, 31, -1
    check sraw, -9223372034707292159, 32, -2147483647
    check sraw, -9223372034707292159, 63, -1
    check sraw, -9223372034707292159, 64, -2147483647
    check sraw, -9223372034707292159, -1, -1
    check sraw, 6442450947, 1, -1073741823
    check sraw, -9223372036854775805, 1, 1

    li a0, 0
    j .Lexit
.Lfail:
    li a0, 1
.Lexit:
    li a7, 93
    ecall
.size _start, .-_start
