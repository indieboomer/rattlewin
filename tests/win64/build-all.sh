#!/bin/bash
# Builds the Win64 libraries and every tests/win64 program with --baseline, -Oz and -O3.
#   bash build-all.sh RATTLE OUT        (in the container, from the Bazel workspace /work/dev/rattle)
# OUT/base/*.exe, OUT/oz/*.exe and OUT/o3/*.exe, each with its .map. Needs /work/win64_lib.py (tools/win64_lib.py).
set -euo pipefail
rattle=$1 out=$2
crates="core os access heap global alloc std"
bazel build --jobs=8 --output_groups=code $(for c in $crates; do echo //library/$c; done) 2>&1 | tail -1
python3 /work/win64_lib.py "$rattle" "$out/lib" | tail -1
mkdir -p "$out/base" "$out/oz" "$out/o3"
for test in tests/win64/*.rt; do
  name=$(basename "$test" .rt)
  for profile in base oz o3; do
    level=--baseline; [ $profile = oz ] && level=-Oz; [ $profile = o3 ] && level=-O3
    "$rattle" build --unproved $level --target x86_64-windows-nocrt --crate-name "$name" \
      --output "$out/$profile/$name.exe" --library-crates ${crates// /,} \
      $(for c in $crates; do echo $c=$out/lib/$c.rti; done) "$name=$test,core,std" 2>&1 | grep -v '^note:' || true
  done
done
