"""B05 check, from outside the program: plays the maze to the end, twice.

It makes the same mazes as tests/win64/maze.rt (the rules are frozen in its header), finds a way
through each, and sends the keys to the window as the keyboard would. Along the way it checks:

- the window: class "B05", client area 800 x 600, title "Rattle B05 0/5";
- the camera: the picture changes when the player turns;
- collisions: walking into a wall leaves the player where they were (the plan would go wrong
  otherwise, and the counts below would not match);
- the exit does nothing until all five items are held;
- each pickup: the title counts it;
- the victory screen: title "Rattle B05 WIN", and the screen's color;
- restart: R gives the next maze (title "Rattle B05 0/5"), which is played to the end too;
- exit code 0 after Esc, and in a second run after WM_CLOSE (as the X button sends).

    python tests/win64/run-maze.py build/maze.exe
"""

import ctypes
import subprocess
import sys
import time
from ctypes import wintypes
from collections import deque

user32 = ctypes.WinDLL("user32", use_last_error=True)
gdi32 = ctypes.WinDLL("gdi32")
user32.FindWindowA.restype = wintypes.HWND
user32.FindWindowA.argtypes = [ctypes.c_char_p, ctypes.c_char_p]
user32.PostMessageA.argtypes = [wintypes.HWND, wintypes.UINT, wintypes.WPARAM, wintypes.LPARAM]
user32.GetWindowTextA.argtypes = [wintypes.HWND, ctypes.c_char_p, ctypes.c_int]
user32.GetClientRect.argtypes = [wintypes.HWND, ctypes.POINTER(wintypes.RECT)]
user32.GetDC.restype = wintypes.HDC
user32.GetDC.argtypes = [wintypes.HWND]
user32.ReleaseDC.argtypes = [wintypes.HWND, wintypes.HDC]
user32.SetForegroundWindow.argtypes = [wintypes.HWND]
gdi32.GetPixel.restype = wintypes.DWORD
gdi32.GetPixel.argtypes = [wintypes.HDC, ctypes.c_int, ctypes.c_int]

WM_KEYDOWN, WM_CLOSE = 0x0100, 0x0010
VK = {"up": 0x26, "down": 0x28, "left": 0x25, "right": 0x27, "R": 0x52, "esc": 0x1B}
CELLS, SIDE = 8, 17
DX, DZ = [0, 1, 0, -1], [-1, 0, 1, 0]
WALL, PICKUP, EXIT = 1, 2, 3


def draw(state):
    state[0] = (state[0] * 1664525 + 1013904223) & 0xFFFFFFFF
    return state[0] >> 16


