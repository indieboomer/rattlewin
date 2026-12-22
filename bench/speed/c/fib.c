#include "kernel.h"
static u64 fib(u64 n) { return n < 2 ? n : fib(n - 1) + fib(n - 2); }
static u64 kernel(void) { return fib(black_box(40)); }
