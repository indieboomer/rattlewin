#include "kernel.h"
#define SIZE (1 << 18)
static u64 v[SIZE];
static u64 xorshift(u64 x) { x ^= x << 13; x ^= x >> 7; x ^= x << 17; return x; }
static void sift(usize root, usize end) {
    for (;;) {
        usize child = 2 * root + 1;
        if (child >= end) return;
        if (child + 1 < end && v[child] < v[child + 1]) child++;
        if (v[root] >= v[child]) return;
        u64 t = v[root]; v[root] = v[child]; v[child] = t;
        root = child;
    }
}
static void heapsort(void) {
    for (usize start = SIZE / 2; start > 0;) sift(--start, SIZE);
    for (usize end = SIZE; end > 1;) {
        end--;
        u64 t = v[0]; v[0] = v[end]; v[end] = t;
        sift(0, end);
    }
}
static u64 kernel(void) {
    u64 rounds = black_box(20), total = 0;
    for (u64 r = 0; r < rounds; r++) {
        u64 x = 0x9E3779B97F4A7C15ull + r;
        for (usize i = 0; i < SIZE; i++) v[i] = x = xorshift(x);
        heapsort();
        for (usize i = 0; i < SIZE; i++) total += v[i] ^ i;
    }
    return total;
}
