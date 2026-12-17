.text
.globl fixture_entry
.type fixture_entry,@function
fixture_entry:
    call fixture_direct@PLT
    mov fixture_shared@GOTPCREL(%rip), %rax
    call fixture_shared@PLT
    ret
.size fixture_entry,.-fixture_entry
.section .note.GNU-stack,"",@progbits
