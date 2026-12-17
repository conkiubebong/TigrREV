.text
.global _start
.type _start, @function
_start:
    call riscv_mixed
    xori a0, a0, 40
    snez a0, a0
    li a7, 93
    ecall
.size _start, .-_start
