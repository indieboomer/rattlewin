# Porting test: real Rust crates on Rattle

Runs after `-Oz` on O3 and the speed benchmarks. The question: can this compiler take existing Rust libraries, and what stops the ones it can't? The answer feeds the decision whether to develop the Win64 compiler further.

## Crates

Pure Rust, no procedural macros, no `build.rs`, little `std`. Pinned by the `Cargo.lock` that `cargo vendor` writes; the versions go in the results.

| crate | why | expected trouble |
| --- | --- | --- |
| itoa | integer formatting, tiny | `MaybeUninit`, `ptr::copy_nonoverlapping` |
| ryu | float formatting, tables | large `const` tables |
| memchr | byte search | `core::arch` paths must be cfg'd out to the fallback |
| smallvec | `union` storage | `union` is missing |
| arrayvec | const generics | `MaybeUninit` arrays |
| bitflags | `macro_rules!` only | heavy macro expansion |
| base64 | encode/decode engines | traits with consts |
| crc32fast | baseline (non-SIMD) path | `core::arch`, `cfg(target_feature)` |
| fastrand | small PRNG | `std::cell`, thread locals |
| miniz_oxide | deflate, larger crate | size of functions vs the proof step limit |
| unicode-width | big generated tables | table size, `include!` |
| hashbrown (upstream crate) | compare with Rattle's own port | `union`, `core::arch` |

## Steps

1. **Vendor.** `cargo vendor` in a scratch Cargo project on the host, only those crates and their dependencies with default features off. Copy the sources into the container under `/work/ports/`, outside the Rattle tree.
2. **Compile.** Build each crate as a `.rs` library crate with `rattle object --unproved`, for Linux and for `--target x86_64-windows-nocrt`, at `--baseline` and `-O3`. Give it its edition (`--edition`) and the `cfg` features. Record the first error.
3. **Classify each failure** by cause:
   - language feature (`union`, `static mut`, `asm!`, `core::arch`, `repr(packed)`, `include_bytes!`, proc macro);
   - `std` method or module missing;
   - dialect difference (casts, `loose` comparisons, drop order);
   - compiler bug (crash, wrong code);
   - proof step limit.

   Where a small `cfg` or patch gets a crate through, apply it and count its lines.
4. **Run.** For each crate that compiles, a test program on the crate's public API, with inputs and expected outputs taken from the crate's own tests. Run it on Linux and Windows in every profile. Then do a differential check against the same program built with `rustc` (identical output required).
5. **Measure.** Image size against `rustc -C opt-level=z` with `panic=abort` and no `std` where possible. Compile time and memory against `rustc`.

## Results

`bench/ports/results.csv`: crate, version, edition, target, profile, compiles, first error class, patch lines, runs, matches rustc, size, rustc size, compile seconds.

`bench/ports/PORT_REPORT.md`: the table, the causes ranked by how many crates each blocks, and what to build first (expected: `union`, `core::arch` fallbacks, procedural macros, Win32 `std`, `extern "system"`).

## Not in scope

- Procedural macro crates (serde derive, thiserror): they are blocked by design until Rattle has procedural macros. They are listed in the report as blocked, not tried.
- crates.io resolution or a package manager.
- Proofs: everything builds with `--unproved`. Whether the ported crates prove is a later question.
