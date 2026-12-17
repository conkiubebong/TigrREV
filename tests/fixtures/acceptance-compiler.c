unsigned arithmetic(unsigned left, unsigned right) {
    return (left + right) ^ (left - right);
}

unsigned indexed_load(const volatile unsigned *words, unsigned index) {
    return words[index] + 1u;
}

__attribute__((noinline)) unsigned mix(unsigned value) {
    return value ^ 5u;
}

unsigned sum_calls(const volatile unsigned *words, unsigned count) {
    unsigned total = 0;
    for (unsigned i = 0; i < count; ++i)
        total += mix(words[i]);
    return total;
}
