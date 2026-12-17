typedef unsigned int u32;

extern u32 arithmetic(u32 left, u32 right);

struct case_result {
    u32 left;
    u32 right;
    u32 result;
};

static struct case_result results[1073];

static u32 next_value(u32 state) {
    return state * 1664525u + 1013904223u;
}

void _start(void) {
    static const u32 edges[] = {0, 1, 0x7fffffffu, 0x80000000u,
                                0x80000001u, 0xfffffffeu, 0xffffffffu};
    unsigned index = 0;
    for (unsigned left = 0; left < 7; ++left) {
        for (unsigned right = 0; right < 7; ++right) {
            results[index++] = (struct case_result){
                edges[left], edges[right], arithmetic(edges[left], edges[right])
            };
        }
    }
    u32 state = 12345;
    for (; index < 1073; ++index) {
        const u32 left = next_value(state);
        state = next_value(left);
        results[index] = (struct case_result){left, state, arithmetic(left, state)};
    }

    // Linux ARM EABI write(stdout, results, size) and exit(status).
    const char *bytes = (const char *)results;
    unsigned remaining = sizeof results;
    while (remaining != 0) {
        register int output __asm__("r0") = 1;
        register const char *buffer __asm__("r1") = bytes;
        register unsigned length __asm__("r2") = remaining;
        register int syscall_number __asm__("r7") = 4;
        __asm__ volatile("svc #0" : "+r"(output) :
                         "r"(buffer), "r"(length), "r"(syscall_number) : "memory");
        if (output <= 0)
            break;
        remaining -= (unsigned)output;
        bytes += output;
    }
    register int status __asm__("r0") = remaining != 0;
    register int syscall_number __asm__("r7") = 1;
    __asm__ volatile("svc #0" : : "r"(status), "r"(syscall_number) : "memory");
    __builtin_unreachable();
}
