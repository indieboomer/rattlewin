#!/bin/bash
# Builds the CRT-free C references with Clang -Oz and lld-link, in several variants.
# Runs on Linux (the build container): bench/size/build-c-clang.sh [OUT]
# Output: OUT/<variant>/<program>.exe, OUT/versions.txt
set -euo pipefail
here=${SRC_DIR:-$(cd "$(dirname "$0")" && pwd)}
out=${1:-$here/../../build/bench/c-clang}
rm -rf "$out"; mkdir -p "$out"
{ clang --version | head -1; lld-link --version; } > "$out/versions.txt"

# kernel32 import library from a .def, so no Windows SDK is needed.
cat > "$out/kernel32.def" <<'DEF'
LIBRARY KERNEL32.dll
EXPORTS
ExitProcess
GetStdHandle
WriteFile
DEF
llvm-dlltool -m i386:x86-64 -d "$out/kernel32.def" -l "$out/kernel32.lib"
# B03: the window's imports, from USER32 and GDI32 as well.
cat > "$out/kernel32-gui.def" <<'DEF'
LIBRARY KERNEL32.dll
EXPORTS
ExitProcess
GetModuleHandleA
DEF
cat > "$out/user32.def" <<'DEF'
LIBRARY USER32.dll
EXPORTS
LoadCursorA
RegisterClassA
AdjustWindowRect
CreateWindowExA
GetMessageA
DispatchMessageA
DefWindowProcA
DestroyWindow
PostQuitMessage
BeginPaint
EndPaint
GetClientRect
FillRect
DEF
cat > "$out/gdi32.def" <<'DEF'
LIBRARY GDI32.dll
EXPORTS
CreateSolidBrush
DeleteObject
DEF
# B04 and B05: the cube's and the maze's imports, beside B03's (a name no program uses is not imported).
cat > "$out/kernel32-cube.def" <<'DEF'
LIBRARY KERNEL32.dll
EXPORTS
ExitProcess
GetModuleHandleA
GetTickCount
DEF
cat > "$out/user32-cube.def" <<'DEF'
LIBRARY USER32.dll
EXPORTS
LoadCursorA
RegisterClassA
AdjustWindowRect
CreateWindowExA
PeekMessageA
DispatchMessageA
DefWindowProcA
DestroyWindow
PostQuitMessage
GetDC
SetWindowTextA
DEF
cat > "$out/gdi32-cube.def" <<'DEF'
LIBRARY GDI32.dll
EXPORTS
ChoosePixelFormat
SetPixelFormat
SwapBuffers
DEF
cat > "$out/opengl32.def" <<'DEF'
LIBRARY OPENGL32.dll
EXPORTS
wglCreateContext
wglMakeCurrent
glViewport
glMatrixMode
glLoadIdentity
glFrustum
glEnable
glClearColor
glClear
glTranslatef
glRotatef
glBegin
glEnd
glColor3f
glVertex3f
glOrtho
glDisable
glPushMatrix
glPopMatrix
glVertex2f
DEF
for lib in kernel32-gui user32 gdi32 kernel32-cube user32-cube gdi32-cube opengl32; do
  llvm-dlltool -m i386:x86-64 -d "$out/$lib.def" -l "$out/$lib.lib"
done

cflags=(--target=x86_64-pc-windows-msvc -Oz -ffreestanding -fno-stack-protector
        -fno-builtin -mno-stack-arg-probe -fasynchronous-unwind-tables -c)
lflags=(/nologo /entry:start /subsystem:console /nodefaultlib /dynamicbase /nxcompat
        /highentropyva /largeaddressaware /incremental:no /Brepro "$out/kernel32.lib")

variant() {
  local name=$1; shift
  local extra=("$@")
  mkdir -p "$out/$name"
  for program in exit42 hello; do
    clang "${cflags[@]}" -o "$out/$name/$program.obj" "$here/c/$program.c"
    lld-link "${lflags[@]}" "${extra[@]}" /out:"$out/$name/$program.exe" "$out/$name/$program.obj" \
      > "$out/$name/$program.link.txt" 2>&1 || { echo "link failed: $name $program"; cat "$out/$name/$program.link.txt"; }
  done
  clang "${cflags[@]}" -o "$out/$name/window.obj" "$here/c/window.c"
  lld-link "${lflags[@]/\/subsystem:console//subsystem:windows}" "${extra[@]}" "$out/kernel32-gui.lib" \
    "$out/user32.lib" "$out/gdi32.lib" /out:"$out/$name/window.exe" "$out/$name/window.obj" \
    > "$out/$name/window.link.txt" 2>&1 || { echo "link failed: $name window"; cat "$out/$name/window.link.txt"; }
  clang "${cflags[@]}" -o "$out/$name/cube.obj" "$here/c/cube.c"
  lld-link "${lflags[@]/\/subsystem:console//subsystem:windows}" "${extra[@]}" "$out/kernel32-cube.lib" \
    "$out/user32-cube.lib" "$out/gdi32-cube.lib" "$out/opengl32.lib" /out:"$out/$name/cube.exe" "$out/$name/cube.obj" \
    > "$out/$name/cube.link.txt" 2>&1 || { echo "link failed: $name cube"; cat "$out/$name/cube.link.txt"; }
  clang "${cflags[@]}" -o "$out/$name/maze.obj" "$here/c/maze.c"
  lld-link "${lflags[@]/\/subsystem:console//subsystem:windows}" "${extra[@]}" "$out/kernel32-cube.lib" \
    "$out/user32-cube.lib" "$out/gdi32-cube.lib" "$out/opengl32.lib" /out:"$out/$name/maze.exe" "$out/$name/maze.obj" \
    > "$out/$name/maze.link.txt" 2>&1 || { echo "link failed: $name maze"; cat "$out/$name/maze.link.txt"; }
  for code in 0 255; do
    clang "${cflags[@]}" -DEXIT_CODE=$code -o "$out/$name/exit$code.obj" "$here/c/exit42.c"
    lld-link "${lflags[@]}" "${extra[@]}" /out:"$out/$name/exit$code.exe" "$out/$name/exit$code.obj" > /dev/null 2>&1 || true
  done
}

variant plain
variant opt /opt:ref /opt:icf
variant merged /opt:ref /opt:icf /merge:.rdata=.text /merge:.pdata=.text
variant merged-idata /opt:ref /opt:icf /merge:.rdata=.text /merge:.pdata=.text /merge:.idata=.text
# Keeps .pdata in .rdata, which then goes into .text.
variant merged-chain /opt:ref /opt:icf /merge:.pdata=.rdata /merge:.rdata=.text
variant merged-rdata /opt:ref /opt:icf /merge:.rdata=.text
