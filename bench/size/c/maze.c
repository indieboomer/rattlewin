/* B05 playable procedural 3D maze, CRT-free C reference.

   Frozen behaviour: as in the Rattle version's header (tests/win64/maze.rt), which
   tests/win64/run-maze.py checks. In short: class "B05", client area 800 x 600, OpenGL 1.1
   through WGL; a maze of 8 x 8 cells on 17 x 17 squares made by a depth-first walk from an LCG
   (seed * 1664525 + 1013904223, draw seed >> 16, first seed 0x2545F491); five pickups, the exit
   at cell 63; walking a square at a time with arrows or WASD, the camera following over 120 ms;
   title "Rattle B05 N/5", then "Rattle B05 WIN" on the victory screen, where Enter or R starts
   the next maze; Esc or closing ends it with exit code 0, exit code 1 if the window or context
   fails. */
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
IMPORT BOOL SetWindowTextA(HANDLE, const char *);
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
IMPORT void glOrtho(double, double, double, double, double, double);
IMPORT void glEnable(UINT);
IMPORT void glDisable(UINT);
IMPORT void glClearColor(float, float, float, float);
IMPORT void glClear(UINT);
IMPORT void glTranslatef(float, float, float);
IMPORT void glRotatef(float, float, float, float);
IMPORT void glPushMatrix(void);
IMPORT void glPopMatrix(void);
IMPORT void glBegin(UINT);
IMPORT void glEnd(void);
IMPORT void glColor3f(float, float, float);
IMPORT void glVertex3f(float, float, float);
IMPORT void glVertex2f(float, float);

#define WM_DESTROY 0x0002
#define WM_KEYDOWN 0x0100
#define WM_QUIT 0x0012
#define STYLE (0x00CF0000u | 0x10000000u)
#define CW_USEDEFAULT ((int)0x80000000)
#define CELLS 8
#define SIDE (2 * CELLS + 1)
#define WALL 1
#define PICKUP 2
#define EXIT 3
#define QUADS 0x0007
#define DEPTH 0x0B71

/* Compilers turn the loop that fills the grid into a call to memset, which no CRT provides. */
#if defined(_MSC_VER) && !defined(__clang__)
#pragma function(memset)
#endif
void *memset(void *to, int value, UINT_PTR count) {
    unsigned char *at = to;
    while (count--) *at++ = (unsigned char)value;
    return to;
}

static const int dx[4] = {0, 1, 0, -1}, dz[4] = {-1, 0, 1, 0};
static const unsigned char cube[6][4] = {{1, 5, 7, 3}, {0, 2, 6, 4}, {2, 3, 7, 6}, {0, 4, 5, 1}, {4, 6, 7, 5}, {0, 1, 3, 2}};
static const unsigned char win[3][5] = {{17, 17, 21, 21, 10}, {14, 4, 4, 4, 14}, {17, 25, 21, 19, 17}};

static unsigned char grid[SIDE * SIDE];
static unsigned seed = 0x2545F491u;
static int px, pz, facing, held, won;
static float from_x, from_z, from_heading, heading;
static DWORD moved_at;
static char title[] = "Rattle B05 0/5";

static unsigned draw_number(void) { seed = seed * 1664525u + 1013904223u; return seed >> 16; }
static int cell_square(int cell) { return ((cell / CELLS) * 2 + 1) * SIDE + (cell % CELLS) * 2 + 1; }

static void new_maze(void) {
    unsigned char stack[CELLS * CELLS];
    int top = 1, list[4];
    for (int i = 0; i < SIDE * SIDE; i++) grid[i] = WALL;
    stack[0] = 0;
    grid[cell_square(0)] = 0;
    while (top > 0) {
        int cell = stack[top - 1], cx = cell % CELLS, cz = cell / CELLS, count = 0;
        for (int d = 0; d < 4; d++) {
            int nx = cx + dx[d], nz = cz + dz[d];
            if (nx >= 0 && nz >= 0 && nx < CELLS && nz < CELLS && grid[(nz * 2 + 1) * SIDE + nx * 2 + 1] == WALL)
                list[count++] = d;
        }
        if (!count) { top--; continue; }
        int d = list[draw_number() % (unsigned)count], nx = cx + dx[d], nz = cz + dz[d];
        grid[(cz * 2 + 1 + dz[d]) * SIDE + cx * 2 + 1 + dx[d]] = 0;
        grid[(nz * 2 + 1) * SIDE + nx * 2 + 1] = 0;
        stack[top++] = (unsigned char)(nz * CELLS + nx);
    }
    for (int placed = 0; placed < 5;) {
        int cell = (int)(draw_number() % 64);
        if (cell != 0 && cell != CELLS * CELLS - 1 && grid[cell_square(cell)] != PICKUP) {
            grid[cell_square(cell)] = PICKUP;
            placed++;
        }
    }
    grid[cell_square(CELLS * CELLS - 1)] = EXIT;
    px = pz = 1;
    facing = 1;
    heading = from_heading = 90.0f;
    from_x = from_z = 1.5f;
    held = won = 0;
}

