#!/bin/bash
# Builds each porting test (bench/ports/tests/<crate>.rs) with Rattle, against the vendored crate.
#   bash build.sh RATTLE VENDOR OUT TARGET PROFILE   TARGET: linux | win64; PROFILE: base | oz | o3
# Run in the container from /work/dev/rattle. For win64, WIN64_LIB names the library interfaces.
# Writes OUT/<target>-<profile>/<crate>[.exe] and <crate>.log (the compiler's output).
set -uo pipefail
rattle=$1 vendor=$2 out=$3 target=$4 profile=$5 src=${SRC_DIR:-/host/bench/ports}
crates="core os access heap global alloc std"
case $profile in base) level=--baseline ;; oz) level=-Oz ;; o3) level=-O3 ;; esac
if [ "$target" = win64 ]; then
  lib=$WIN64_LIB; ext=.exe; targeting="--target x86_64-windows-nocrt"
else
  lib=${LINUX_LIB:-bazel-bin/library}; ext=; targeting=
fi
dir=$out/$target-$profile; mkdir -p "$dir"

# crate | folder | edition | features | dependencies
table="
itoa|itoa-1.0.19|2021|default|
ryu|ryu-1.0.23|2021|default|
memchr|memchr-2.8.4|2021||
smallvec|smallvec-1.16.7|2018|default|
arrayvec|arrayvec-0.7.9|2018||
bitflags|bitflags-2.13.2|2021|default|
base64|base64-0.22.1|2018|alloc|
cfg_if|cfg-if-1.0.5|2018|default|
crc32fast|crc32fast-1.5.6|2021||cfg_if
fastrand|fastrand-2.5.0|2018||
adler2|adler2-2.0.1|2021||
miniz_oxide|miniz_oxide-0.8.9|2021|with-alloc|adler2
unicode_width|unicode-width-0.2.3|2021||
hashbrown|hashbrown-0.15.5|2021||
"
declare -A folder edition features deps
while IFS='|' read -r name f e feats d; do
  [ -z "$name" ] && continue
  folder[$name]=$f; edition[$name]=$e; features[$name]=$feats; deps[$name]=$d
done <<< "$table"

libs() {
  if [ "$target" = win64 ]; then for c in $crates; do echo $c=$lib/$c.rti; done
  else for c in $crates; do echo $c=$lib/$c/$c.rti; done; fi
}

for test in "$src"/tests/*.rs; do
  name=$(basename "$test" .rs)
  [ -n "${ONLY:-}" ] && [ "$name" != "$ONLY" ] && continue
  args=() order=()
  for dep in ${deps[$name]//,/ }; do order+=("$dep"); done
  order+=("$name")
  for c in "${order[@]}"; do
    args+=(--edition "$c/${edition[$c]}")
    for feature in ${features[$c]//,/ }; do args+=(--feature "$c/$feature"); done
    root="$c=$vendor/${folder[$c]}/src/lib.rs"
    for dep in ${deps[$c]//,/ }; do root+=",$dep"; done
    args+=("$root,core,std")
  done
  start=$(date +%s.%N)
  "$rattle" build --unproved $level $targeting --crate-name "t_$name" --output "$dir/$name$ext" \
    --library-crates ${crates// /,} $(libs) "${args[@]}" --edition "t_$name/2021" \
    "t_$name=$test,$name,core,std" > "$dir/$name.log" 2>&1
  status=$?
  end=$(date +%s.%N)
  printf "%-14s %-10s %s %6.2fs\n" "$name" "$target-$profile" "$([ $status = 0 ] && echo built || echo FAILED)" "$(echo "$end - $start" | awk '{print $1-$3}')"
done
