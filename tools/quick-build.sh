#!/bin/bash
# Quick build of the compiler, for trying a change to it: the given compiler compiles the dev
# worktree's compiler once (as stage 2 of bootstrap.sh does) and links it with the image of the
# last full bootstrap. No stages 3-5: the result is unoptimized and isn't checked for a fixed
# point, so sizes and timings are reported only from a full bootstrap.
#
# Run it on Windows after tools/sync-port.sh:
#   tools/quick-build.sh /work/compilers/rattle-win64-XXXXXXXX [OUT]
# OUT defaults to /work/compilers/rattle-quick. It fails if the compiler's foreign imports or the
# antt shims changed, since the image then has to be rebuilt by a full bootstrap.
#
# The new compiler reads only what it wrote itself, so this also builds the library with it, into
# OUT-lib: NAME.rti, NAME.rtc, NAME.rtb and NAME.win64.rto for each crate, as tools/win64_lib.py
# lays them out. Pass NAME=OUT-lib/NAME.rti to `rattle build --target x86_64-windows-nocrt`.
set -euo pipefail
container=${CONTAINER:-rattlewin}
given=${1:?usage: tools/quick-build.sh COMPILER [OUT]}
out=${2:-/work/compilers/rattle-quick}
export MSYS_NO_PATHCONV=1
docker exec "$container" bash -euo pipefail -c '
  given=$(realpath "$1"); out=$2
  cd /work/dev/rattle
  source bootstrap/steps.sh
  [ -x "$image" ] && [ -f "$workspace/rattle.imports" ] ||
    { echo "error: no image; run bootstrap.sh once" >&2; exit 1; }
  if pgrep -f "[.]/bootstrap[.]sh " > /dev/null; then
    echo "error: bootstrap.sh is running in this worktree" >&2; exit 1
  fi
  start=$(date +%s)
  rm -rf build/quick; mkdir -p build/quick
  generate_sources
  bootstrap/mounts/generate.sh
  compile "$given" build/quick compiler/cli/rattle
  source_step "$given" build/quick compiler/antt shims
  step "$given" build/quick rattle imports build/quick/*.object
  for file in rattle.imports antt.shims; do
    cmp -s "build/quick/$file" "$workspace/$file" ||
      { echo "error: $file changed; run a full bootstrap" >&2; exit 1; }
  done
  link "$given" build/quick rattle --image "$image"
  install build/quick/rattle "$out"
  echo "$out $(sha256sum "$out" | cut -c1-8) in $(( $(date +%s) - start )) s"

  lib=$out-lib
  rm -rf "$lib" build/quick-lib; mkdir -p "$lib" build/quick-lib
  for crate in $(crates library/std); do
    source_step "$out" build/quick-lib "$crate" interface
    source_step "$out" build/quick-lib "$crate" codegen-interface
    source_step "$out" build/quick-lib "$crate" bodies
    source_step "$out" build/quick-lib "$crate" object --target x86_64-windows-nocrt
    name=$(name "$crate")
    for pair in interface:rti codegen-interface:rtc bodies:rtb object:win64.rto; do
      install -m 644 "build/quick-lib/$name.${pair%%:*}" "$lib/$name.${pair#*:}"
    done
  done
  echo "$lib in $(( $(date +%s) - start )) s"
' quick "$given" "$out"
