#include "kernel.h"
#define N 192
static double a[N * N], b[N * N], c[N * N];
static void multiply(void) {
    for (usize i = 0; i < N; i++)
        for (usize j = 0; j < N; j++) {
            double sum = 0.0;
            for (usize k = 0; k < N; k++) sum += a[i * N + k] * b[k * N + j];
            c[i * N + j] = sum;
        }
}
static u64 kernel(void) {
    for (usize i = 0; i < N; i++)
        for (usize j = 0; j < N; j++) {
            a[i * N + j] = (double)((i * j + i) & 7);
            b[i * N + j] = (double)((i + 2 * j) & 3);
        }
    u64 rounds = black_box(30), total = 0;
    for (u64 r = 0; r < rounds; r++) {
        multiply();
        for (usize i = 0; i < N * N; i++) total = total * 31 + (u64)c[i];
    }
    return total ^ (total >> 29) ^ (total >> 47);
}
