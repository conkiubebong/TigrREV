.text
.p2align 5
.globl _fixture_branch
_fixture_branch:
#if defined(__aarch64__)
    cbz w0, Lzero
    mov w0, #7
    ret
Lzero:
    mov w0, #3
    ret
#else
    testl %edi, %edi
    je Lzero
    movl $7, %eax
    retq
Lzero:
    movl $3, %eax
    retq
#endif

.p2align 5
.globl _fixture_indirect
_fixture_indirect:
#if defined(__aarch64__)
    cbnz w0, Lindirect
    ret
Lindirect:
    br x1
#else
    testl %edi, %edi
    jne Lindirect
    retq
Lindirect:
    jmp *%rsi
#endif

.p2align 5
.globl _main
_main:
#if defined(__aarch64__)
    mov w0, #0
    ret
#else
    xorl %eax, %eax
    retq
#endif
