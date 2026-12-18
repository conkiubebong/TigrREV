.text

.global stable_slots
.type stable_slots, %function
stable_slots:
    sub sp, sp, #32
    str x0, [sp, #8]
    strh w1, [sp, #16]
    ldr x0, [sp, #8]
    add sp, sp, #32
    ret
.size stable_slots, .-stable_slots

.global overlapping_slots
.type overlapping_slots, %function
overlapping_slots:
    sub sp, sp, #32
    str x0, [sp, #8]
    strh w1, [sp, #10]
    ldr x0, [sp, #8]
    add sp, sp, #32
    ret
.size overlapping_slots, .-overlapping_slots

.global rebased_stack
.type rebased_stack, %function
rebased_stack:
    sub sp, sp, #32
    str x1, [sp, #24]
    str x0, [sp, #8]
    add sp, sp, #16
    ldr x0, [sp, #8]
    add sp, sp, #16
    ret
.size rebased_stack, .-rebased_stack

.global post_index_stack
.type post_index_stack, %function
post_index_stack:
    sub sp, sp, #32
    str x0, [sp]
    str x2, [sp, #8]
    str x1, [sp, #16]
    ldp x3, x4, [sp], #16
    ldr x0, [sp]
    add sp, sp, #16
    ret
.size post_index_stack, .-post_index_stack

.global private_slot_sum
.type private_slot_sum, %function
private_slot_sum:
    sub sp, sp, #32
    stur x0, [sp]
    str x1, [sp, #8]
    ldur x2, [sp]
    ldr x3, [sp, #8]
    add x0, x2, x3
    add sp, sp, #32
    ret
.size private_slot_sum, .-private_slot_sum

.global _start
.type _start, %function
_start:
    mov x0, #42
    mov x1, #1
    bl stable_slots
    cmp x0, #42
    b.ne .Lfail

    mov x0, #42
    mov x1, #1
    bl overlapping_slots
    mov x1, #42
    movk x1, #1, lsl #16
    cmp x0, x1
    b.ne .Lfail

    mov x0, #42
    mov x1, #51
    bl rebased_stack
    cmp x0, #51
    b.ne .Lfail

    mov x0, #42
    mov x1, #66
    mov x2, #77
    bl post_index_stack
    cmp x0, #66
    b.ne .Lfail

    mov x0, #42
    mov x1, #51
    bl private_slot_sum
    cmp x0, #93
    b.ne .Lfail
    mov x0, #0
    b .Lexit
.Lfail:
    mov x0, #1
.Lexit:
    mov x8, #93
    svc #0
.size _start, .-_start

.section .note.GNU-stack,"",%progbits
