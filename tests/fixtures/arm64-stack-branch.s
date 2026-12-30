.text

.global branch_stack_sp
.type branch_stack_sp, %function
branch_stack_sp:
    sub sp, sp, #16
    stp x0, x1, [sp]
    b .Lsp_guard
.Lsp_guard:
    cbz w2, .Lsp_zero
    ldr x0, [sp, #8]
    b .Lsp_join
.Lsp_zero:
    ldr x0, [sp]
.Lsp_join:
    add sp, sp, #16
    ret
.size branch_stack_sp, .-branch_stack_sp

.global branch_stack_fp
.type branch_stack_fp, %function
branch_stack_fp:
    stp x29, x30, [sp, #-32]!
    mov x29, sp
    stp x0, x1, [sp, #16]
    cbnz x2, .Lfp_nonzero
    ldr x0, [x29, #24]
    b .Lfp_join
.Lfp_nonzero:
    ldr x0, [x29, #16]
.Lfp_join:
    ldp x29, x30, [sp], #32
    ret
.size branch_stack_fp, .-branch_stack_fp

.macro stack_compare name, register, immediate, condition
    .global \name
    .type \name, %function
\name:
    sub sp, sp, #16
    stp x0, x1, [sp]
    cmp \register, #\immediate
    b.\condition .Ltake\@
    ldr x0, [sp]
    b .Ljoin\@
.Ltake\@:
    ldr x0, [sp, #8]
.Ljoin\@:
    add sp, sp, #16
    ret
    .size \name, .-\name
.endm

stack_compare branch_stack_signed, w2, 7, gt
stack_compare branch_stack_unsigned, x2, 4096, hi

.global branch_stack_cmp_live
.type branch_stack_cmp_live, %function
branch_stack_cmp_live:
    sub sp, sp, #16
    stp x0, x1, [sp]
    cmp x2, x0
    ldr x0, [sp, #8]
    b.lt .Llive_take
    ldr x0, [sp]
    b .Llive_join
.Llive_take:
    ldr x0, [sp, #8]
.Llive_join:
    add sp, sp, #16
    ret
.size branch_stack_cmp_live, .-branch_stack_cmp_live

.macro replay name, output
    ldp x0, x1, [sp]
    ldr x2, [sp, #16]
    bl \name
    cmp sp, x20
    b.ne .Lerror
    str x0, [sp, #\output]
.endm

// Each stdin record has three little-endian i64 arguments.
// Stdout contains five little-endian i64 results in declaration order.
.global _start
.type _start, %function
_start:
    sub sp, sp, #64
    mov x20, sp
.Lnext:
    mov x19, #0
.Lread:
    mov x0, #0
    add x1, sp, x19
    mov x2, #24
    sub x2, x2, x19
    mov x8, #63
    svc #0
    cmp x0, #0
    b.lt .Lread_error
    b.eq .Leof
    add x19, x19, x0
    cmp x19, #24
    b.lo .Lread

    replay branch_stack_sp, 24
    replay branch_stack_fp, 32
    replay branch_stack_signed, 40
    replay branch_stack_unsigned, 48
    replay branch_stack_cmp_live, 56

    mov x19, #0
.Lwrite:
    mov x0, #1
    add x1, sp, #24
    add x1, x1, x19
    mov x2, #40
    sub x2, x2, x19
    mov x8, #64
    svc #0
    cmp x0, #0
    b.le .Lwrite_error
    add x19, x19, x0
    cmp x19, #40
    b.lo .Lwrite
    b .Lnext
.Lread_error:
    cmn x0, #4
    b.eq .Lread
    b .Lerror
.Lwrite_error:
    cmn x0, #4
    b.eq .Lwrite
    b .Lerror
.Leof:
    cbnz x19, .Lerror
    mov x0, #0
    b .Lexit
.Lerror:
    mov x0, #1
.Lexit:
    add sp, x20, #64
    mov x8, #93
    svc #0
.size _start, .-_start

.section .note.GNU-stack,"",%progbits
