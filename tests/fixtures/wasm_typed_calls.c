extern int host_mix(int left, int right);
extern void host_observe(int value);

int typed_calls(int left, int right) {
    int first = host_mix(left, right);
    host_observe(first);
    return host_mix(first, right);
}
