/* Shared by the speed kernels: a CRT-free entry that exits with kernel() & 255. */
typedef unsigned long long u64;
typedef unsigned int u32;
typedef unsigned long long usize;

__declspec(dllimport) void __stdcall ExitProcess(u32 code);

/* What black_box does in Rattle: a value the optimizer can't see through. */
static volatile u64 opaque_seed;
static u64 black_box(u64 value) { opaque_seed = value; return opaque_seed; }

/* Compilers may call these for loops that fill or copy, even with no CRT. */
#if defined(_MSC_VER) && !defined(__clang__)
#pragma function(memset)
#pragma function(memcpy)
#endif
void *memset(void *to, int byte, usize size) {
    volatile unsigned char *p = to;
    while (size--) *p++ = (unsigned char)byte;
    return to;
}
void *memcpy(void *to, const void *from, usize size) {
    volatile unsigned char *p = to;
    const unsigned char *q = from;
    while (size--) *p++ = *q++;
    return to;
}

/* The MSVC ABI marks a program that uses floating point with this symbol, which the CRT defines. */
int _fltused = 0;

static u64 kernel(void);

void start(void) { ExitProcess((u32)(kernel() & 255)); }
