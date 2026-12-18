__declspec(dllexport) unsigned fourth(unsigned a, unsigned b, unsigned c, unsigned d) {
    (void)a;
    (void)b;
    (void)c;
    return d * 8u - 48u;
}

__declspec(dllexport) unsigned mixed(unsigned a, unsigned b, unsigned c, unsigned d) {
    return (d + a) ^ (c - b);
}

__declspec(dllexport) unsigned on_stack(unsigned a, unsigned b, unsigned c, unsigned d, unsigned e) {
    (void)a;
    (void)b;
    (void)c;
    (void)d;
    return e + 7u;
}
