.text
.macro scalar name, constant
    .type \name, %function
\name:
    .cfi_startproc
#ifdef FIXTURE_ARM64
    mov w0, #\constant
    ret
#else
    movl $\constant, %eax
    ret
#endif
    .cfi_endproc
    .size \name, .-\name
.endm

# Both builds share the first virtual address. The second moves by 16 bytes
# in the right build. The final two bodies are intentionally ambiguous.
#ifdef RIGHT_VERSION
    scalar changed, 19
    .space 16
#else
    scalar changed, 11
#endif
    scalar moved, 17
    scalar duplicate_one, 23
    scalar duplicate_two, 23

.section .note.GNU-stack,"",%progbits
