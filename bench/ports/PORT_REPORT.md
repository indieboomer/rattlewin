# Porting report: real Rust crates on Rattle

Done 2026-12-22, following [PLAN.md](PLAN.md). Twelve crates from crates.io, vendored with `cargo vendor` (versions below) and default features off. Each is compiled as `.rs` files in Rattle's Rust dialect with `--unproved`, and so is a test program that uses it ([tests/](tests/)). The test's stdout must equal that of the same program built by `rustc` 1.98 against the same crate ("matches").

Compiler: `rattle-win64-d739c44c` for Linux; `rattle-win64-e5bb344f` for Win64 (it adds the `report` routine, see below).

## Results

| crate | version | lines | out of the box | after patching | patch | matches rustc (Linux `-O3`) | matches rustc (Windows: `--baseline`, `-Oz`, `-O3`) |
| --- | --- | ---: | --- | --- | ---: | --- | --- |
| base64 | 0.22.1 | 6967 | **builds** | | 0 | yes | yes, all 3 profiles |
| bitflags | 2.13.2 | 6018 | **builds** | | 0 | yes | yes, all 3 profiles |
| crc32fast (+ cfg-if) | 1.5.6 | 2164 | **builds** | | 0 | yes | yes, all 3 profiles |
| fastrand | 2.5.0 | 970 | **builds** | | 0 | yes | yes, all 3 profiles |
| ryu | 1.0.23 | 2763 | **builds** | | 0 | yes | yes, all 3 profiles |
| unicode-width | 0.2.3 | 23234 | **builds** | | 0 | yes | yes, all 3 profiles |
| itoa | 1.0.19 | 494 | raw slice-pointer cast | **builds** | 1 line | yes | yes, all 3 profiles |
| miniz_oxide (+ adler2) | 0.8.9 | 6948 | `Box<[T]>` → `Box<[T; N]>` missing; `Cell<[u8]>` | **builds** | 31 lines | yes | yes, all 3 profiles |
| hashbrown | 0.15.5 | 22213 | generic constants; overrides of provided methods | **builds** | 337 lines, 274 of them deleted overrides | yes | yes, all 3 profiles |
| memchr | 2.8.4 | 15859 | `union` (in `memmem`) | `core::arch` | `memmem` cut, then blocked | — | — |
| smallvec | 1.16.7 | 4415 | `union`; parse of a disabled `default fn` | raw pointers to slices | 114 lines, then blocked | — | — |
| arrayvec | 0.7.9 | 2448 | `PartialEq<[T]>`, `PartialEq<str>` | `&mut str`; raw pointers to slices | 114 lines, then blocked | — | — |

- **6 of 12 build unchanged.** All of them match `rustc` exactly.
- **9 of 12 build after patching.** The patches are mechanical and in [patches/](patches/). All 9 match `rustc`.
- **3 stay blocked:** memchr, smallvec and arrayvec.

## What blocks, ranked by crates hit

| gap | crates | kind | work to fix |
| --- | --- | --- | --- |
| Overriding a trait's provided method (`clone_from`, `fold`, `lt`, `size_hint`…) is refused as `final` | hashbrown, smallvec, arrayvec | language rule | Deleting the override is always correct but slower; [drop_overrides.py](drop_overrides.py) does it from the build log. The real fix is in the language. |
| Raw pointers to slices and `str` (`*mut [T]`, `drop_in_place` on a slice, `&mut str`) | smallvec, arrayvec, itoa | language | Core to collection crates. The largest blocker. |
| Unsized types as trait arguments and impls on slices (`PartialEq<[T]>`, `SliceIndex<[T]>`, `impl Trait for [T]`) | arrayvec, smallvec, hashbrown | language | Removing the impls loses API. |
| A constant that depends on a type parameter (`size_of::<T>()`, `MaybeUninit::uninit()` in an impl) | hashbrown, arrayvec | language | Mechanical: a `const fn` in its place. |
| `union` | memchr, smallvec | language | Listed as missing in Rattle's guide. |
| `core::arch` (SIMD intrinsics) | memchr | language and library | The target fixes `target_arch = "x86_64"`, so x86 SIMD paths are always compiled. |
| Library gaps: `LayoutErr`, `Box<[T]>: TryFrom`, `Cell::as_slice_of_cells` | smallvec, miniz_oxide | `std` | Small additions to Rattle's `std`. |
| Code under a false `cfg` is still parsed and checked (`union`, `default fn`) | smallvec | front end | Erase before checking, as `rustc` does. |

Not hit by these crates, but needed elsewhere: procedural macros (serde, thiserror, clap derive), `build.rs`, `asm!`, `static mut`, `repr(packed)`.

## Win64

All 9 crates that build on Linux also build for `x86_64-windows-nocrt` in `--baseline`, `-Oz` and `-O3`. All 27 programs run on Windows 10 with stdout identical to `rustc`'s ([run.ps1](run.ps1)).

One runtime change was needed. Code in the Rust dialect can panic: an overflow, an index, an `unwrap`. Its panic path calls the `report` system call, which the Win64 runtime lacked, so every crate failed to link. `report` is now a 12-byte routine that jumps to the `write` routine with file 2 (`runtime/src/win64.rt`). A panic then prints its message to stderr and ends with STATUS_ILLEGAL_INSTRUCTION, as an abort does.

| profile | image sizes of the 9 tests | `rustc` 1.98 release (with `std`, for scale only) |
| --- | --- | --- |
| `--baseline` | 324–742 KB | |
| `-O3` | 124–250 KB | |
| `-Oz` | 105–212 KB | 131–179 KB |

The `-Oz` images are 100 KB or more, unlike `hello.rt`'s 1536 B. In `itoa`'s, for example:
- the heap is 30 KB;
- the table runtime is 30 KB;
- formatting is 8 KB.

`println!` formats through `dyn` and function pointers, which O3 doesn't specialize, so the table runtime comes back. Shrinking these is the next step for size: a smaller heap for one thread, and specializing formatting. `rustc`'s images link `std` and the CRT at `-O3`, so they are not a fair size baseline.

## Upstream compiler and rattle-win

The test was repeated with upstream `rattle-upstream-f33002fb` (Linux, its own libraries) on the same patched sources. It builds the same 9 crates and fails on the same 3, in both `--baseline` and `-O3`. All 9 programs match `rustc` in both profiles. So none of the porting results depend on our Win64 changes.

The `-O3` Linux ELF files of both compilers were also bundled into `.exe` files with [rattle-win](https://github.com/mohamedmastouri-hue/rattle-win), a loader that runs Linux programs on Windows (with the stack fix in [../speed/rattle-win-stack.patch](../speed/rattle-win-stack.patch)). All 18 match `rustc` on Windows. Each is about 375 KB more than the native Win64 image, the size of the loader. See the speed report for the search of other Rattle compilers.

## Reproducing

```
# Windows: vendor, and rustc's expected output
cd build\ports\vendorer; cargo vendor --versioned-dirs ..\vendor; cargo build --release --offline
# copy vendor to patched and apply bench\ports\patches\*.patch there
# container, from /work/dev/rattle
bash /host/bench/ports/build.sh RATTLE /work/ports/patched OUT linux o3
WIN64_LIB=.../lib bash /host/bench/ports/build.sh RATTLE /work/ports/patched OUT win64 oz
# Windows
.\bench\ports\run.ps1 -Root build\ports\out -Expected build\ports\expected
```
