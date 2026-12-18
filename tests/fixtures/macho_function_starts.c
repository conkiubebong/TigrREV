__attribute__((noinline, used))
static int hidden_add(int value) {
    return value + 7;
}

__attribute__((noinline, used))
static int hidden_xor(int value) {
    return value ^ 45;
}

int main(int argc, char **argv) {
    (void)argv;
    return argc;
}
