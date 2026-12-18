.text
.macro caller name, target
    .global \name
    .type \name, %function
\name:
    stp x29, x30, [sp, #-16]!
    bl \target
    ldp x29, x30, [sp], #16
    ret
    .size \name, .-\name
.endm

caller arm_scalar_call, arm_xor
caller arm_shifted_call, arm_shifted
caller arm_shift_suite_call, arm_shift_suite
caller arm_flagged_call, arm_flagged
caller arm_add_call, arm_add
caller arm_arithmetic_call, arm_arithmetic
caller arm_word_call, arm_word_mix
caller arm_extended_call, arm_extended
caller arm_narrow_extensions_call, arm_narrow_extensions
caller arm_full_extensions_call, arm_full_extensions
caller arm_word_extensions_call, arm_word_extensions
caller arm_extended_flags_call, arm_extended_flags
caller arm_select_call, arm_select_chain

.global arm_scalar_framed
.type arm_scalar_framed, %function
arm_scalar_framed:
    stp x29, x30, [sp, #-32]!
    mov x29, sp
    orr x0, x0, x1
    bl arm_xor
    nop
    ldp x29, x30, [sp], #32
    ret
.size arm_scalar_framed, .-arm_scalar_framed

.global arm_stack_reader
.type arm_stack_reader, %function
arm_stack_reader:
    stp x29, x30, [sp, #-16]!
    ldr x0, [sp, #8]
    bl arm_xor
    ldp x29, x30, [sp], #16
    ret
.size arm_stack_reader, .-arm_stack_reader

.global arm_mismatched_frame
.type arm_mismatched_frame, %function
arm_mismatched_frame:
    stp x29, x30, [sp, #-16]!
    bl arm_xor
    ldp x29, x30, [sp], #32
    ret
.size arm_mismatched_frame, .-arm_mismatched_frame

.global arm_stale_call
.type arm_stale_call, %function
arm_stale_call:
    stp x29, x30, [sp, #-16]!
    bl arm_xor
    mov x0, x1
    bl arm_xor
    ldp x29, x30, [sp], #16
    ret
.size arm_stale_call, .-arm_stale_call

.global arm_extended_argument
.type arm_extended_argument, %function
arm_extended_argument:
    stp x29, x30, [sp, #-16]!
    add x0, x0, w1, sxtw #2
    bl arm_xor
    ldp x29, x30, [sp], #16
    ret
.size arm_extended_argument, .-arm_extended_argument

.global arm_extended_stack
.type arm_extended_stack, %function
arm_extended_stack:
    stp x29, x30, [sp, #-16]!
    add x0, sp, w1, sxtw #2
    bl arm_xor
    ldp x29, x30, [sp], #16
    ret
.size arm_extended_stack, .-arm_extended_stack

.type arm_xor, %function
arm_xor:
    eor x0, x0, x1
    ret
.size arm_xor, .-arm_xor

.type arm_shifted, %function
arm_shifted:
    eor x0, x0, x1, lsl #1
    ret
.size arm_shifted, .-arm_shifted

.type arm_shift_suite, %function
arm_shift_suite:
    eor x2, x0, x1, lsr #63
    orn x3, x2, x1, asr #63
    eon x4, x3, x1, ror #1
    bic w0, w4, w0, lsl #31
    ret
.size arm_shift_suite, .-arm_shift_suite

.type arm_flagged, %function
arm_flagged:
    ands x0, x0, x1, lsr #1
    ret
.size arm_flagged, .-arm_flagged

.type arm_add, %function
arm_add:
    add x0, x0, x1
    ret
.size arm_add, .-arm_add

.type arm_arithmetic, %function
arm_arithmetic:
    add x2, x0, x1, lsr #63
    sub x2, x2, x1, asr #63
    add x2, x2, #1, lsl #12
    sub x0, x2, #1
    ret
.size arm_arithmetic, .-arm_arithmetic

.type arm_word_mix, %function
arm_word_mix:
    add w2, w0, w1, lsl #1
    sub w0, w2, #1
    ret
.size arm_word_mix, .-arm_word_mix

.type arm_extended, %function
arm_extended:
    add x0, x0, w1, sxtw #2
    ret
.size arm_extended, .-arm_extended

.type arm_narrow_extensions, %function
arm_narrow_extensions:
    add x2, x0, w1, uxtb #1
    sub x2, x2, w1, sxtb #2
    add x2, x2, w1, uxth #3
    sub x0, x2, w1, sxth #4
    ret
.size arm_narrow_extensions, .-arm_narrow_extensions

.type arm_full_extensions, %function
arm_full_extensions:
    add x2, x0, w1, uxtw #4
    sub x2, x2, x1, uxtx #1
    add x0, x2, x1, sxtx #2
    ret
.size arm_full_extensions, .-arm_full_extensions

.type arm_word_extensions, %function
arm_word_extensions:
    add w2, w0, w1, sxtb #4
    sub w0, w2, w1, uxtx #1
    ret
.size arm_word_extensions, .-arm_word_extensions

.type arm_extended_flags, %function
arm_extended_flags:
    adds x0, x0, w1, sxtw #2
    ret
.size arm_extended_flags, .-arm_extended_flags

.global arm_cmp_unsigned
.type arm_cmp_unsigned, %function
arm_cmp_unsigned:
    cmp x0, x1
    add x0, x0, #1
    b.hi .Lunsigned_higher
    eor x0, x0, x1
    ret
.Lunsigned_higher:
    sub x0, x0, #1
    ret
.size arm_cmp_unsigned, .-arm_cmp_unsigned

.global arm_cmp_word_join
.type arm_cmp_word_join, %function
arm_cmp_word_join:
    cmp w0, w1
    b.lt .Ltake_second
    mov w2, w0
    b .Lword_join
.Ltake_second:
    mov w2, w1
.Lword_join:
    mov w0, w2
    ret
.size arm_cmp_word_join, .-arm_cmp_word_join

.global arm_cmp_extended
.type arm_cmp_extended, %function
arm_cmp_extended:
    cmp x0, w1, sxtw #2
    b.eq .Lextended_equal
    mov x0, #0
    ret
.Lextended_equal:
    mov x0, #1
    ret
.size arm_cmp_extended, .-arm_cmp_extended

.global arm_cmp_clobbered
.type arm_cmp_clobbered, %function
arm_cmp_clobbered:
    cmp x0, x1
    adds x2, x0, #1
    b.eq .Lclobbered_equal
    mov x0, #0
    ret
.Lclobbered_equal:
    mov x0, #1
    ret
.size arm_cmp_clobbered, .-arm_cmp_clobbered

.type arm_select_chain, %function
arm_select_chain:
    cmp x0, x1
    csel x2, x0, x1, lt
    csinc x3, x2, x0, ge
    csinv x4, x3, x1, lt
    csneg x5, x4, x1, ge
    eor x0, x2, x3, ror #7
    eor x0, x0, x4, lsl #9
    eor x0, x0, x5, lsr #11
    ret
.size arm_select_chain, .-arm_select_chain

.global arm_select_alias
.type arm_select_alias, %function
arm_select_alias:
    cmp x0, x1
    cinc x2, x0, eq
    cinv x3, x0, lt
    cneg x4, x1, ne
    eor x0, x2, x3, ror #11
    eor x0, x0, x4, lsl #7
    ret
.size arm_select_alias, .-arm_select_alias

.global arm_select_word
.type arm_select_word, %function
arm_select_word:
    cmp w0, w1
    cset w2, hi
    csetm w3, lo
    csinc w4, w0, w1, eq
    eor w0, w4, w3
    eor w0, w0, w2
    ret
.size arm_select_word, .-arm_select_word

.global arm_select_clobbered
.type arm_select_clobbered, %function
arm_select_clobbered:
    cmp x0, x1
    adds x2, x0, #1
    csel x0, x0, x1, eq
    ret
.size arm_select_clobbered, .-arm_select_clobbered

.global arm_select_stale_argument
.type arm_select_stale_argument, %function
arm_select_stale_argument:
    stp x29, x30, [sp, #-16]!
    cmp x0, x1
    adds x2, x0, #1
    csel x0, x0, x1, eq
    bl arm_xor
    ldp x29, x30, [sp], #16
    ret
.size arm_select_stale_argument, .-arm_select_stale_argument

.macro check_call target, left, right, expected
    ldr x0, =\left
    ldr x1, =\right
    bl \target
    ldr x9, =\expected
    cmp x0, x9
    b.ne fail
.endm

.global _start
.type _start, %function
_start:
    mov x0, #6
    mov x1, #3
    bl arm_scalar_call
    cmp x0, #5
    b.ne fail
    mov x0, #0x8000000000000000
    mov x1, #-1
    bl arm_scalar_call
    mov x9, #0x7fffffffffffffff
    cmp x0, x9
    b.ne fail
    mov x0, #0x100000000
    mov x1, #3
    bl arm_scalar_call
    mov x9, #0x100000000
    add x9, x9, #3
    cmp x0, x9
    b.ne fail
    mov x0, #6
    mov x1, #3
    bl arm_scalar_framed
    cmp x0, #4
    b.ne fail
    mov x0, #0x8000000000000000
    mov x1, #-1
    bl arm_scalar_framed
    cbnz x0, fail
    mov x0, #0x100000000
    mov x1, #3
    bl arm_scalar_framed
    mov x9, #0x100000000
    cmp x0, x9
    b.ne fail
    mov x0, #6
    mov x1, #3
    bl arm_shifted_call
    cbnz x0, fail
    mov x0, #0x8000000000000000
    mov x1, #-1
    bl arm_shifted_call
    mov x9, #0x7ffffffffffffffe
    cmp x0, x9
    b.ne fail
    mov x0, #0x100000000
    mov x1, #3
    bl arm_shifted_call
    mov x9, #0x100000000
    add x9, x9, #6
    cmp x0, x9
    b.ne fail
    mov x0, #6
    mov x1, #3
    bl arm_shift_suite_call
    cmp x0, #1
    b.ne fail
    mov x0, #0x8000000000000000
    mov x1, #-1
    bl arm_shift_suite_call
    cmp x0, #1
    b.ne fail
    mov x0, #0x100000000
    mov x1, #3
    bl arm_shift_suite_call
    cmp x0, #1
    b.ne fail
    mov x0, #0
    mov x1, #0x100000000
    bl arm_scalar_call
    mov x9, #0x100000000
    cmp x0, x9
    b.ne fail
    check_call arm_add_call, 9223372036854775807, 1, -9223372036854775808
    check_call arm_add_call, -9223372036854775808, -1, 9223372036854775807
    check_call arm_add_call, 4294967296, 3, 4294967299
    check_call arm_arithmetic_call, 9223372036854775807, 0, -9223372036854771714
    check_call arm_arithmetic_call, -9223372036854775808, -1, -9223372036854771711
    check_call arm_arithmetic_call, 9223372036854771712, 0, 9223372036854775807
    check_call arm_word_call, 4294967295, 1, 0
    check_call arm_word_call, 0, 0, 4294967295
    check_call arm_word_call, 0, 2147483648, 4294967295
    check_call arm_word_call, 2147483648, 0, 2147483647
    check_call arm_extended_call, 6, 3, 18
    check_call arm_extended_call, -9223372036854775808, -1, 9223372036854775804
    check_call arm_extended_call, 0, 4294967296, 0
    check_call arm_extended_call, 11, 4294934657, -130545
    check_call arm_extended_call, 9223372036854775807, 2147483648, 9223372028264841215
    check_call arm_extended_argument, 6, 3, 17
    check_call arm_extended_argument, -9223372036854775808, -1, -9223372036854775805
    check_call arm_extended_argument, 0, 4294967296, 4294967296
    check_call arm_extended_argument, 11, 4294934657, -4294868338
    check_call arm_extended_argument, 9223372036854775807, 2147483648, 9223372026117357567
    check_call arm_narrow_extensions_call, 6, 3, -24
    check_call arm_narrow_extensions_call, -9223372036854775808, -1, -9223372036854250998
    check_call arm_narrow_extensions_call, 0, 4294967296, 0
    check_call arm_narrow_extensions_call, 11, 4294934657, 786177
    check_call arm_narrow_extensions_call, 9223372036854775807, 2147483648, 9223372036854775807
    check_call arm_full_extensions_call, 6, 3, 60
    check_call arm_full_extensions_call, -9223372036854775808, -1, -9223371968135299090
    check_call arm_full_extensions_call, 0, 4294967296, 8589934592
    check_call arm_full_extensions_call, 11, 4294934657, 77308823837
    check_call arm_full_extensions_call, 9223372036854775807, 2147483648, -9223371998200070145
    check_call arm_word_extensions_call, 6, 3, 48
    check_call arm_word_extensions_call, -9223372036854775808, -1, 4294967282
    check_call arm_word_extensions_call, 0, 4294967296, 0
    check_call arm_word_extensions_call, 11, 4294934657, 63257
    check_call arm_word_extensions_call, 9223372036854775807, 2147483648, 4294967295
    check_call arm_cmp_unsigned, 6, 3, 6
    check_call arm_cmp_unsigned, 9223372036854775807, -9223372036854775808, 0
    check_call arm_cmp_unsigned, -1, 0, -1
    check_call arm_cmp_unsigned, -9223372036854775808, 9223372036854775807, -9223372036854775808
    check_call arm_cmp_word_join, 4294967295, 1, 1
    check_call arm_cmp_word_join, 2147483647, 2147483648, 2147483647
    check_call arm_cmp_word_join, 4294967302, 4294967303, 7
    check_call arm_cmp_word_join, -2147483648, -1, 4294967295
    check_call arm_cmp_extended, -4, 4294967295, 1
    check_call arm_cmp_extended, 4, 4294967297, 1
    check_call arm_cmp_extended, 0, 4294967296, 1
    check_call arm_cmp_extended, -1, 4294967295, 0
    check_call arm_select_call, 6, 3, -441352763482306564
    check_call arm_select_call, -1, -9223372036854775808, 9146810843189477887
    check_call arm_select_call, 9223372036854775807, 9223372036854775807, -9146810843189477376
    check_call arm_select_call, 0, 4294967295, 153122387328500224
    check_call arm_select_call, -9223372036854775808, 9223372036854775807, -9002695655113620992
    check_call arm_select_alias, 6, 3, -54043195528446330
    check_call arm_select_alias, -1, -9223372036854775808, 0
    check_call arm_select_alias, 9223372036854775807, 9223372036854775807, -9218868437227405185
    check_call arm_select_alias, 0, 4294967295, 549755813759
    check_call arm_select_alias, -9223372036854775808, 9223372036854775807, 9218868437227405183
    check_call arm_select_word, 6, 3, 5
    check_call arm_select_word, -1, -9223372036854775808, 0
    check_call arm_select_word, 9223372036854775807, 9223372036854775807, 4294967295
    check_call arm_select_word, 0, 4294967295, 4294967295
    check_call arm_select_word, -9223372036854775808, 9223372036854775807, 4294967295
    mov x0, #0
    mov x1, #0x100000000
    bl arm_scalar_framed
    cbnz x0, fail
    mov x0, #0
    mov x1, #0x100000000
    bl arm_shifted_call
    mov x9, #0x200000000
    cmp x0, x9
    b.ne fail
    mov x0, #0
    mov x1, #0x100000000
    bl arm_shift_suite_call
    mov x9, #0x80000000
    cmp x0, x9
    b.ne fail
    mov x0, #0
    b exit
fail:
    mov x0, #1
exit:
    mov x8, #93
    svc #0
.size _start, .-_start
.ltorg
