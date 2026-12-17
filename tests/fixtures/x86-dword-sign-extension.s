.text
.globl fixture_movsxd
.type fixture_movsxd, @function
fixture_movsxd:
    movslq %edi, %rax
    ret
.size fixture_movsxd, .-fixture_movsxd
.section .note.GNU-stack,"",@progbits
