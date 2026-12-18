extern int host_increment(int value);

int invoke_host(int value) {
    return host_increment(value);
}

int constant_value(void) {
    return 17;
}
