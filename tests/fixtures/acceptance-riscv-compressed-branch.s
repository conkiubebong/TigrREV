.text
.global rv_compressed_branch
.type rv_compressed_branch, @function
rv_compressed_branch:
    c.beqz a0, .Lzero
    c.li a0, 7
    c.jr ra
.Lzero:
    c.li a0, 9
    c.jr ra
.size rv_compressed_branch, .-rv_compressed_branch

.global _start
.type _start, @function
_start:
    li a0, 0
    call rv_compressed_branch
    li t0, 9
    bne a0, t0, .Lfailed
    li a0, 1
    call rv_compressed_branch
    li t0, 7
    bne a0, t0, .Lfailed
    li a0, -9223372036854775808
    call rv_compressed_branch
    li t0, 7
    bne a0, t0, .Lfailed
    li a0, 0
    j .Lexit
.Lfailed:
    li a0, 1
.Lexit:
    li a7, 93
    ecall
.size _start, .-_start
