typedef unsigned int u32;

#if defined(__riscv) && __riscv_xlen == 64
typedef long result_register;
extern result_register arithmetic_register(u32 left, u32 right);
// The assembly entry forwards the call while exposing the whole a0 register.
__asm__(".text\n"
        ".globl arithmetic_register\n"
        ".type arithmetic_register, @function\n"
        "arithmetic_register:\n"
        "tail arithmetic\n");
#define ARG0 "a0"
#define ARG1 "a1"
#define ARG2 "a2"
#define SYSCALL_REG "a7"
#define WRITE_SYSCALL 64
#define EXIT_SYSCALL 93
#define TRAP "ecall"
#elif defined(__arm__)
typedef u32 result_register;
extern u32 arithmetic(u32 left, u32 right);
#define arithmetic_register arithmetic
#define ARG0 "r0"
#define ARG1 "r1"
#define ARG2 "r2"
#define SYSCALL_REG "r7"
#define WRITE_SYSCALL 4
#define EXIT_SYSCALL 1
#define TRAP "svc #0"
#else
#error "This reference runner requires Linux A32 or RV64"
#endif

struct case_result {
    u32 left;
    u32 right;
    result_register result;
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
                edges[left], edges[right], arithmetic_register(edges[left], edges[right])
            };
        }
    }
    u32 state = 12345;
    for (; index < 1073; ++index) {
        const u32 left = next_value(state);
        state = next_value(left);
        results[index] = (struct case_result){left, state, arithmetic_register(left, state)};
    }

    // Linux write(stdout, results, size) and exit(status).
    const char *bytes = (const char *)results;
    unsigned remaining = sizeof results;
    while (remaining != 0) {
        register long output __asm__(ARG0) = 1;
        register const char *buffer __asm__(ARG1) = bytes;
        register unsigned long length __asm__(ARG2) = remaining;
        register long syscall_number __asm__(SYSCALL_REG) = WRITE_SYSCALL;
        __asm__ volatile(TRAP : "+r"(output) :
                         "r"(buffer), "r"(length), "r"(syscall_number) : "memory");
        if (output <= 0)
            break;
        remaining -= (unsigned)output;
        bytes += output;
    }
    register long status __asm__(ARG0) = remaining != 0;
    register long syscall_number __asm__(SYSCALL_REG) = EXIT_SYSCALL;
    __asm__ volatile(TRAP : : "r"(status), "r"(syscall_number) : "memory");
    __builtin_unreachable();
}
