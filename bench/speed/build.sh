#!/bin/bash
# Builds the speed kernels in the container, from the Bazel workspace /work/dev/rattle:
#   bash build.sh RATTLE LIB OUT     LIB: the Win64 library interfaces (build-all.sh's OUT/lib)
# OUT/<variant>/<kernel>.exe for Windows, and OUT/linux-*/<kernel> for Linux.
set -euo pipefail
rattle=$1 lib=$2 out=$3 src=${SRC_DIR:-/host/bench/speed}
crates="core os access heap global alloc std"
kernels="empty fib sieve collatz heapsort fnv matmul"
mkdir -p "$out"

for kernel in $kernels; do
  for profile in base ozb oz o3; do
    case $profile in base) level=--baseline ;; ozb) level="-Oz --baseline" ;; oz) level=-Oz ;; o3) level=-O3 ;; esac
    mkdir -p "$out/rattle-$profile"
    "$rattle" build --unproved $level --target x86_64-windows-nocrt --crate-name "$kernel" \
      --output "$out/rattle-$profile/$kernel.exe" --library-crates ${crates// /,} \
      $(for c in $crates; do echo $c=$lib/$c.rti; done) "$kernel=$src/rattle/$kernel.rt,core,std" 2>&1 | grep -v '^note:' || true
  done
  # The same Rattle source for Linux, with the Bazel-built libraries.
  for profile in base o3; do
    level=--baseline; [ $profile = o3 ] && level=-O3
    mkdir -p "$out/linux-rattle-$profile"
    "$rattle" build --unproved $level --crate-name "$kernel" --output "$out/linux-rattle-$profile/$kernel" \
      --library-crates ${crates// /,} $(for c in $crates; do echo $c=bazel-bin/library/$c/$c.rti; done) \
      "$kernel=$src/rattle/$kernel.rt,core,std" 2>&1 | grep -v '^note:' || true
  done
done

# C with Clang and lld-link, as the size benchmarks build it, at -O2 and -Oz.
cat > "$out/kernel32.def" <<'DEF'
LIBRARY KERNEL32.dll
EXPORTS
ExitProcess
DEF
llvm-dlltool -m i386:x86-64 -d "$out/kernel32.def" -l "$out/kernel32.lib"
for opt in O2 Oz; do
  mkdir -p "$out/c-clang-$opt"
  for kernel in $kernels; do
    clang --target=x86_64-pc-windows-msvc -$opt -ffreestanding -fno-builtin -fno-stack-protector \
      -mno-stack-arg-probe -fasynchronous-unwind-tables -c -o "$out/c-clang-$opt/$kernel.obj" "$src/c/$kernel.c"
    lld-link /nologo /entry:start /subsystem:console /nodefaultlib /dynamicbase /nxcompat /incremental:no \
      /Brepro "$out/kernel32.lib" /out:"$out/c-clang-$opt/$kernel.exe" "$out/c-clang-$opt/$kernel.obj" >/dev/null
  done
done
clang --version | head -1 > "$out/versions.txt"
"$rattle" --version 2>/dev/null | head -1 >> "$out/versions.txt" || echo "rattle $(basename $rattle)" >> "$out/versions.txt"
