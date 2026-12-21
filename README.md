# Rattle Win64

Can [Rattle](https://github.com/anthropics/rattle) fit a playable procedural 3D game into **64 KiB** and still produce a smaller Windows executable than hand-tuned C without the C runtime (CRT)?

Rattle Win64 is an independent, experimental Windows x64 port built around that question. The goal is a single native `.exe` that uses Windows system DLLs and needs no redistributables, external assets, or executable packer.

> **Status — Design stage.** The Windows target and the `-Oz` profile are planned. The figures below are size budgets. Benchmark results are pending.

## The challenge

| Benchmark | Size budget | What it must do |
| --- | ---: | --- |
| Return 42 | 4 KiB | Run a compiled Rattle entry point and exit with code 42 |
| Hello World | 6 KiB | Write to standard output and support redirection |
| Win32 window | 10 KiB | Open an 800 × 600 window, repaint, and handle close events |
| OpenGL cube | 16 KiB | Rotate a six-color cube with perspective and depth testing |
| Procedural 3D game | 64 KiB | Generate a maze from a seed, handle collisions, collect five items, unlock the exit, and restart |

Each benchmark has two independent goals. Stay within budget and beat the smallest valid C build by at least one byte. A tie counts as a tie. The target is **five wins out of five**.

## How we’ll measure

- Compare against hand-tuned CRT-free C builds using Clang/LLD and MSVC/LINK. Use the smallest passing C executable for each benchmark.
- Match functionality, rendering quality, error handling, and Windows ABI requirements. Test the game with the same seeds and recorded inputs.
- Measure the complete, unsigned, unpacked executable in bytes on disk. Include headers, imports, alignment padding, relocations, and unwind data.
- Run the measured binaries on Windows x64. Publish source, build commands, toolchain versions, hashes, and a breakdown of where the bytes went.

## Implementation plan

1. **Cross-compile from Linux or WSL2.** Reuse Rattle’s x86-64 code generators and internal object format. Add a PE32+ linker, Windows startup code, and Win64 calling convention adapters. Only the build host needs Linux.
2. **Add a size-first `-Oz` profile.** Remove unreachable runtime routines, merge safe duplicates, and weigh inlining and generic specialization against their final cost in bytes. Keep stack checks, ASLR, NX, and required unwind metadata.
3. **Build the graphics benchmarks.** Add Win32 callbacks, WGL context creation, OpenGL rendering, and keyboard input. Use the game to test whether savings on tiny programs carry over to real gameplay.
4. **Bring the compiler itself to Windows.** Build and test a native Windows-hosted compiler once cross-compilation works reliably.

## Verification scope

The initial port will use Rattle’s `--unproved` mode. Upstream’s Linux verification results do not cover the new PE linker, Windows runtime, or ABI adapters. Formal verification of the Windows target is a separate research goal.

This project is independent of Anthropic. See [upstream Rattle](https://github.com/anthropics/rattle) for the original language, compiler, and research.
