# Prebuilt test images

The `tests/win64/*.rt` programs (in `port/rattle/tests/win64/`), built at `-Oz` and `-O3` by
`rattle-win64-e5bb344f` (sha256 `e5bb344fa086cd09fee01e4389ff149c5d4517d4b15c1054e10abdbd953b06b0`,
from `win64` branch commit `8b9fb31b2` of the fork). Each `.exe` has its linker map next to it,
which `tools/pe/pdata_cover.py` reads.

CI runs `tests/win64/check.ps1` on them. Rebuild with `tests/win64/build-all.sh` in the build container
and copy `OUT/oz` and `OUT/o3` here when the compiler changes.
