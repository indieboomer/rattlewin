# Rattle Win64

A Windows x64 target for [Rattle](https://github.com/anthropics/rattle). It compiles Rattle on Linux into standalone **PE32+ programs for Windows with no C runtime**: console programs that import only `KERNEL32.dll`, and with `--subsystem windows` programs with windows and OpenGL graphics that may also import `USER32`, `GDI32` and `OPENGL32`. They need nothing installed, and keep ASLR, NX, stack checks and unwind data.

```
rattle build --unproved -Oz --target x86_64-windows-nocrt --crate-name hello --output hello.exe ...
```

> **Status: experimental, working.** Console programs that compute, allocate memory and write to stdout/stderr, and programs that open windows, handle their messages and draw with GDI or OpenGL, build and run on Windows 10 x64, at `--baseline`, `-O3` and a new size profile `-Oz`. Windows output is not formally verified: builds use `--unproved` (see [Verification](#verification)). This project is independent of Anthropic.

## Results

Measured on Windows 10 x64. Every number links to a report with the method and raw data.

**Size** ([bench/size/SIZE_REPORT.md](bench/size/SIZE_REPORT.md)). C_min is the smallest CRT-free C build of the same program (Clang 18 + lld-link, or MSVC).

| program | Rattle `-Oz` | C_min | |
| --- | ---: | ---: | --- |
| B01: exit with code 42 | **1024 B** | 1024 B | tie: 1024 B is the smallest valid PE image with code |
| B02: hello world through `std::io` | **1024 B** | 1024 B | tie |
| B03: an 800 × 600 window, painted, closed by Esc or X | 3072 B | 2048 B | limit 10 KiB |
| B04: a turning OpenGL cube, six colored faces, depth buffer | 5120 B | 3584 B | limit 16 KiB |
| B05: a playable 3D maze made from a seed: walk, turn, walls, five pickups, exit, victory screen, restart | 12800 B | 7168 B | limit 64 KiB |
| six speed kernels together | **9216 B** | 13824 B (MSVC `/O1`) | smallest of all eight compilers and profiles tested |

**Speed** ([bench/speed/SPEED_REPORT.md](bench/speed/SPEED_REPORT.md)). Six kernels written the same way in Rattle and C; geometric mean of median times, relative to Clang `-O2`.

| compiler | time |
| --- | ---: |
| Clang 18 `-O2` | 1.00× |
| Clang 18 `-Oz` | 1.05× |
| **Rattle `-O3`** | **1.11×** |
| **Rattle `-Oz`** | **1.13×** |
| MSVC `/O2` | 1.19× |
| Rattle `--baseline` | 6.2× |

Rattle ties or wins on four kernels and loses on two: collatz (1.6×, also on Linux) and fib (1.3×; recursion pays for Win64 frame setup).

**Real code** ([bench/ports/PORT_REPORT.md](bench/ports/PORT_REPORT.md)). Twelve popular crates from crates.io, compiled with Rattle's Rust dialect: 6 build unchanged, 9 after small patches. All 9 give output identical to `rustc` on Linux and on Windows in all three profiles.

**Other Rattle compilers** ([bench/others/OTHERS_REPORT.md](bench/others/OTHERS_REPORT.md), [bench/speed/SPEED_REPORT.md](bench/speed/SPEED_REPORT.md#other-rattle-compilers)). Upstream Rattle builds only Linux programs; its code, run on Windows through a Linux-syscall loader, is as fast as ours on Linux, but every image is 374 KB and is not a Windows program. Five other Windows efforts were compared and tested, among them openrattleorg's preview Windows target and olekspa's PE linker.

## Try it

The test programs are in [tests/win64/prebuilt](tests/win64/prebuilt), built at `-Oz` and `-O3`. On Windows, with Python 3:

```powershell
powershell -File tests/win64/check.ps1 -Root tests/win64/prebuilt
```

It runs every program and checks exit codes, the exact bytes of `hello`, the window's size and pixels and the cube's turning from outside each program ([tests/win64/run-window.ps1](tests/win64/run-window.ps1)), plays the maze to the end twice by sending it keys ([tests/win64/run-maze.py](tests/win64/run-maze.py)), the PE structure ([tools/pe/pecheck.py](tools/pe/pecheck.py)), unwind-data coverage ([tools/pe/pdata_cover.py](tools/pe/pdata_cover.py)) and the `-Oz` size limits. [CI](.github/workflows/win64-check.yml) runs the same on a clean Windows machine, except opening the window, the cube and the maze (`-SkipGui`: a hosted runner has no desktop).

To build the compiler, see [docs/BUILDING.md](docs/BUILDING.md). It needs Docker, about 16 GB of RAM, and some hours for the first build.

## What works

- **Profiles.** `--baseline` (Rattle's bootstrap code generator), `-O3` (the optimizing generator), and `-Oz` (`-O3` tuned for size, with a link that drops every unused runtime routine). `-Oz --baseline` gives the baseline generator with the small link.
- **Runtime.** A Windows start routine, stack checks against the thread's real stack, memory pages through `VirtualAlloc`/`VirtualFree`, and `write` to stdout/stderr through `WriteFile`. Panics print their message to stderr and end the process.
- **Libraries.** Rattle's `core`, `alloc` and `std` as far as they need only those calls.
- **Calling Windows.** `unsafe extern "C"` functions of `KERNEL32`, and for `--subsystem windows` of `USER32`, `GDI32` and `OPENGL32`, from a closed list in the linker; each call goes through an adapter to Microsoft's x64 convention (by position, floats in `xmm0`-`xmm3`, shadow space); for up to four arguments it is a few register moves and a jump to one routine that the program's imports share. An `extern "C" fn` can be given to Windows to call, as a window procedure is: its adapter keeps what Microsoft's convention leaves to the callee and sets up Rattle's registers. Arguments and results of up to 8 bytes; pass larger ones by pointer.
- **The image.** A new PE32+ linker, with `.pdata`/`.xdata` for every function that has a frame, ASLR (high entropy) and NX. Rebuilds are byte-identical. Base relocations are written when data holds absolute addresses, but a load away from the preferred base is so far tested only with a hand-made image.

**Not yet.** Files, stdin, command-line arguments, threads, and DLLs other than those four. Hosting the compiler on Windows (`rattle.exe`): it runs on Linux or WSL2 and cross-compiles.

**Known bugs.** Two upstream `-O3` miscompiles involving narrowing to `u8`; `tests/win64/compute.rt` hits one, so it is marked as a known failure at `-Oz` and `-O3`. Details in [WIN64_STATUS.md](WIN64_STATUS.md).

## Verification

Upstream Rattle proves programs correct down to x86 machine code, for Linux. Its proofs do not cover the new pieces here: the PE linker, the Windows runtime, the Win64 frames and the `-Oz` changes. Windows builds therefore use `--unproved`. What stands in for proof is testing: exit codes and exact output on Windows, structural checks of every image, and differential tests against `rustc` and against C.

## Roadmap

The project started from a challenge: can Rattle beat the smallest hand-tuned CRT-free C build on five benchmarks ([Rattle_Win64_NoCRT.md](Rattle_Win64_NoCRT.md), in Polish)?

| benchmark | budget | state |
| --- | ---: | --- |
| B01: return 42 | 4 KiB | tie with C at 1024 B |
| B02: hello world | 6 KiB | tie with C at 1024 B |
| B03: Win32 window | 10 KiB | 3072 B; C 2048 B |
| B04: OpenGL cube | 16 KiB | 5120 B; C 3584 B |
| B05: procedural 3D game | 64 KiB | 12800 B; C 7168 B |

Progress and design notes are in [WIN64_STATUS.md](WIN64_STATUS.md).

## Repository layout

| path | what |
| --- | --- |
| [port/rattle/](port/rattle/) | the compiler changes: an overlay on upstream Rattle's `rattle/` folder. [CHANGES.md](port/rattle/CHANGES.md) lists the changed and new files |
| [tests/win64/](tests/win64/) | test runners, prebuilt images, the `write` routine's assembly harness |
| [tools/](tools/) | PE writer and checkers, library builder, overlay sync |
| [bench/](bench/) | size, speed and porting benchmarks with their reports |
| [docker/](docker/) | the Linux build image |

Upstream Rattle cannot be checked out on Windows (it has a file named `con.rs`), so the compiler is built in a Docker volume and this repository holds the overlay.

## License

Apache License 2.0, like upstream Rattle. See [LICENSE](LICENSE) and [NOTICE](NOTICE). Rattle is by Anthropic PBC; this port is not affiliated with Anthropic.
