.text
.globl _main
_main:
    .cfi_startproc
    .ifdef ARM64
    stp x29, x30, [sp, #-16]!
    .cfi_def_cfa_offset 16
    .cfi_offset w29, -16
    .cfi_offset w30, -8
    mov x29, sp
    .cfi_def_cfa_register w29
    .ifdef CHANGE_MAIN
    mov w0, #1
    .else
    mov w0, #0
    .endif
    ldp x29, x30, [sp], #16
    ret
    .else
    pushq %rbp
    .cfi_def_cfa_offset 16
    .cfi_offset %rbp, -16
    movq %rsp, %rbp
    .cfi_def_cfa_register %rbp
    .ifdef CHANGE_MAIN
    subl %eax, %eax
    .else
    xorl %eax, %eax
    .endif
    popq %rbp
    retq
    .endif
    .cfi_endproc

    .ifdef MOVE_LEAF
    .p2align 5
    .endif
.globl _leaf
_leaf:
    .cfi_startproc
    .ifdef ARM64
    mov w0, #7
    ret
    .else
    movl $7, %eax
    retq
    .endif
    .cfi_endproc

.subsections_via_symbols
