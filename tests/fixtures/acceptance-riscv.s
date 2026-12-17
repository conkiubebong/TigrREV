.text
.global riscv_sample
.type riscv_sample, @function
riscv_sample:
    .option push
    .option rvc
    c.nop
    .option norvc
    add a0, a0, a1
    sd a0, 0(a2)
    ld a0, 0(a2)
    ret
    .option pop
.size riscv_sample, .-riscv_sample

.global riscv_mixed
.type riscv_mixed, @function
riscv_mixed:
    .option push
    .option rvc
    c.li a0, 7
    c.addi a0, -3
    c.mv a1, a0
    c.add a0, a1
    .option norvc
    addi a0, a0, 32
    .option rvc
    c.jr ra
    .option pop
.size riscv_mixed, .-riscv_mixed
