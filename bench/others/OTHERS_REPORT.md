# Other Rattle-on-Windows projects, compared and tested

Measured on 22 December 2026 on one machine: Intel Core i9-10900F, Windows 10 Pro 19045. Times are the median of
7 runs (score workloads) or 5 runs (speed kernels) of the whole process, as `bench/speed/run.ps1` takes them.
Every run's exit code was checked against the workload's checksum.

| Project | What it is | Makes Windows programs from Rattle? | Tested here |
|---|---|---|---|
| **this repo** (`x86_64-windows-nocrt`) | Rattle fork whose compiler, on Linux, writes PE32+ with no C runtime: `--baseline`, `-Oz` and `-O3`, `.pdata` unwind data, Win64 FFI both ways (WinAPI, GUI, OpenGL, `WndProc` callbacks) | yes | B01–B05, speed, ports |
| [openrattleorg/rattle](https://github.com/openrattleorg/rattle) | Active community fork. Has a preview Windows target (`x86_64-windows`, issues #291/#294): `link_windows`, a std with threads, `extern "win64"` imports from a closed list of 90 functions (`kernel32`, `ws2_32`, `iphlpapi`, `bcryptprimitives`), a Lean/AnTT model of those Windows functions (`win-model`) | yes, built from source only (no download) | see below |
| [olekspa/rattle-windows-compiler](https://github.com/olekspa/rattle-windows-compiler) | The compiler hosted on Windows (a byte-identical self-rebuild is reported), and a PE linker in Python (`port/bootstrap/pe_link`) | yes, through its Python linker | its linker, on upstream `-O3` objects |
| [mohamedmastouri-hue/rattle-win](https://github.com/mohamedmastouri-hue/rattle-win) | A loader that runs Linux ELF programs on Windows | runs Linux binaries; no PE of the program | earlier: `bench/speed/SPEED_REPORT.md` |
| [Krisb337/rattle `windows-performance`](https://github.com/Krisb337/rattle/tree/windows-performance) | An experiment: one function shape (`score(x: u32, y: u32) -> u32` of `wrapping_*`) becomes AVX2 MASM after an algebraic simplifier, linked by MSVC with the static CRT | only that one function shape | its two workloads |
| [SmitVadodariya/rattle](https://github.com/SmitVadodariya/rattle) | Ports AnTT (the proof checker) to a Windows host; its report says `rattle/compiler/` is untouched and checks are `cargo check --target x86_64-pc-windows-msvc` from Linux | no | nothing to run: no compiler change |

## Krisb337: the `score` workloads

Its two sources (`windows/score.rt`, the square of `x + y` written out, and `windows/quartic.rt`, the fourth power)
as whole programs: 65,536 pairs from an LCG, the wrapping sum taken 20,000 (square) or 10,000 (fourth power)
times, one element changed each round so that no compiler can hoist the sum
([`krisb337/`](krisb337/)). Krisb337's generated `score_sum` (`compile.cmd`, its `optimized.obj`) is called by a C
loop with the same data. Its own `compare.py 2` and `compare.py 4` were also run and reproduce the README's shape:
at 65,536 pairs `optimized` takes 8.95 µs (square) and 10.4 µs (fourth power), as fast as Rust `-O3` given the
factored form by hand.

| Variant | square, µs/sum | 4th power, µs/sum | `.exe` bytes |
|---|---:|---:|---:|
| Krisb337 `optimized` (AVX2, factored), MSVC `/O2 /MT` harness | **9.0** | **10.1** | 108,032 |
| clang `-O2 -mavx2`, no CRT | 9.5 | 21.7 | 2,560 |
| **Rattle `-O3` (this repo)** | 12.3 | 43.4 | 38,912 |
| clang `-O2` (SSE2), no CRT | 16.0 | 87.8 | 2,560–3,072 |
| upstream `-O3` objects, olekspa's linker | 12.6 | 42.5 | 2,560 |
| **Rattle `-Oz` (this repo)** | 49.5 | 180.8 | 2,048 |

All variants give checksums 224 and 64.

Krisb337's simplifier rewrites the sum of 16 products as `(x + y)^4` with two squarings, which no general compiler
here does, and its loop is AVX2. It accepts only this function shape: it is not a compiler for Rattle programs.

## olekspa: its PE linker on upstream `-O3` code

Its repo ships no seed compiler and no prepared workspace (the README says its commands "do not provision a clean
machine"), so `rattle.exe` itself was not rebuilt. Its linker, though, writes a PE by itself for a program that
uses no Windows service. So each kernel was compiled on Linux by upstream `rattle-upstream-f33002fb`
(`bodies`, then `object -O3 --whole-program --no-fallback`, as its `check_release.py` does) and linked with
`python3 -m port.bootstrap.pe_link` (`build/olek.sh` in the container steps).

| kernel | clang -O2 | **this repo -O3** | **this repo -Oz** | olekspa linker, upstream -O3 | upstream -O3 ELF via rattle-win |
|---|---:|---:|---:|---:|---:|
| fib | 272.9 | 355.6 | 358.2 | 266.5 | 277.6 |
| sieve | 248.1 | 251.3 | 319.4 | 244.5 | 263.7 |
| collatz | 209.8 | 332.1 | 332.1 | 328.9 | 332.5 |
| heapsort | 393.3 | 367.5 | 345.0 | 373.6 | 364.8 |
| fnv | 178.4 | 179.8 | 178.8 | 180.4 | 179.8 |
| matmul | 182.2 | 178.7 | 188.8 | 175.6 | 177.8 |
| bytes (fib) | 2,560 | 38,400 | **1,024** | 1,536 | 374,495 |

ms, whole process. Same code as upstream `-O3`, so the same speed; on `fib` (calls) it is faster than this repo's
`-O3`, which keeps `rbp` and opens a Win64 frame for unwind data. olekspa's images have no unwind data ("Rattle
frames lack Windows unwind metadata").

Our correctness programs through its linker: `exit42` 42, `generic` 77, `frames` 61, `overflow` 0, `deep`
0x80000003 (a trap, as here); `compute` 0xC0000005, which is upstream's `-O3` bug
(`docs/upstream-bugs/`), as in this repo's `-O3`. `hello` does not link: writing needs its native runtime objects,
built by MSVC in a prepared workspace that the repo does not include. GUI (B03/B04) is out of its scope: "general
C imports ... remain unsupported".

## openrattleorg

A community fork of Rattle with a preview `x86_64-windows` target (`compiler/backend/windows`, `link_windows`). From its sources and documentation, not yet measured here:

- a fuller `std` for Windows than ours, threads included, and 416 of its 423 test programs passing by its own count;
- `rattle build` only at `--baseline`; `-O3` through a separate `object` step; no size profile;
- no unwind data, so debuggers and Windows' exception handling cannot walk its frames, as its documentation says;
- a closed list of 90 imported functions (KERNEL32, WS2_32, IPHLPAPI, bcryptprimitives) with no `USER32`, `GDI32` or `OPENGL32`, so B03-B05 cannot be built with it except through a DLL of one's own (`--image`);
- a model of 88 Windows functions for its proofs (`win-model`).

Measuring it needs its own compiler bootstrapped from its sources, which is the next step of this comparison.
