# Building the compiler

The compiler runs on Linux x86-64 (or WSL2) and makes Windows programs. Upstream Rattle cannot be checked out on NTFS (it has `antt/crates/antt-refiner/src/con.rs`), so on Windows all of this runs in Docker, in a named volume.

What it costs, measured once on Docker Desktop with 20 CPUs and 16 GB of RAM:

| step | time | peak memory |
| --- | ---: | ---: |
| upstream bootstrap (no compiler to start from) | 4 h 21 min | 7.3 GB |
| Win64 compiler, started from a Rattle compiler | about 24 min | |
| Win64 libraries and all test programs | about 3 min | |

Upstream asks for 32 GiB; 16 GB was enough.

## 1. Build container

```sh
docker build -t rattlewin-build:1 docker
docker volume create rattle-work
docker run -d --name rattlewin -v rattle-work:/work -v "$PWD":/host rattlewin-build:1 sleep infinity
```

`/host` is this repository. Everything below runs in the container (`docker exec -it rattlewin bash`).

## 2. Upstream compiler

```sh
git clone https://github.com/anthropics/rattle.git /work/rattle
cd /work/rattle && git checkout 3237c1496bb7566637d2bacf51c67d8c984d4e56
cd rattle && ./bootstrap.sh            # hours: builds AnTT, then stages 1–5
mkdir -p /work/compilers && cp build/rattle /work/compilers/rattle-upstream
```

## 3. Win64 compiler

The changes are an overlay ([port/rattle/](../port/rattle/)) copied over a second worktree:

```sh
cd /work/rattle && git worktree add -b win64 /work/dev 3237c1496bb7566637d2bacf51c67d8c984d4e56
```

From this repository's folder on the host, copy the overlay in (it strips Windows line endings):

```sh
bash tools/sync-port.sh rattlewin
```

Then, in the container, bootstrap from the upstream compiler. That skips the slow stage 1:

```sh
cd /work/dev/rattle && ./bootstrap.sh /work/compilers/rattle-upstream
h=$(sha256sum build/rattle | cut -c1-8); cp build/rattle /work/compilers/rattle-win64-$h
```

## 4. Libraries and tests

```sh
cp /host/tools/win64_lib.py /work/win64_lib.py
tr -d '\r' < /host/tests/win64/build-all.sh > /work/build-all.sh
cd /work/dev/rattle && bash /work/build-all.sh /work/compilers/rattle-win64-$h /work/out/win64
```

`OUT/lib` gets the Win64 library objects. `OUT/base`, `OUT/ozb`, `OUT/oz` and `OUT/o3` get each test program as `.exe` with its linker map. Copy them to Windows and check them:

```powershell
docker cp rattlewin:/work/out/win64 build\win64
powershell -File tests\win64\check.ps1 -Root build\win64
```

## Building your own program

```sh
L=/work/out/win64/lib; c="core os access heap global alloc std"
/work/compilers/rattle-win64-$h build --unproved -Oz --target x86_64-windows-nocrt \
  --crate-name app --output app.exe --library-crates ${c// /,} \
  $(for x in $c; do echo $x=$L/$x.rti; done) app=app.rt,core,std
```

`main` returns `u8`, which becomes the exit code. See `port/rattle/tests/win64/` for examples.

## Quick rebuilds while changing the compiler

A full bootstrap takes about 25 minutes. To try a change, sync the overlay and run

```bash
bash tools/sync-port.sh
bash tools/quick-build.sh /work/compilers/rattle-win64-XXXXXXXX
```

It compiles the dev tree's compiler once with the given one (stage 2 of `bootstrap.sh`, about 40 s), links it with the image of the last full bootstrap into `/work/compilers/rattle-quick`, and builds the library with it into `/work/compilers/rattle-quick-lib` (about 3.5 min). Pass `NAME=/work/compilers/rattle-quick-lib/NAME.rti` to `rattle build`. It refuses to run while `bootstrap.sh` runs, and stops if the compiler's foreign imports changed, since the image then has to be rebuilt. The result is unoptimized and has no fixed-point check: take sizes and timings from a full bootstrap.
