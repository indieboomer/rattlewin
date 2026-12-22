#!/bin/bash
# Builds the Win64 libraries and every tests/win64 program with --baseline, -Oz --baseline, -Oz
# (O3 for size) and -O3.
#   bash build-all.sh RATTLE OUT        (in the container, from the Bazel workspace /work/dev/rattle)
# OUT/base, OUT/ozb, OUT/oz and OUT/o3 hold the .exe files, each with its .map. Needs /work/win64_lib.py (tools/win64_lib.py).
set -euo pipefail
rattle=$1 out=$2
crates="core os access heap global alloc std"
bazel build --jobs=8 --output_groups=code $(for c in $crates; do echo //library/$c; done) 2>&1 | tail -1
python3 /work/win64_lib.py "$rattle" "$out/lib" | tail -1
mkdir -p "$out/base" "$out/ozb" "$out/oz" "$out/o3"
for test in tests/win64/*.rt; do
  name=$(basename "$test" .rt)
  # A program with windows says so in its docs, and is built for the GUI subsystem.
  subsystem=console
  grep -q -- '--subsystem windows' "$test" && subsystem=windows
  for profile in base ozb oz o3; do
    case $profile in base) level=--baseline ;; ozb) level="-Oz --baseline" ;; oz) level=-Oz ;; o3) level=-O3 ;; esac
    "$rattle" build --unproved $level --target x86_64-windows-nocrt --subsystem $subsystem --crate-name "$name" \
      --output "$out/$profile/$name.exe" --library-crates ${crates// /,} \
      $(for c in $crates; do echo $c=$out/lib/$c.rti; done) "$name=$test,core,std" 2>&1 | grep -v '^note:' || true
  done
done
