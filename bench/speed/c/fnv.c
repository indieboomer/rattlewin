#include "kernel.h"
static u64 xorshift(u64 x) { x ^= x << 13; x ^= x >> 7; x ^= x << 17; return x; }
static u64 kernel(void) {
    u64 steps = black_box(25000000), h = 0xCBF29CE484222325ull, x = 0x9E3779B97F4A7C15ull;
    for (u64 i = 0; i < steps; i++) {
        x = xorshift(x);
        for (u64 k = 0; k < 8; k++) { h ^= (x >> (8 * k)) & 0xFF; h *= 0x100000001B3ull; }
    }
    return h;
}