static float progress(DWORD now) {
    float done = (float)(now - moved_at) / 120.0f;
    return done < 1.0f ? done : 1.0f;
}

static void camera(DWORD now, float *x, float *z, float *h) {
    float done = progress(now);
    *x = from_x + ((float)px + 0.5f - from_x) * done;
    *z = from_z + ((float)pz + 0.5f - from_z) * done;
    *h = from_heading + (heading - from_heading) * done;
}

static void start_move(DWORD now) {
    camera(now, &from_x, &from_z, &from_heading);
    moved_at = now;
}

static void walk(int d, DWORD now) {
    int x = px + dx[d], z = pz + dz[d], at = z * SIDE + x;
    if (grid[at] == WALL) return;
    start_move(now);
    px = x;
    pz = z;
    if (grid[at] == PICKUP) { grid[at] = 0; held++; }
    else if (grid[at] == EXIT && held == 5) won = 1;
}

static void turn(int by, DWORD now) {
    start_move(now);
    facing = (facing + by) % 4;
    heading += by == 1 ? 90.0f : -90.0f;
}

static void key(UINT_PTR k, DWORD now) {
    if (won) { if (k == 0x0D || k == 'R') new_maze(); return; }
    if (k == 0x26 || k == 'W') walk(facing, now);
    else if (k == 0x28 || k == 'S') walk((facing + 2) % 4, now);
    else if (k == 0x25 || k == 'A') turn(3, now);
    else if (k == 0x27 || k == 'D') turn(1, now);
}

static LONG_PTR procedure(HANDLE window, UINT message, UINT_PTR w, LONG_PTR l) {
    if (message == WM_DESTROY) { PostQuitMessage(0); return 0; }
    return DefWindowProcA(window, message, w, l);
}

static float sign(unsigned bits, unsigned bit) { return bits & bit ? 1.0f : -1.0f; }

static void wall(int along_x, float at, float from) {
    for (int c = 0; c < 4; c++) {
        float other = from + (c == 1 || c == 2 ? 1.0f : 0.0f), y = c >= 2 ? 1.0f : 0.0f;
        if (along_x) glVertex3f(other, y, at); else glVertex3f(at, y, other);
    }
}

static void flat(float x0, float z0, float x1, float z1, float y) {
    glVertex3f(x0, y, z0); glVertex3f(x1, y, z0); glVertex3f(x1, y, z1); glVertex3f(x0, y, z1);
}

static void block(float x, float y, float size) {
    glVertex2f(x, y); glVertex2f(x + size, y); glVertex2f(x + size, y + size); glVertex2f(x, y + size);
}

static void draw_world(DWORD now) {
    float x, z, h;
    camera(now, &x, &z, &h);
    glMatrixMode(0x1701);
    glLoadIdentity();
    glFrustum(-0.08, 0.08, -0.06, 0.06, 0.1, 40.0);
    glMatrixMode(0x1700);
    glLoadIdentity();
    glRotatef(h, 0.0f, 1.0f, 0.0f);
    glTranslatef(-x, -0.5f, -z);
    glEnable(DEPTH);
    glBegin(QUADS);
    glColor3f(0.2f, 0.2f, 0.22f);
    flat(0.0f, 0.0f, (float)SIDE, (float)SIDE, 0.0f);
    glColor3f(0.08f, 0.08f, 0.12f);
    flat(0.0f, 0.0f, (float)SIDE, (float)SIDE, 1.0f);
    for (int at = 0; at < SIDE * SIDE; at++) {
        int sx = at % SIDE, sz = at / SIDE;
        float fx = (float)sx, fz = (float)sz;
        if (grid[at] == WALL) {
            for (int d = 0; d < 4; d++) {
                int nx = sx + dx[d], nz = sz + dz[d];
                if (nx < 0 || nz < 0 || nx >= SIDE || nz >= SIDE || grid[nz * SIDE + nx] == WALL) continue;
                if (d % 2 == 0) { glColor3f(0.55f, 0.5f, 0.7f); wall(1, fz + (d == 2 ? 1.0f : 0.0f), fx); }
                else { glColor3f(0.4f, 0.36f, 0.55f); wall(0, fx + (d == 1 ? 1.0f : 0.0f), fz); }
            }
        } else if (grid[at] == EXIT) {
            if (held == 5) glColor3f(0.1f, 0.9f, 0.2f); else glColor3f(0.9f, 0.1f, 0.1f);
            flat(fx + 0.1f, fz + 0.1f, fx + 0.9f, fz + 0.9f, 0.01f);
        }
    }
    glEnd();
    float spin = (float)now * 0.2f;
    for (int at = 0; at < SIDE * SIDE; at++) {
        if (grid[at] != PICKUP) continue;
        glPushMatrix();
        glTranslatef((float)(at % SIDE) + 0.5f, 0.45f, (float)(at / SIDE) + 0.5f);
        glRotatef(spin, 0.0f, 1.0f, 0.0f);
        glRotatef(30.0f, 1.0f, 0.0f, 1.0f);
        glBegin(QUADS);
        for (int f = 0; f < 6; f++) {
            float light = 0.6f + 0.08f * (float)f;
            glColor3f(light, light, 0.1f);
            for (int c = 0; c < 4; c++) {
                unsigned bits = cube[f][c];
                glVertex3f(sign(bits, 4) * 0.12f, sign(bits, 2) * 0.12f, sign(bits, 1) * 0.12f);
            }
        }
        glEnd();
        glPopMatrix();
    }
}

