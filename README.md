# Rattle for Windows

**Tiny, standalone Windows programs from [Rattle](https://github.com/anthropics/rattle).** A playable 3D maze in 12.5 KB, a spinning OpenGL cube in 5 KB, hello world in 1 KB. No C runtime, no installer, nothing to ship but the `.exe`.

<table>
<tr>
<td><img src="docs/img/maze.png" width="400" alt="B05: the 3D maze, a corridor with a yellow pickup"></td>
<td><img src="docs/img/cube.png" width="400" alt="B04: the OpenGL cube"></td>
</tr>
<tr>
<td align="center"><b>B05</b>: a 3D maze game, <b>12,800 bytes</b></td>
<td align="center"><b>B04</b>: an OpenGL cube, <b>5,120 bytes</b></td>
</tr>
</table>

## What is this?

[Rattle](https://github.com/anthropics/rattle) is Anthropic's programming language and compiler: a dialect of Rust whose compiler proves programs correct down to x86 machine code. Upstream Rattle builds Linux programs only.

This project adds a **Windows x64 target**. The compiler runs on Linux (or WSL2) and writes native Windows executables:

- **Standalone.** Each `.exe` imports only Windows' own DLLs (`KERNEL32`, and for graphical programs `USER32`, `GDI32` and `OPENGL32`). No C runtime, no redistributable, no DLL of ours.
- **Small.** A new size profile, `-Oz`, keeps only the code a program reaches. Hello world is 1,024 bytes, the smallest a valid Windows executable with code can be.
- **Real Windows programs.** Console and GUI subsystems, window procedures that Windows calls back, OpenGL through WGL, ASLR and NX, stack-overflow checks, and unwind data for every function, so debuggers and crash dumps can walk the stack.
- **Fast.** At `-O3` the code runs within about 10% of Clang `-O2` on our benchmarks, ahead of MSVC `/O2`.

```sh
rattle build --unproved -Oz --target x86_64-windows-nocrt --subsystem windows \
    --crate-name maze --output maze.exe ...
```

> **Status: experimental, working.** Everything below builds and runs on Windows 10 x64. Windows output is not yet covered by Rattle's proofs, so builds use `--unproved` (see [Verification](#verification)). This is an independent project, not affiliated with Anthropic.

## Results

The project started as a challenge ([spec](Rattle_Win64_NoCRT.md), in Polish): five programs, each with a size budget, measured against the smallest hand-tuned C build of the same program with no C runtime (Clang 18 + lld-link, or MSVC).

| | program | budget | Rattle `-Oz` | smallest C |
| --- | --- | ---: | ---: | ---: |
| B01 | exit with code 42 | 4 KiB | **1,024 B** | 1,024 B |
| B02 | hello world through `std::io` | 6 KiB | **1,024 B** | 1,024 B |
| B03 | an 800 × 600 window, painted, closed by Esc or X | 10 KiB | **3,072 B** | 2,048 B |
| B04 | a turning OpenGL cube with a depth buffer | 16 KiB | **5,120 B** | 3,584 B |
| B05 | a 3D maze game: made from a seed, walls, five pickups, exit, victory screen, restart | 64 KiB | **12,800 B** | 7,168 B |

All five are within budget. B01 and B02 tie C at the format's minimum; B03-B05 are 1.4-1.8× C. Each is tested on Windows from outside the program: exit codes, exact output, window size and pixels, and for B05 a script that plays the maze to the end, twice. Details: [bench/size/SIZE_REPORT.md](bench/size/SIZE_REPORT.md).

**Speed** ([bench/speed/SPEED_REPORT.md](bench/speed/SPEED_REPORT.md)). Six kernels written the same way in Rattle and C, geometric mean of median times relative to Clang `-O2`:

| Clang `-O2` | Clang `-Oz` | **Rattle `-O3`** | **Rattle `-Oz`** | MSVC `/O2` |
| ---: | ---: | ---: | ---: | ---: |
| 1.00× | 1.05× | **1.11×** | **1.13×** | 1.19× |

All six kernels together are 9,216 bytes at `-Oz`, the smallest of the eight compilers and profiles tested.

**Real code** ([bench/ports/PORT_REPORT.md](bench/ports/PORT_REPORT.md)). Twelve popular crates from crates.io: 6 build unchanged, 9 after small patches, and all 9 give output identical to `rustc`, on Linux and on Windows.

**Other Rattle compilers for Windows** ([bench/others/OTHERS_REPORT.md](bench/others/OTHERS_REPORT.md)). Five other efforts were compared and, where possible, run. Of them, this is the only one with a size profile, unwind data for every function, and calls into windowing and OpenGL.

## Try it

Prebuilt test programs are in [tests/win64/prebuilt](tests/win64/prebuilt), at `-Oz` and `-O3`. Run `oz/maze.exe` and walk with the arrow keys or WASD: collect the five yellow cubes, then find the exit.

To check all of them on Windows (Python 3 needed):

```powershell
powershell -File tests/win64/check.ps1 -Root tests/win64/prebuilt
```

It runs every program and checks exit codes, `hello`'s exact bytes, the window and the cube from outside ([run-window.ps1](tests/win64/run-window.ps1)), plays the maze through ([run-maze.py](tests/win64/run-maze.py)), and checks each image's PE structure ([pecheck.py](tools/pe/pecheck.py)), unwind coverage ([pdata_cover.py](tools/pe/pdata_cover.py)) and size. [CI](.github/workflows/win64-check.yml) runs the same on a clean Windows machine, except the graphical programs (`-SkipGui`: no desktop there).

## Calling Windows from Rattle

Declare the functions you need and call them; the compiler adds the adapters to Microsoft's calling convention. This is how [the maze](port/rattle/tests/win64/maze.rt) opens its window and draws:

```rust
unsafe extern "C" {
    fn CreateWindowExA(ex_style: u32, class: *const u8, title: *const u8, style: u32,
                       x: i32, y: i32, width: i32, height: i32,
                       parent: usize, menu: usize, instance: usize, parameter: usize) -> usize;
    fn glVertex3f(x: f32, y: f32, z: f32);
}

// Windows calls this back: a window procedure.
extern "C" fn procedure(window: usize, message: u32, w: usize, l: isize) -> isize { ... }
```

Functions come from a closed list in the linker (KERNEL32 for every program; USER32, GDI32 and OPENGL32 for `--subsystem windows`). Arguments and results of up to 8 bytes cross directly; pass larger ones by pointer.

## How it works

- **A PE32+ linker** written in Rattle: sections, imports, base relocations, and `.pdata`/`.xdata` unwind data for every function with a frame. Rebuilds are byte-identical.
- **A Windows runtime**: a start routine, stack checks against the thread's real stack, memory through `VirtualAlloc`, and output through `WriteFile`. Panics print their message and end the process.
- **Win64 frames** in both of Rattle's code generators, the simple `--baseline` one and the optimizing `-O3`.
- **`-Oz`**: `-O3` tuned for size, with a link that keeps only what the program reaches.
- **Adapters** between Rattle's convention and Microsoft's: for most calls a few register moves and a jump to one routine that all of a program's imports share.

Design notes and the log of how each piece was built: [WIN64_STATUS.md](WIN64_STATUS.md).

## Status and limits

**Works:** console and GUI programs; Rattle's `core`, `alloc` and the parts of `std` that need only memory and output; calls into the four DLLs above, and callbacks from Windows.

**Not yet:** files, stdin, command-line arguments, threads, other DLLs. The compiler itself does not run on Windows yet (no `rattle.exe`): it runs on Linux or WSL2 and cross-compiles.

**Known bugs:** two upstream `-O3` miscompiles when narrowing to `u8`; one test hits one, so it is marked as a known failure. Details in [WIN64_STATUS.md](WIN64_STATUS.md) and [docs/upstream-bugs](docs/upstream-bugs/README.md).

## Verification

Upstream Rattle proves programs correct down to machine code, for Linux. Those proofs do not cover the new pieces here (the PE linker, the Windows runtime, Win64 frames, the adapters, `-Oz`), so Windows builds use `--unproved`. In their place is testing: every program run on Windows and checked from outside, structural checks of every image, and differential tests against `rustc` and against C. The compiler still checks itself: each full build compiles the compiler with itself until two rounds give the same bytes.

## Building the compiler

See [docs/BUILDING.md](docs/BUILDING.md). It needs Docker and about 16 GB of RAM. The first build takes a few hours; after that a full self-checking rebuild takes about 25 minutes, and a quick rebuild for trying a change about 4 minutes.

Upstream Rattle cannot be checked out on Windows (it has a file named `con.rs`), so the compiler is built in a Docker volume and this repository holds the changes as an overlay.

| path | what |
| --- | --- |
| [port/rattle/](port/rattle/) | the compiler changes, an overlay on upstream's `rattle/` folder; [CHANGES.md](port/rattle/CHANGES.md) lists every changed and new file |
| [tests/win64/](tests/win64/) | test programs, runners and prebuilt images |
| [bench/](bench/) | size, speed, porting and comparison benchmarks, with C references and reports |
| [tools/](tools/) | PE checkers, library builder, overlay sync, quick rebuild |
| [docker/](docker/) | the Linux build image |

## License

Apache License 2.0, like upstream Rattle. See [LICENSE](LICENSE) and [NOTICE](NOTICE). Rattle is by Anthropic PBC; this port is independent and not affiliated with Anthropic.
