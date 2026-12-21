/* B02 Hello World, CRT-free C reference.

   Frozen behaviour (shared with the Rattle version):
   - writes exactly the 14 bytes "Rattle Win64\r\n" to standard output;
   - repeats WriteFile after a short write until all bytes are written;
   - a missing/invalid handle, a failed write or a write of zero bytes ends the
     process with exit code 1; success ends it with 0. */
typedef void *HANDLE;
typedef int BOOL;
typedef unsigned long DWORD;

__declspec(dllimport) HANDLE __stdcall GetStdHandle(DWORD which);
__declspec(dllimport) BOOL __stdcall WriteFile(HANDLE file, const void *buffer, DWORD size,
                                               DWORD *written, void *overlapped);
__declspec(dllimport) __declspec(noreturn) void __stdcall ExitProcess(unsigned int code);

#define STD_OUTPUT_HANDLE ((DWORD)-11)
#define INVALID_HANDLE_VALUE ((HANDLE)(long long)-1)

static const char message[] = "Rattle Win64\r\n";

static unsigned char program_main(void) {
    HANDLE out = GetStdHandle(STD_OUTPUT_HANDLE);
    if (out == 0 || out == INVALID_HANDLE_VALUE) return 1;
    const char *at = message;
    DWORD left = sizeof message - 1;
    while (left) {
        DWORD written;
        if (!WriteFile(out, at, left, &written, 0) || written == 0) return 1;
        at += written;
        left -= written;
    }
    return 0;
}

void start(void) { ExitProcess(program_main()); }