def cell_square(cell):
    return ((cell % CELLS) * 2 + 1, (cell // CELLS) * 2 + 1)


def make_maze(state):
    grid = [[WALL] * SIDE for _ in range(SIDE)]
    x, z = cell_square(0)
    grid[z][x] = 0
    stack = [0]
    while stack:
        cell = stack[-1]
        cx, cz = cell % CELLS, cell // CELLS
        options = [d for d in range(4)
                   if 0 <= cx + DX[d] < CELLS and 0 <= cz + DZ[d] < CELLS
                   and grid[(cz + DZ[d]) * 2 + 1][(cx + DX[d]) * 2 + 1] == WALL]
        if not options:
            stack.pop()
            continue
        d = options[draw(state) % len(options)]
        grid[cz * 2 + 1 + DZ[d]][cx * 2 + 1 + DX[d]] = 0
        nx, nz = cx + DX[d], cz + DZ[d]
        grid[nz * 2 + 1][nx * 2 + 1] = 0
        stack.append(nz * CELLS + nx)
    placed = []
    while len(placed) < 5:
        cell = draw(state) % 64
        if cell not in (0, 63) and cell not in placed:
            placed.append(cell)
            x, z = cell_square(cell)
            grid[z][x] = PICKUP
    x, z = cell_square(63)
    grid[z][x] = EXIT
    return grid, [cell_square(c) for c in placed]


def path(grid, start, goal):
    """The squares from start (excluded) to goal, by breadth-first search."""
    before = {start: None}
    queue = deque([start])
    while queue:
        at = queue.popleft()
        if at == goal:
            break
        for d in range(4):
            nxt = (at[0] + DX[d], at[1] + DZ[d])
            if 0 <= nxt[0] < SIDE and 0 <= nxt[1] < SIDE and grid[nxt[1]][nxt[0]] != WALL and nxt not in before:
                before[nxt] = at
                queue.append(nxt)
    steps = []
    at = goal
    while at != start:
        steps.append(at)
        at = before[at]
    return steps[::-1]


class Player:
    def __init__(self, window):
        self.window, self.x, self.z, self.facing = window, 1, 1, 1

    def key(self, name):
        user32.PostMessageA(self.window, WM_KEYDOWN, VK[name], 0)
        time.sleep(0.004)

    def face(self, d):
        while self.facing != d:
            if (self.facing + 1) % 4 == d:
                self.key("right")
                self.facing = d
            else:
                self.key("left")
                self.facing = (self.facing + 3) % 4

    def go(self, squares):
        for x, z in squares:
            self.face([i for i in range(4) if (self.x + DX[i], self.z + DZ[i]) == (x, z)][0])
            self.key("up")
            self.x, self.z = x, z


def title(window):
    buffer = ctypes.create_string_buffer(64)
    user32.GetWindowTextA(window, buffer, 64)
    return buffer.value.decode()


def wait_title(window, want, seconds=3.0):
    deadline = time.time() + seconds
    while time.time() < deadline:
        if title(window) == want:
            return True
        time.sleep(0.02)
    return False


def pixel(window, x, y):
    dc = user32.GetDC(window)
    value = gdi32.GetPixel(dc, x, y)
    user32.ReleaseDC(window, dc)
    return value & 0xFF, (value >> 8) & 0xFF, (value >> 16) & 0xFF


def near(rgb, want, slack=3):
    return all(abs(a - b) <= slack for a, b in zip(rgb, want))


def start(exe):
    process = subprocess.Popen([exe])
    deadline = time.time() + 10
    window = None
    while not window and time.time() < deadline and process.poll() is None:
        time.sleep(0.05)
        window = user32.FindWindowA(b"B05", None)
    return process, window


def finish(process, failures, way):
    try:
        code = process.wait(5)
    except subprocess.TimeoutExpired:
        process.kill()
        failures.append(f"{way}: still running")
        return
    if code != 0:
        failures.append(f"{way}: exit code {code}")


def play(window, state, failures, round_):
    grid, pickups = make_maze(state)
    player = Player(window)
    exit_square = cell_square(63)
    # Collision: square (1, 0) north of the start is the outer wall.
    player.face(0)
    player.key("up")
    # The exit first: with fewer than five items it must not end the game. Items on the way are
    # taken.
    held = 0
    left = list(pickups)
    steps = path(grid, (1, 1), exit_square)
    player.go(steps)
    for square in steps:
        if square in left:
            left.remove(square)
            held += 1
    time.sleep(0.3)
    if held < 5 and title(window) != f"Rattle B05 {held}/5":
        failures.append(f"round {round_}: on the exit with {held} items, title {title(window)!r}")
    while left:
        # The nearest remaining item; another item on the way is taken too, as the game does.
        target = min(left, key=lambda p: len(path(grid, (player.x, player.z), p)))
        steps = path(grid, (player.x, player.z), target)
        player.go(steps)
        for square in steps:
            if square in left:
                left.remove(square)
                held += 1
        if not wait_title(window, f"Rattle B05 {held}/5"):
            failures.append(f"round {round_}: after {held} items, title {title(window)!r}")
            return False
    player.go(path(grid, (player.x, player.z), exit_square))
    if not wait_title(window, "Rattle B05 WIN"):
        failures.append(f"round {round_}: on the exit with 5 items, title {title(window)!r}")
        return False
    time.sleep(0.3)
    corner = pixel(window, 780, 580)
    if not near(corner, (217, 178, 38)):
        failures.append(f"round {round_}: victory screen corner {corner}")
    return True


def main():
    exe = sys.argv[1]
    failures = []
    process, window = start(exe)
    if not window:
        print(f"FAIL maze: no window ({exe})")
        if process.poll() is None:
            process.kill()
        return 1
    user32.SetForegroundWindow(window)
    rect = wintypes.RECT()
    user32.GetClientRect(window, ctypes.byref(rect))
    if (rect.right, rect.bottom) != (800, 600):
        failures.append(f"client area {rect.right}x{rect.bottom}")
    if not wait_title(window, "Rattle B05 0/5"):
        failures.append(f"first title {title(window)!r}")
    time.sleep(0.5)
    before = [pixel(window, 100 + 150 * i, 300) for i in range(5)]
    user32.PostMessageA(window, WM_KEYDOWN, VK["right"], 0)
    time.sleep(0.5)
    after = [pixel(window, 100 + 150 * i, 300) for i in range(5)]
    user32.PostMessageA(window, WM_KEYDOWN, VK["left"], 0)
    time.sleep(0.3)
    if before == after:
        failures.append(f"turning did not change the picture: {before}")
    state = [0x2545F491]
    rounds = 0
    if play(window, state, failures, 1):
        rounds = 1
        user32.PostMessageA(window, WM_KEYDOWN, VK["R"], 0)
        if not wait_title(window, "Rattle B05 0/5"):
            failures.append(f"after R, title {title(window)!r}")
        else:
            time.sleep(0.3)
            corner = pixel(window, 780, 580)
            if near(corner, (217, 178, 38)):
                failures.append("after R, still the victory screen")
            if play(window, state, failures, 2):
                rounds = 2
    user32.PostMessageA(window, WM_KEYDOWN, VK["esc"], 0)
    finish(process, failures, "esc")
    process, window = start(exe)
    if window:
        time.sleep(0.3)
        user32.PostMessageA(window, WM_CLOSE, 0, 0)
        finish(process, failures, "close")
    else:
        failures.append("second run: no window")
    if failures:
        for failure in failures:
            print(f"FAIL maze: {failure}")
        return 1
    print(f"PASS maze: {rounds} mazes played to the end, exit 0 on esc and close")
    return 0


if __name__ == "__main__":
    sys.exit(main())
