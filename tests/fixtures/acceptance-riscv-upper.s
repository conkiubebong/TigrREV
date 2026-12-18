.text
.option norelax
.option norvc

.globl rv_lui_negative
.type rv_lui_negative, @function
rv_lui_negative:
    lui a0, 0x80000
    ret
.size rv_lui_negative, .-rv_lui_negative

.option rvc
.globl rv_clui_negative
.type rv_clui_negative, @function
rv_clui_negative:
    c.lui a0, 0xfffe0
    c.jr ra
.size rv_clui_negative, .-rv_clui_negative

.option norvc
.globl _start
_start:
    call rv_lui_negative
    li t0, -1
    slli t0, t0, 31
    bne a0, t0, .Lfail
    call rv_clui_negative
    li t0, -1
    slli t0, t0, 17
    bne a0, t0, .Lfail
.Lpc:
    auipc a0, 0xfffff
    lla t0, .Lpc
    li t1, -4096
    add t0, t0, t1
    bne a0, t0, .Lfail
    li a0, 0
    j .Lexit
.Lfail:
    li a0, 1
.Lexit:
    li a7, 93
    ecall

.section .note.GNU-stack,"",@progbits
