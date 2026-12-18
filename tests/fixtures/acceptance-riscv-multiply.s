# Assemble with riscv64-linux-gnu-as -march=rv64g and link statically.
# For RV32, assemble with -march=rv32g --defsym RV32=1 and link with -m elf32lriscv.
# Replay with tests/fixtures/verify-riscv-multiply.py.
.text
.option norvc
.ifdef RV32
    .equ WORD_BYTES, 4
    .equ RESULT_COUNT, 4
.else
    .equ WORD_BYTES, 8
    .equ RESULT_COUNT, 5
.endif
.equ INPUT_BYTES, 2 * WORD_BYTES
.equ OUTPUT_BYTES, RESULT_COUNT * WORD_BYTES

.macro multiply_function opcode
    .global rv_\opcode
    .type rv_\opcode, @function
rv_\opcode:
    \opcode a0, a0, a1
    ret
    .size rv_\opcode, .-rv_\opcode
.endm

multiply_function mul
multiply_function mulh
multiply_function mulhsu
multiply_function mulhu
.ifndef RV32
multiply_function mulw
.endif

.macro replay opcode, slot
    .ifdef RV32
        lw a0, 0(sp)
        lw a1, WORD_BYTES(sp)
        call rv_\opcode
        sw a0, (INPUT_BYTES + \slot * WORD_BYTES)(sp)
    .else
        ld a0, 0(sp)
        ld a1, WORD_BYTES(sp)
        call rv_\opcode
        sd a0, (INPUT_BYTES + \slot * WORD_BYTES)(sp)
    .endif
.endm

# Linux stdin takes two little-endian XLEN operands per record.
# Stdout returns XLEN results in the declaration order above.
.global _start
.type _start, @function
_start:
    addi sp, sp, -64
.Lnext:
    li s0, 0
.Lread:
    li a0, 0
    add a1, sp, s0
    li a2, INPUT_BYTES
    sub a2, a2, s0
    li a7, 63
    ecall
    beqz a0, .Leof
    bltz a0, .Lread_error
    add s0, s0, a0
    li t0, INPUT_BYTES
    bltu s0, t0, .Lread

    replay mul, 0
    replay mulh, 1
    replay mulhsu, 2
    replay mulhu, 3
    .ifndef RV32
    replay mulw, 4
    .endif

    li s0, 0
.Lwrite:
    li a0, 1
    addi a1, sp, INPUT_BYTES
    add a1, a1, s0
    li a2, OUTPUT_BYTES
    sub a2, a2, s0
    li a7, 64
    ecall
    blez a0, .Lwrite_error
    add s0, s0, a0
    li t0, OUTPUT_BYTES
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
    addi sp, sp, 64
    li a7, 93
    ecall
.size _start, .-_start

.section .note.GNU-stack,"",@progbits
