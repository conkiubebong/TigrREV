.text
.globl jni_subtract
.type jni_subtract, @function
jni_subtract:
    mov %rdi, %rax
    sub %rsi, %rax
    ret
.size jni_subtract, .-jni_subtract
.section .note.GNU-stack,"",@progbits