static void draw_overlay(void) {
    glMatrixMode(0x1701);
    glLoadIdentity();
    glOrtho(0.0, 800.0, 600.0, 0.0, -1.0, 1.0);
    glMatrixMode(0x1700);
    glLoadIdentity();
    glDisable(DEPTH);
    glBegin(QUADS);
    for (int i = 0; i < 5; i++) {
        if (i < held) glColor3f(1.0f, 0.85f, 0.1f); else glColor3f(0.3f, 0.3f, 0.3f);
        block(20.0f + 30.0f * (float)i, 20.0f, 20.0f);
    }
    if (won) {
        glColor3f(0.2f, 0.1f, 0.05f);
        for (int letter = 0; letter < 3; letter++)
            for (int row = 0; row < 5; row++)
                for (int column = 0; column < 5; column++)
                    if (win[letter][row] & (16 >> column))
                        block(100.0f + 240.0f * (float)letter + 40.0f * (float)column, 200.0f + 40.0f * (float)row, 40.0f);
    }
    glEnd();
}

static void show_title(HANDLE window) {
    if (won) { title[11] = 'W'; title[12] = 'I'; title[13] = 'N'; }
    else { title[11] = (char)('0' + held); title[12] = '/'; title[13] = '5'; }
    SetWindowTextA(window, title);
}

static unsigned char program_main(void) {
    HANDLE instance = GetModuleHandleA(0);
    WNDCLASSA class_ = {0x0020, procedure, 0, 0, instance, 0, LoadCursorA(0, (const char *)32512), 0, 0, "B05"};
    if (!RegisterClassA(&class_)) return 1;
    RECT outer = {0, 0, 800, 600};
    AdjustWindowRect(&outer, STYLE, 0);
    HANDLE window = CreateWindowExA(0, "B05", "B05", STYLE, CW_USEDEFAULT, CW_USEDEFAULT,
                                    outer.right - outer.left, outer.bottom - outer.top, 0, 0, instance, 0);
    if (!window) return 1;
    HANDLE dc = GetDC(window);
    PIXELFORMATDESCRIPTOR format = {40, 1, 0x04 | 0x20 | 0x01, 0, 32, {0}, 24, 0, 0, 0, 0, {0}};
    int index = ChoosePixelFormat(dc, &format);
    if (!index || !SetPixelFormat(dc, index, &format)) return 1;
    HANDLE context = wglCreateContext(dc);
    if (!context || !wglMakeCurrent(dc, context)) return 1;
    glViewport(0, 0, 800, 600);
    new_maze();
    show_title(window);
    MSG message;
    for (;;) {
        while (PeekMessageA(&message, 0, 0, 0, 1)) {
            if (message.message == WM_QUIT) return 0;
            if (message.message == WM_KEYDOWN) {
                if (message.w == 0x1B) DestroyWindow(window);
                else {
                    int was_held = held, was_won = won;
                    key(message.w, GetTickCount());
                    if (held != was_held || won != was_won) show_title(window);
                }
            }
            DispatchMessageA(&message);
        }
        DWORD now = GetTickCount();
        if (won) glClearColor(0.85f, 0.7f, 0.15f, 1.0f); else glClearColor(0.0f, 0.0f, 0.0f, 1.0f);
        glClear(0x4000 | 0x0100);
        if (!won) draw_world(now);
        draw_overlay();
        SwapBuffers(dc);
    }
}

/* The CRT defines this to say floats are used; with none, the program does. */
int _fltused;

void start(void) { ExitProcess(program_main()); }
