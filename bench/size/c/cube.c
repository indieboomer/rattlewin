/* B04 rotating OpenGL cube, CRT-free C reference.

   Frozen behaviour (shared with the Rattle version, tests/win64/cube.rt):
   - a window like B03's: class "B04", title "Rattle B04", client area 800 x 600, CS_OWNDC,
     ended with exit code 0 by Esc or by closing it; exit code 1 if the window or context fails;
   - a double-buffered RGBA pixel format with 32 color bits and a 24-bit depth buffer, OpenGL 1.1
     through WGL, viewport 800 x 600, glFrustum(-1, 1, -0.75, 0.75, 1.5, 20), the depth test;
   - each frame: clear to (0.1, 0.1, 0.15), the cube of side 2 at z = -6, turned by t * 0.09
     degrees about x and t * 0.06 about y (t = GetTickCount() in ms), six faces in fixed colors,
     then SwapBuffers. */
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
typedef struct {
    unsigned short size, version; DWORD flags; unsigned char pixel_type, color_bits, rest[16];
    unsigned char depth_bits, stencil_bits, aux_buffers, layer_type, reserved; DWORD masks[3];
} PIXELFORMATDESCRIPTOR;

#define IMPORT __declspec(dllimport)
IMPORT HANDLE GetModuleHandleA(const char *);
IMPORT DWORD GetTickCount(void);
IMPORT __declspec(noreturn) void ExitProcess(UINT);
IMPORT HANDLE LoadCursorA(HANDLE, const char *);
IMPORT ATOM RegisterClassA(const WNDCLASSA *);
IMPORT BOOL AdjustWindowRect(RECT *, DWORD, BOOL);
IMPORT HANDLE CreateWindowExA(DWORD, const char *, const char *, DWORD, int, int, int, int, HANDLE, HANDLE, HANDLE, void *);
IMPORT BOOL PeekMessageA(MSG *, HANDLE, UINT, UINT, UINT);
IMPORT LONG_PTR DispatchMessageA(const MSG *);
IMPORT LONG_PTR DefWindowProcA(HANDLE, UINT, UINT_PTR, LONG_PTR);
IMPORT BOOL DestroyWindow(HANDLE);
IMPORT void PostQuitMessage(int);
IMPORT HANDLE GetDC(HANDLE);
IMPORT int ChoosePixelFormat(HANDLE, const PIXELFORMATDESCRIPTOR *);
IMPORT BOOL SetPixelFormat(HANDLE, int, const PIXELFORMATDESCRIPTOR *);
IMPORT BOOL SwapBuffers(HANDLE);
IMPORT HANDLE wglCreateContext(HANDLE);
IMPORT BOOL wglMakeCurrent(HANDLE, HANDLE);
IMPORT void glViewport(int, int, int, int);
IMPORT void glMatrixMode(UINT);
IMPORT void glLoadIdentity(void);
IMPORT void glFrustum(double, double, double, double, double, double);
IMPORT void glEnable(UINT);
IMPORT void glClearColor(float, float, float, float);
IMPORT void glClear(UINT);
IMPORT void glTranslatef(float, float, float);
IMPORT void glRotatef(float, float, float, float);
IMPORT void glBegin(UINT);
IMPORT void glEnd(void);
IMPORT void glColor3f(float, float, float);
IMPORT void glVertex3f(float, float, float);

#define WM_DESTROY 0x0002
#define WM_KEYDOWN 0x0100
#define WM_QUIT 0x0012
#define VK_ESCAPE 0x1B
#define STYLE (0x00CF0000u | 0x10000000u)
#define CW_USEDEFAULT ((int)0x80000000)

/* Each face: its color, then four corners, x y z as bits 2 1 0 (1 is +1). */
static const struct { float r, g, b; unsigned char corners[4]; } faces[6] = {
    {1.0f, 0.2f, 0.2f, {1, 5, 7, 3}}, {0.2f, 1.0f, 0.2f, {0, 2, 6, 4}},
    {0.2f, 0.4f, 1.0f, {2, 3, 7, 6}}, {1.0f, 1.0f, 0.2f, {0, 4, 5, 1}},
    {1.0f, 0.2f, 1.0f, {4, 6, 7, 5}}, {0.2f, 1.0f, 1.0f, {0, 1, 3, 2}},
};

static LONG_PTR procedure(HANDLE window, UINT message, UINT_PTR w, LONG_PTR l) {
    if (message == WM_KEYDOWN && w == VK_ESCAPE) { DestroyWindow(window); return 0; }
    if (message == WM_DESTROY) { PostQuitMessage(0); return 0; }
    return DefWindowProcA(window, message, w, l);
}

static float sign(unsigned bits, unsigned bit) { return bits & bit ? 1.0f : -1.0f; }

static void draw(HANDLE dc) {
    float t = (float)GetTickCount();
    glClear(0x4000 | 0x0100);
    glLoadIdentity();
    glTranslatef(0.0f, 0.0f, -6.0f);
    glRotatef(t * 0.09f, 1.0f, 0.0f, 0.0f);
    glRotatef(t * 0.06f, 0.0f, 1.0f, 0.0f);
    glBegin(0x0007);
    for (int f = 0; f < 6; f++) {
        glColor3f(faces[f].r, faces[f].g, faces[f].b);
        for (int c = 0; c < 4; c++) {
            unsigned bits = faces[f].corners[c];
            glVertex3f(sign(bits, 4), sign(bits, 2), sign(bits, 1));
        }
    }
    glEnd();
    SwapBuffers(dc);
}

static unsigned char program_main(void) {
    HANDLE instance = GetModuleHandleA(0);
    WNDCLASSA class_ = {0x0020, procedure, 0, 0, instance, 0, LoadCursorA(0, (const char *)32512), 0, 0, "B04"};
    if (!RegisterClassA(&class_)) return 1;
    RECT outer = {0, 0, 800, 600};
    AdjustWindowRect(&outer, STYLE, 0);
    HANDLE window = CreateWindowExA(0, "B04", "Rattle B04", STYLE, CW_USEDEFAULT, CW_USEDEFAULT,
                                    outer.right - outer.left, outer.bottom - outer.top, 0, 0, instance, 0);
    if (!window) return 1;
    HANDLE dc = GetDC(window);
    PIXELFORMATDESCRIPTOR format = {40, 1, 0x04 | 0x20 | 0x01, 0, 32, {0}, 24, 0, 0, 0, 0, {0}};
    int index = ChoosePixelFormat(dc, &format);
    if (!index || !SetPixelFormat(dc, index, &format)) return 1;
    HANDLE context = wglCreateContext(dc);
    if (!context || !wglMakeCurrent(dc, context)) return 1;
    glViewport(0, 0, 800, 600);
    glMatrixMode(0x1701);
    glLoadIdentity();
    glFrustum(-1.0, 1.0, -0.75, 0.75, 1.5, 20.0);
    glMatrixMode(0x1700);
    glEnable(0x0B71);
    glClearColor(0.1f, 0.1f, 0.15f, 1.0f);
    MSG message;
    for (;;) {
        while (PeekMessageA(&message, 0, 0, 0, 1)) {
            if (message.message == WM_QUIT) return 0;
            DispatchMessageA(&message);
        }
        draw(dc);
    }
}

/* The CRT defines this to say floats are used; with none, the program does. */
int _fltused;

void start(void) { ExitProcess(program_main()); }
