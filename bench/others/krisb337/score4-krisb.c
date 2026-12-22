/* The same workload, summed by Krisb337's generated score_sum (optimized.obj of quartic.rt). */
#include <stdint.h>
typedef uint32_t u32; typedef uint64_t u64; typedef size_t usize;
extern u32 score_sum(const u32 *, const u32 *, usize);
static volatile u64 opaque_seed;
static u64 black_box(u64 value) { opaque_seed = value; return opaque_seed; }
#define N 65536
static u32 xs[N], ys[N];
int main(void) {
    u32 seed = (u32)black_box(0x2545F491u);
    for (usize i = 0; i < N; i++) {
        seed = seed * 1664525u + 1013904223u; xs[i] = seed;
        seed = seed * 1664525u + 1013904223u; ys[i] = seed;
    }
    u32 rounds = (u32)black_box(10000), total = 0;
    for (u32 r = 0; r < rounds; r++) { xs[r & (N - 1)] ^= r; total += score_sum(xs, ys, N); }
    return (int)(total & 255);
}
