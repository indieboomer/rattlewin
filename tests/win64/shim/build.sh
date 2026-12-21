#!/bin/bash
# Builds the write shim harness and dumps the routine's bytes and unwind data.
#   SRC_DIR=/host/tests/win64/shim bash build.sh OUT
set -euo pipefail
here=${SRC_DIR:-$(cd "$(dirname "$0")" && pwd)}
out=${1:-$here/../../../build/shim}
mkdir -p "$out"
cat > "$out/kernel32.def" <<'DEF'
LIBRARY KERNEL32.dll
EXPORTS
ExitProcess
GetStdHandle
WriteFile
VirtualAlloc
VirtualFree
VirtualQuery
DEF
llvm-dlltool -m i386:x86-64 -d "$out/kernel32.def" -l "$out/kernel32.lib"
clang --target=x86_64-pc-windows-msvc -c -o "$out/write.obj" "$here/write.s"
lld-link /nologo /entry:start /subsystem:console /nodefaultlib /dynamicbase /nxcompat \
  /highentropyva /largeaddressaware /incremental:no /Brepro "$out/kernel32.lib" \
  /out:"$out/shim.exe" "$out/write.obj"
llvm-objdump -d --x86-asm-syntax=intel --disassemble-symbols=rattle_write "$out/write.obj" \
  > "$out/rattle_write.txt"
llvm-objdump -r "$out/write.obj" | grep -A3 "RELOCATION RECORDS FOR \[.text\]" > "$out/relocs.txt" || true
llvm-objdump -s -j .xdata "$out/write.obj" > "$out/xdata.txt"

# The page routines and their harness.
clang --target=x86_64-pc-windows-msvc -c -o "$out/pages.obj" "$here/pages.s"
lld-link /nologo /entry:start /subsystem:console /nodefaultlib /dynamicbase /nxcompat \
  /highentropyva /largeaddressaware /incremental:no /Brepro "$out/kernel32.lib" \
  /out:"$out/pages.exe" "$out/pages.obj"
llvm-objdump -d --x86-asm-syntax=intel \
  --disassemble-symbols=rattle_map_pages,rattle_unmap_pages "$out/pages.obj" > "$out/rattle_pages.txt"

# The unwind check, one image per place where `inner` faults.
for case in 1 2 3; do
  { echo "CASE = $case"; cat "$here/unwind.s"; } > "$out/unwind$case.s"
  clang --target=x86_64-pc-windows-msvc -c -o "$out/unwind$case.obj" "$out/unwind$case.s"
  lld-link /nologo /entry:start /subsystem:console /nodefaultlib /dynamicbase /nxcompat \
    /highentropyva /largeaddressaware /incremental:no /Brepro "$out/kernel32.lib" \
    /out:"$out/unwind$case.exe" "$out/unwind$case.obj"
done
llvm-objdump -d --x86-asm-syntax=intel --disassemble-symbols=middle,inner "$out/unwind2.obj" > "$out/unwind-frames.txt"
