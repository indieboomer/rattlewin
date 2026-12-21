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
