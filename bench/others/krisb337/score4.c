#include "../../speed/c/kernel.h"
/* The same workload in C (score4.rt). */
#define N 65536
static u32 xs[N], ys[N];
static u32 score(u32 x, u32 y) { return ((((((((((((((((((x * x) * x) * x) + (((x * x) * x) * y)) + (((x * x) * x) * y)) + (((x * x) * x) * y)) + (((x * x) * x) * y)) + (((x * x) * y) * y)) + (((x * x) * y) * y)) + (((x * x) * y) * y)) + (((x * x) * y) * y)) + (((x * x) * y) * y)) + (((x * x) * y) * y)) + (((x * y) * y) * y)) + (((x * y) * y) * y)) + (((x * y) * y) * y)) + (((x * y) * y) * y)) + (((y * y) * y) * y)); }
static u32 sum(void) {
    u32 s = 0;
    for (usize i = 0; i < N; i++) s += score(xs[i], ys[i]);
    return s;
}
static void fill(void) {
    u32 seed = (u32)black_box(0x2545F491u);
    for (usize i = 0; i < N; i++) {
        seed = seed * 1664525u + 1013904223u; xs[i] = seed;
        seed = seed * 1664525u + 1013904223u; ys[i] = seed;
    }
}
static u64 kernel(void) {
    fill();
    u32 rounds = (u32)black_box(10000), total = 0;
    for (u32 r = 0; r < rounds; r++) { xs[r & (N - 1)] ^= r; total += sum(); }
    return total;
}
