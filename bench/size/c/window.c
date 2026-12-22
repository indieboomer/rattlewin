/* B03 Win32 window, CRT-free C reference.

   Frozen behaviour (shared with the Rattle version, tests/win64/window.rt):
   - class "B03", title "Rattle B03", WS_OVERLAPPEDWINDOW | WS_VISIBLE, the arrow cursor;
   - the client area is 800 x 600, from AdjustWindowRect;
   - WM_PAINT fills the whole client area with RGB(32, 96, 160);
   - Esc destroys the window; closing it (X) destroys it through DefWindowProc;
   - WM_DESTROY posts quit, and the process exits with 0. If the class or the window can't be
     made, it exits with 1. */
typedef unsigned long long UINT_PTR;
typedef long long LONG_PTR;
typedef void *HANDLE;
typedef unsigned int UINT;
typedef int BOOL;
typedef unsigned long DWORD;
typedef unsigned short ATOM;
typedef LONG_PTR (*WNDPROC)(HANDLE, UINT, UINT_PTR, LONG_PTR);

typedef struct { UINT style; WNDPROC proc; int cls_extra, wnd_extra; HANDLE instance, icon, cursor, background; const char *menu, *name; } WNDCLASSA;
typedef struct { HANDLE window; UINT message; UINT_PTR w; LONG_PTR l; DWORD time; int x, y; DWORD private_; } MSG;
typedef struct { int left, top, right, bottom; } RECT;
typedef struct { HANDLE dc; BOOL erase; RECT area; BOOL restore, update; unsigned char reserved[32]; } PAINTSTRUCT;

#define IMPORT __declspec(dllimport)
IMPORT HANDLE GetModuleHandleA(const char *);
IMPORT __declspec(noreturn) void ExitProcess(UINT);
IMPORT HANDLE LoadCursorA(HANDLE, const char *);
IMPORT ATOM RegisterClassA(const WNDCLASSA *);
IMPORT BOOL AdjustWindowRect(RECT *, DWORD, BOOL);
IMPORT HANDLE CreateWindowExA(DWORD, const char *, const char *, DWORD, int, int, int, int, HANDLE, HANDLE, HANDLE, void *);
IMPORT BOOL GetMessageA(MSG *, HANDLE, UINT, UINT);
IMPORT LONG_PTR DispatchMessageA(const MSG *);
IMPORT LONG_PTR DefWindowProcA(HANDLE, UINT, UINT_PTR, LONG_PTR);
IMPORT BOOL DestroyWindow(HANDLE);
IMPORT void PostQuitMessage(int);
IMPORT HANDLE BeginPaint(HANDLE, PAINTSTRUCT *);
IMPORT BOOL EndPaint(HANDLE, const PAINTSTRUCT *);
IMPORT BOOL GetClientRect(HANDLE, RECT *);
IMPORT int FillRect(HANDLE, const RECT *, HANDLE);
IMPORT HANDLE CreateSolidBrush(DWORD);
IMPORT BOOL DeleteObject(HANDLE);

#define WM_DESTROY 0x0002
#define WM_PAINT 0x000F
#define WM_KEYDOWN 0x0100
#define VK_ESCAPE 0x1B
#define STYLE (0x00CF0000u | 0x10000000u)
#define CW_USEDEFAULT ((int)0x80000000)

static LONG_PTR procedure(HANDLE window, UINT message, UINT_PTR w, LONG_PTR l) {
    switch (message) {
    case WM_PAINT: {
        PAINTSTRUCT paint;
        HANDLE dc = BeginPaint(window, &paint);
        RECT client;
        GetClientRect(window, &client);
        HANDLE brush = CreateSolidBrush(0x00A06020);
        FillRect(dc, &client, brush);
        DeleteObject(brush);
        EndPaint(window, &paint);
        return 0;
    }
    case WM_KEYDOWN:
        if (w != VK_ESCAPE) break;
        DestroyWindow(window);
        return 0;
    case WM_DESTROY:
        PostQuitMessage(0);
        return 0;
    }
    return DefWindowProcA(window, message, w, l);
}

static unsigned char program_main(void) {
    HANDLE instance = GetModuleHandleA(0);
    WNDCLASSA class_ = {0, procedure, 0, 0, instance, 0, LoadCursorA(0, (const char *)32512), 0, 0, "B03"};
    if (!RegisterClassA(&class_)) return 1;
    RECT outer = {0, 0, 800, 600};
    AdjustWindowRect(&outer, STYLE, 0);
    HANDLE window = CreateWindowExA(0, "B03", "Rattle B03", STYLE, CW_USEDEFAULT, CW_USEDEFAULT,
                                    outer.right - outer.left, outer.bottom - outer.top, 0, 0, instance, 0);
    if (!window) return 1;
    MSG message;
    while (GetMessageA(&message, 0, 0, 0) > 0) DispatchMessageA(&message);
    return 0;
}

void start(void) { ExitProcess(program_main()); }
