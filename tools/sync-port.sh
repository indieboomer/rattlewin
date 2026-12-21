#!/bin/bash
# Copies the overlay in port/rattle/ over the dev worktree (/work/dev) in the build container, on branch win64.
#   tools/sync-port.sh [CONTAINER]
set -euo pipefail
container=${1:-rattlewin}
here=$(cd "$(dirname "$0")/.." && pwd)
export MSYS_NO_PATHCONV=1
docker exec "$container" bash -euo pipefail -c '
  cd /work/dev
  [ "$(git branch --show-current)" = win64 ] || { echo "not on win64" >&2; exit 1; }
  cd /host/port/rattle
  find . -type f | while read -r f; do
    mkdir -p "/work/dev/rattle/$(dirname "$f")"
    # The overlay is edited on Windows; keep LF endings in the tree.
    tr -d "\r" < "$f" > "/work/dev/rattle/$f"
  done
  cd /work/dev && git status --short
'
