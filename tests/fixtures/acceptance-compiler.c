unsigned arithmetic(unsigned left, unsigned right) {
    return (left + right) ^ (left - right);
}

unsigned indexed_load(const volatile unsigned *words, unsigned index) {
    return words[index] + 1u;
}

__attribute__((noinline)) unsigned mix(unsigned value) {
#if defined(TEST_RV64_CALL_EVIDENCE)
    long adjusted = (int)value ^ 5L;
    __asm__("addi %0, %0, 1" : "+r"(adjusted));
    return (unsigned)adjusted;
#else
    return value ^ 5u;
#endif
}

unsigned sum_calls(const volatile unsigned *words, unsigned count) {
    unsigned total = 0;
    for (unsigned i = 0; i < count; ++i)
        total += mix(words[i]);
    return total;
}

#if defined(TEST_RV64_CALL_EVIDENCE)
// Exercise ABI analysis through a copy and an addition after an opaque call.
__asm__(".text\n"
        ".globl call_stale_register\n"
        ".type call_stale_register, @function\n"
        "call_stale_register:\n"
        "addi sp, sp, -16\n"
        "sd ra, 8(sp)\n"
        "jal ra, mix\n"
        "mv t0, a1\n"
        "addi a0, t0, 1\n"
        "jal ra, mix\n"
        "ld ra, 8(sp)\n"
        "addi sp, sp, 16\n"
        "ret\n"
        ".size call_stale_register, .-call_stale_register\n");
#endif
