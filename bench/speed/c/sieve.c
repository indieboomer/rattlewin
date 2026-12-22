#include "kernel.h"
#define N 2000000
static unsigned char flags[N + 1];
static u64 count(void) {
    for (usize i = 0; i <= N; i++) flags[i] = i >= 2;
    for (usize p = 2; p * p <= N; p++)
        if (flags[p])
            for (usize m = p * p; m <= N; m += p) flags[m] = 0;
    u64 primes = 0;
    for (usize i = 0; i <= N; i++) primes += flags[i];
    return primes;
}
static u64 kernel(void) {
    u64 rounds = black_box(60), total = 0;
    for (u64 r = 0; r < rounds; r++) total += count();
    return total;
}
