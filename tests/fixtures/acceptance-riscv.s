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
