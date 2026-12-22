#include "kernel.h"
static u64 kernel(void) {
    u64 limit = black_box(2000000), total = 0;
    for (u64 n = 1; n < limit; n++)
        for (u64 x = n; x != 1; total++) x = (x & 1) == 0 ? x >> 1 : x * 3 + 1;
    return total;
}
