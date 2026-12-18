#include <stdint.h>

static __attribute__((noinline)) uint32_t increment(uint32_t value) {
    return value + 3u;
}

static __attribute__((noinline)) uint32_t combine(uint32_t left, uint32_t right) {
    return increment(left) ^ right;
}

int main(void) {
    volatile uint32_t input = 9u;
    return combine(input, 5u) == 9u ? 0 : 1;
}
