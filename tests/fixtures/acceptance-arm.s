.syntax unified
.arch armv7-a
.text
.arm
.global arm_sample
.type arm_sample, %function
arm_sample:
    mov r0, #7
    cmp r0, #7
    bne 1f
    bx lr
1:
    mov r0, #0
    bx lr
.size arm_sample, .-arm_sample

.thumb
.global thumb_sample
.type thumb_sample, %function
.thumb_func
thumb_sample:
    nop
    bl 2f
    bx lr
2:
    cmp r0, #7
    bx lr
.size thumb_sample, .-thumb_sample
