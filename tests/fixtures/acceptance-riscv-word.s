.text
.global rv_word
.type rv_word, @function
rv_word:
    addw t0, a0, a1
    subw a2, a0, a1
    addiw a3, a1, -17
    c.addw a2, a3
    c.addiw a2, 31
    xor a0, t0, a2
    xori a0, a0, -6
    c.jr ra
.size rv_word, .-rv_word

.global _start
.type _start, @function
_start:
    li a0, 0
    li a1, 0
    call rv_word
    li t0, -12
    bne a0, t0, .Lfail
    li a0, 9223372036854775807
    li a1, -9223372036854775808
    call rv_word
    li t0, 8
    bne a0, t0, .Lfail
    li a0, -9223372036854775808
    li a1, 9223372036854775807
    call rv_word
    li t0, 11
    bne a0, t0, .Lfail
    li a0, 0
    li a1, 2147483647
    call rv_word
    li t0, -2147483637
    bne a0, t0, .Lfail
    li a0, 0
    j .Lexit
.Lfail:
    li a0, 1
.Lexit:
    li a7, 93
    ecall
.size _start, .-_start
