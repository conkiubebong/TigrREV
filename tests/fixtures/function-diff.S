.text

.macro scalar name, constant
    .globl \name
    .type \name, @function
\name:
    leal \constant(%rdi), %eax
    ret
    .size \name, .-\name
.endm

# The right version moves the function, replaces its name, and keeps its bytes.
# The other changed name has a modified immediate. Both versions also contain
# one body that the original exports under two names.
#ifdef RIGHT_VERSION
    .space 16, 0x90
    scalar current_increment, 17
    scalar current_changed, 19
    scalar current_duplicate, 23
#else
    scalar previous_increment, 17
    scalar previous_changed, 11
    scalar previous_duplicate, 23
#endif
    scalar common_increment, 23

.section .note.GNU-stack,"",@progbits
