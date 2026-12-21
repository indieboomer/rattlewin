/* B01 Return 42, CRT-free C reference. A real main returns the code; the entry
   point passes it to ExitProcess. EXIT_CODE is 42 unless overridden (0, 255). */
#ifndef EXIT_CODE
#define EXIT_CODE 42
#endif

__declspec(dllimport) __declspec(noreturn) void __stdcall ExitProcess(unsigned int code);

static unsigned char program_main(void) { return EXIT_CODE; }

void start(void) { ExitProcess(program_main()); }
