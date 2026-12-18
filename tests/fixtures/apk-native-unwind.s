.text
.type unnamed_add, %function
unnamed_add:
    .cfi_startproc
    add w0, w0, #7
    ret
    .cfi_endproc
.size unnamed_add, .-unnamed_add

.p2align 4
.type oversized, %function
oversized:
    .cfi_startproc
    .space 16384
    ret
    .cfi_endproc
.size oversized, .-oversized
.section .note.GNU-stack,"",%progbits
