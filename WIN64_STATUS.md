# Rattle Win64 — status

Last updated 2026-12-22. Spec: [Rattle_Win64_NoCRT.md](Rattle_Win64_NoCRT.md). Summary and results: [README.md](README.md). This file is the working log, oldest first; early sections describe plans that later sections carried out.

| Milestone | State |
| --- | --- |
| Build host + upstream bootstrap | **Done**: 4:20:57 wall, 7.3 GB peak RSS, stages 4 = 5, `build/rattle` sha256 `f33002fb…47e0` |
| M0 — standalone loader test | **Done, verified on Windows 10 x64** |
| M1 — real Rattle `main` → PE32+ | **Done, verified on Windows 10 x64**: exit0/42/255, compute → 56, overflow → 0x80000003 |
| M2 — stdout, data, pages | **Done, verified on Windows 10 x64**: exact bytes `Rattle Win64\r\n` to a pipe and to the console |
| `-O3` on Win64 | **Done**: all tests but `compute` (upstream O3 miscompile) |
| `-Oz` | **Done**: O3 tuned for size with a pruned link. B01 and B02 = **1024 B, tie C_min** |
| Win64 FFI, GUI subsystem | **Done**: calls to `KERNEL32`, `USER32`, `GDI32`, `OPENGL32` in Microsoft's convention, callbacks from Windows (`WndProc`), `--subsystem windows` |
| B03 window, B04 OpenGL cube | **Done, verified on Windows 10 x64** at all four profiles: 3072 B and 5120 B at `-Oz` (C_min 2048 B and 3584 B) |
| B05 3D maze | **Done, verified on Windows 10 x64** at all four profiles: 12800 B at `-Oz` (C_min 7168 B); played to the end by `tests/win64/run-maze.py` |
| Benchmarks | Speed, porting and other-compiler comparisons done ([bench/](bench/), [bench/others](bench/others/OTHERS_REPORT.md)) |

The M0 images are **loader tests only**. They contain no Rattle-compiled code and don't count as Rattle compilation.

## Baseline

| | |
| --- | --- |
| Upstream | `anthropics/rattle` @ `3237c1496bb7566637d2bacf51c67d8c984d4e56` (same as the spec's analysed revision) |
| Working branch | `win64` in the `rattle-work` Docker volume, `/work/rattle` |
| Build host | Docker Desktop (WSL2 kernel 6.18), `ubuntu:24.04`, 20 CPUs, **16 GB RAM** (upstream asks for 32 GiB), AVX2 |
| Toolchain | gcc 13.3, rustup (stable 1.100.1, pinned nightly-2026-08-15 for AnTT), Bazelisk → Bazel 9.4, LLVM 18 (`llvm-readobj`, `llvm-objdump`) |
| Test machine | Windows 10 Pro 10.0.19045 x64 (this host) |
| Image recipe | [docker/Dockerfile](docker/Dockerfile) → `rattlewin-build:1` |

Upstream can't be checked out on NTFS (it contains `antt/crates/antt-refiner/src/con.rs`, a reserved device name on Windows). So the compiler fork lives in a Docker volume, and this repository holds docs, tools, tests and exported patches.

## M0 results

Built by [tools/pe/m0.py](tools/pe/m0.py) (hand-assembled code, independent reference writer [tools/pe/pewrite.py](tools/pe/pewrite.py)), checked by [tools/pe/pecheck.py](tools/pe/pecheck.py), run by [tests/win64/run-exits.ps1](tests/win64/run-exits.ps1).

| Image | Bytes | Layout | Windows result |
| --- | ---: | --- | --- |
| `m0-exit0.exe` | 1536 | `.text` RX + `.rdata` R | exit 0 ✅ |
| `m0-exit42.exe` | 1536 | same | exit 42 ✅ |
| `m0-exit255.exe` | 1536 | same | exit 255 ✅ |
| `m0-merged42.exe` | 1024 | one RX section holding code, IAT, `.pdata` | exit 42 ✅ |
| `m0-reloc.exe` | 2048 | `.text` + `.rdata` + `.reloc`, one DIR64 | exit 42 ✅: loaded away from the preferred base, pointer relocated correctly |
| `m0-stack-{lazy,full}.exe` | 1536 | TEB probe, 8 MiB reserve | lazy commit: < 64 KiB committed; full commit: all 8 MiB committed, lowest byte writable |
| `m0-guard-{lazy,full}.exe` | 1536 | TEB probe | lazy: 2045 pages below `StackLimit`; full: 0, so `StackLimit` = reservation base |

```powershell
python tools/pe/m0.py build/m0
python tools/pe/pecheck.py --allow KERNEL32.dll:ExitProcess build/m0/*.exe
powershell -File tests/win64/run-exits.ps1 -Dir build/m0 -Cases 'm0-exit0.exe=0,m0-exit42.exe=42,m0-exit255.exe=255,m0-merged42.exe=42,m0-reloc.exe=42'
```

What M0 established on the real loader:

- PE32+ with `TimeDateStamp = 0`, `DYNAMIC_BASE | HIGH_ENTROPY_VA | NX_COMPAT`, and **no relocation directory** loads and runs when the code is purely RIP-relative. Base relocations are needed only for absolute pointers in data.
- A DIR64 fixup in a read-only section is applied correctly at a randomized base. `m0-reloc` tells "relocated" (42) apart from "loaded at the preferred base" (2) and "wrong pointer" (1), so it proves a real relocation and not just a run.
- The IAT may live in a read-only section (`.rdata`) or even in the RX code section; the loader writes it anyway. That lets B01 drop to one section and 1024 bytes without any RWX section.
- Rebuilds are byte-identical (checked with `cmp`).
- `.pdata` + `UNWIND_INFO` (`UWOP_ALLOC_SMALL`) for the start routine pass `llvm-readobj --unwind` and `pecheck`.

- With `SizeOfStackCommit = SizeOfStackReserve` the main thread's whole stack is committed at entry, with no guard page, and `NT_TIB.StackLimit` (`gs:[0x10]`) is the reservation's base. So the Win64 start needs neither probing nor `__chkstk`: it checks `StackBase - StackLimit >= size` and puts Rattle's floor 64 KiB above `StackLimit`.

Spec errata found so far:

- The §7 PowerShell runner reads `$p.ExitCode` after `Start-Process -PassThru` + `WaitForExit(ms)`, which can give an empty exit code. Reading `$p.Handle` right after start only narrows the race: a fast `exit0.exe` still lost its code. `run-exits.ps1` uses `[Diagnostics.Process]::Start(ProcessStartInfo)`, which owns the handle from creation. The stdout half of the §7 runner already does this.

Size floor note for later (§8): with `FileAlignment = 512` the smallest images are 1024 B (headers + one section) and 1536 B (two sections). A C build with `/MERGE` can also reach 1024 B, so winning B01 strictly needs a trick beyond section merging. That's for the `-Oz` phase.

## M1 design

Findings that shape the port:

1. **Linker.** `link::link` lays out fixed ELF sections (`Section::start` hard-codes a headers page, then `.rela`, `.rodata`, `.text`, …, each `in_pages`). It is proved, and ELF-specific in its addresses. The PE linker will be a **new crate `compiler/backend/pe`** that reuses `object` (symbols, `Contents`, `Relocation::apply`) but has its own serial layout: `.text` RX, `.rdata` R (constants, import tables, `.pdata`/`.xdata`), `.data` RW (+ zeroed tail for `Zeroed`/`Cache`/`Settings`), `.reloc` only when there are absolute pointers. `ThreadLocal` and stubs (`NearOrStub`, `FarLow`, …) are refused with the item's name, and so are images ≥ 2 GiB.
2. **Imports.** IAT slots get linker-defined symbols. Runtime code calls them with `call [rip+disp32]` (`FF 15`, a `Field::Near` relocation, since the disp32 ends the instruction). No thunks are needed for runtime-only calls.
3. **Pointers.** `Data::pointers()` become preferred-VA values + one DIR64 per *field*. The Linux `PointersStart/End` list and `fill_in_pointers` are dropped for Win64. Their only consumer is `thread::run_main`, which the Win64 start replaces.
4. **Start.** A new `Starter::Win64` start object, not `with_start` (that one drags in clone/futex/mmap/vDSO/SIGPIPE routines). It reproduces `record_settings` + `run_main`'s register contract: RBX = stack floor, R15 = RBX + reserve, RBP = R14 = 0, `fills.make_tables`, `call main`, then `movzx ecx, al` → `ExitProcess`. The stack floor comes from the TEB/`GetCurrentThreadStackLimits`, with pages committed ahead (probe or `SizeOfStackCommit`). This gets tested on Windows before it's trusted.
5. **Red zone.** `baseline/src/prologue.rt::open_frame` stores RBP at `[rsp-8]` before moving RSP. The Win64 target needs a variant prologue. `thread::spawn` also uses the red zone, but threads are refused on Win64.
6. **CLI.** `--target x86_64-windows-nocrt` on `build` only at first, Linux the default; it requires `--unproved --baseline`; `--image`, verdicts and foreign objects are refused.

## M1 code (drafted in `port/rattle/`, synced to branch `win64` in `/work/dev`)

Not compiled yet, since there is no Rattle compiler until the bootstrap finishes. Expect a round of compile fixes.

| File | What |
| --- | --- |
| `compiler/backend/pe/` | New crate. `link(objects, options) -> Linked { image, map }`: index (Duplicate/Stale/Undefined), placement into `.text`/`.rdata`/`.data` (+zeros, cache), import tables from an allowlist (KERNEL32 only; only referenced functions), `.pdata` from runtime-supplied `UNWIND_INFO`, `Relocation::apply` in RVA space, pointers → preferred VA + one DIR64 per field, headers matching `tools/pe/pewrite.py`. Refuses thread locals, unknown targets (naming the referring item), alignments over a page, images over 1 GiB. |
| `compiler/backend/runtime/src/win64.rt` | `Start`, `Overflow` (`int3` → 0x80000003), `Panic` (`ud2` → 0xC000001D), `Settings`. The start runs `sub rsp,40` (its `UNWIND_INFO` is supplied), reads the TEB and checks the stack is fully committed, then `record_settings` → RBX/R15/RBP/R14 → `make_tables` → `call main` → `movzx` → `call [rip+ExitProcess]`. No `fill_in_pointers`, no signals, no system calls. |
| `compiler/backend/codegen/src/program.rt` | `link_program_win64`: fills, Win64 runtime + `tables::object` + `byte_routines` (audited: they use no system calls and nothing below RSP), then `pe::link`. |
| `compiler/cli/src/{arguments,steps}.rt` | `--target x86_64-windows-nocrt`: only `build --unproved --baseline`; refuses `--image`, `--incremental`/`--watch` and `--tests`; stack from 256 KiB to 256 MiB. `link_inputs` keeps the foreign-crossing check and the reachability load, then writes `OUT` and `OUT.map`. |
| `tests/win64/` | `exit0/42/255.rt`, `compute.rt` (recursion, a 10 KB frame, 10,000-deep calls → 56), `overflow.rt` (→ 0x80000003). |

Red-zone audit (§5). Below-RSP accesses in the backend are `baseline/src/prologue.rt::open_frame`, `optimizing/lowering/src/shared/wrapper.rt`, `abi/ffi/adapters/src/code.rt`, and in the runtime `futex`, `report`, `thread::spawn` and `vdso`. The Win64 runtime includes none of the runtime ones, and Win64 refuses the optimizing generator and FFI. **`open_frame`: drafted.** `build::Config::with_win64_frames()` (set by `cli/rattle/src/config.rt` for the Win64 target, and kept when `give_up`/`leave_library` change preset) → `Policy.win64_frames` in `objects::compile` → `Emitter` → `codegen::Scratch::use_win64_frames` → `x64_backend::Scratch` → `Codegen.win64_frames` (the only `Codegen::new` site, `function.rt`) → `open_frame` emits `lea rsp,[rsp-8]; mov [rsp],rbp; mov rbp,rsp`. That leaves RBP and the saved RBP where the Linux form does (the assembler has no `push`). It's a fixed byte pattern, so the PE linker can later recognize it to write `UNWIND_INFO` (ALLOC_SMALL 8, SAVE_NONVOL rbp, SET_FPREG rbp).

That route covers `objects::compile`. **Crates that `build`/`object` compile in-process take another route**: `driver::back::code` and `back/series.rt::compile_all`, using the driver's pooled `codegen::Scratch`. So `Passes.win64_frames` (set by `Session::set_win64_frames`, from `Crate.win64` in `build/jobs.rt::new_session` and from `--target` in `cli/src/steps.rt::load`) is applied to the scratch right before each `codegen::compile`. A pooled scratch serves crates in turn, so it is reset on every use.

**Library crates.** For a library crate, the `.rto` that `rattle build --baseline` links is its **O3** object (`bazel/rules.bzl`: `ships_optimized`, with the baseline object in `NAME.baseline.rto`), made for Linux by the optimizing generator, whose wrappers write below `rsp`. A Win64 build therefore never reads a built crate's `.rto`. It reads `{stem}.win64.rto` (`build/jobs.rt::read_code`), so a Linux object can't be linked by mistake. `tools/win64_lib.py RATTLE OUT` makes those: it asks `bazel aquery` for each library crate's `object --baseline` action and reruns it with the new compiler, `--target x86_64-windows-nocrt` and output `OUT/NAME.win64.rto`, next to links to Bazel's `.rti`/`.rtc`. `object` now takes `--target` (baseline only).

## M2: the `write` system call

Rattle code reaches a system call by calling `Runtime::SystemCall(id)` with Linux's registers. On Linux that routine is `mov r10, rcx; syscall; ret`. The Win64 routine does the same job through Windows:

- The routine is defined only when the loaded objects want `write` (`system_calls::in_objects`), so B01 doesn't pay for it.
- It works from any `rsp` alignment: `push rbp; mov rbp, rsp; and rsp, -16`, with 32 bytes of shadow space.
- File 1 maps to `GetStdHandle(-11)`, file 2 to `GetStdHandle(-12)`. Any other file gets `-EBADF`. A NULL or invalid handle, or a failed `WriteFile`, gets `-EIO`. Otherwise it returns the bytes written, which may be short. It writes at most 0x7FFFF000 bytes, as Linux does. The fd is compared as 32 bits, since callers may leave the upper half dirty.
- It keeps everything `syscall` keeps (all but rax, rcx, r11 and flags), so it saves rdx, r8–r10 and xmm0–5, which Windows may change. The optimizing code generator may rely on this.
- `.pdata`: PUSH_NONVOL rbp, SET_FPREG rbp. The epilogue is `lea rsp,[rbp]; pop rbp; ret`, a form the unwinder recognizes.

The routine is written in assembly in `tests/win64/shim/write.s`. Its harness calls it the way Rattle code does and runs on Windows (`build.sh`, then `run-hello.ps1`). Results:

- **PASS**: exact bytes on a redirected stdout, and also on the console.
- **Cases covered**: both rsp alignments, a dirty `rdi`, a zero-length stderr write, and fd 7 returning −9.
- **Registers**: all sentinel registers and xmm0–5 are preserved.
- **Mutation tests**: dropping the r8 restore, the stack alignment, or the 32-bit fd compare each makes the harness fail.

`tests/win64/shim/gen_rt.py` turns the assembled object into the constant in `runtime/src/win64.rt`. Its `--check` mode confirms that the runtime holds those exact bytes, relocations and `UNWIND_INFO` (Clang's `.xdata` agrees with the hand-computed `01 04 02 05 04 03 01 50`).

`tests/win64/hello.rt` uses `std::io::stdout_session()`, a bare `write` with no buffering or locks, and loops on short writes.

**Epilogues read below rsp too.** A second audit, covering reads as well as writes, found that baseline `leave` (`call/results.rt`) is `lea rsp,[rbp+8]; mov rbp,[rbp]; ret`, which reads the saved rbp from below rsp, after rsp has passed it. The descriptor thunks (`thunks.rt`, `thunks/short.rt`) have their own copies of both the Linux `open_frame` and this `leave`. With Win64 frames all three now use:

- open: `lea rsp,[rsp-8]; mov [rsp],rbp; mov rbp,rsp`
- leave: `mov rsp,rbp; mov rbp,[rsp]; lea rsp,[rsp+8]; ret`

So nothing is ever stored or loaded below rsp. The thunks get the flag from the x64 `Scratch` they already receive. Rattle's `[rbp-8]`/`[rbp-16]` frame slots are fine (they lie above rsp once `lower_stack` runs), and `allocate`'s `lea rax,[rsp-1]` only computes an address.

## Unwind data for Rattle frames

Every baseline function starts with its prologue buffer (`function.rt`: `finish_before(&body)`), and that begins with `open_frame`. So with Win64 frames, every function and every thunk with a frame starts with the same 12 bytes. The PE linker (`Options.frames`) gives every code definition that starts with them a `RUNTIME_FUNCTION`, and all of these share one 12-byte `UNWIND_INFO`:

| Code at | Unwind op |
| ---: | --- |
| 12 | `SET_FPREG rbp`, offset 0 |
| 9 | `SAVE_NONVOL rbp` at `[rsp+0]` |
| 5 | `ALLOC_SMALL 8` |

`runtime::win64::frames()` builds the pattern and the offsets from the Rattle assembler's own encoding of the three instructions, so they can't drift from what the generator emits. Explicit entries (the start, `write`) take precedence. The entries are sorted by address.

**Verified on Windows** (`tests/win64/shim/unwind.s`, built by `build.sh`). An outer function with an exception handler calls two frames that use exactly these bytes, and the inner one faults with `ud2`. The handler exits 42 only if the dispatcher reached it *and* the establisher frame it reports equals the outer function's real rsp.

- PASS for a fault in the body, a fault right after the prologue's store, and a fault right after its first `lea`.
- Removing the middle frame's `.pdata`, using a wrong `ALLOC_SMALL`, or dropping the frame register each make it fail with an unhandled 0xC000001D. That's also the code a failed unwind leaves, so an exit code alone can't show that unwinding works.
- `llvm-readobj --unwind` decodes the table as intended.

Without `.pdata`: jump-only thunks, which are leaves and leave rsp alone, and the table and byte routines. An exception inside one of the latter would unwind wrongly. The process would still end with its exception's code. Rattle's own frames have none, so the M1 executables are **experimental** in this respect.

## M1 results (2026-12-21)

The Win64 compiler is the upstream bootstrap's compiler rebuilding `/work/dev` (`./bootstrap.sh <upstream build/rattle>`, 33 min, stages 4 = 5, sha256 `b1a3b5ec…6459`). The first self-hosted build found four compile errors in the overlay (a missing `win64_frames` field in `scopes/witness.rt`, `Drop` on `pe` `Tables`, `Resolver` and `Header`, a misplaced attribute in `arguments.rt`); all fixed.

Library: `bazel build //library/std`, then `tools/win64_lib.py` writes `NAME.win64.rto` for core, os, access, heap, global, alloc, std.

Tests, each `rattle build --unproved --baseline --target x86_64-windows-nocrt` with the seven library crates:

| test | bytes | `.pdata` entries | Windows 10 exit | sha256 prefix |
| --- | ---: | ---: | --- | --- |
| exit0 | 38400 | 2 | 0 PASS | 6bac89ed7ac7b70c |
| exit42 | 38400 | 2 | 42 PASS | 329f9e0602467fbf |
| exit255 | 38400 | 2 | 255 PASS | d93fb0c22bb5c3a5 |
| compute | 39936 | 7 | 56 PASS | b2da74b328f20d00 |
| overflow | 38400 | 3 | 0x80000003 PASS | 36e88884b747b1fd |

- `pecheck.py`: all OK; the only import is `KERNEL32.dll!ExitProcess`.
- No Linux-form prologue (`48 89 6c 24 f8`) remains; each Rattle function starts with the Win64 frame and is covered by `.pdata`.
- Size: about 32 KB of the 38 KB is the runtime's `_table_0` … `_table_N` routines, linked into every program whether used or not. That is the first target for `-Oz`.
- Linux control: `bank` built by the same compiler (Linux target) prints the expected ledger and exits 0.

## M2 results (2026-12-21)

Three compiler rebuilds after M1 (each `./bootstrap.sh <previous build/rattle>`, about 25 min, stages 4 = 5):

1. **Thread locals.** `std::io` reaches `os::thread_local::REGISTERED`. Code finds a thread local at its symbol plus `r14`, and the Win64 start sets `r14 = 0`, so the one thread's copies are the image's own. The PE linker now places `Contents::ThreadLocal` as zeroed `.data`.
2. **Pages.** `heap` calls `Runtime::MapPages`. `tests/win64/shim/pages.s` holds `MapPages` (`VirtualAlloc`, `MEM_COMMIT | MEM_RESERVE`, `PAGE_READWRITE`, size 0 → 1) and `UnmapPages` (`VirtualFree(start, 0, MEM_RELEASE)`, size 0 → nothing; the heap only unmaps whole mappings). Both save `rdx`, `r8`–`r10`, `xmm0`–`xmm5` and align `rsp`, as `write` does, with the same `UNWIND_INFO`. The harness checks zeroed, writable, committed and then freed pages (`VirtualQuery`), a page for size 0, null for an impossible size, and every preserved register. Mutants caught: `MEM_DECOMMIT` (check 58), lost `r10` (25), no alignment (0xC0000005). `gen_rt.py OBJ ROUTINE PREFIX [--check RT]` now emits one marked block per routine.
3. **One-thread routines.** `RemapPages` and `Spawn` answer 0 (null, "refused"), `Wait` and `Wake` return at once, `IgnoreAction` keeps Linux's bytes. All within the Linux contracts.

Compiler sha256 `44e0f802…92be6`. All tests rebuilt and run on Windows 10 x64:

| test | bytes | `.pdata` | result | sha256 prefix |
| --- | ---: | ---: | --- | --- |
| exit0 | 38912 | 4 | 0 PASS | 858641d1d4f99209 |
| exit42 | 38912 | 4 | 42 PASS | b1bb0ff44c5417d3 |
| exit255 | 38912 | 4 | 255 PASS | ed30bed5c0861107 |
| compute | 39936 | 9 | 56 PASS | 59b5f3500cb6fc57 |
| overflow | 38912 | 5 | 0x80000003 PASS | 913abf31f879d7e8 |
| hello | 139776 | 332 | `Rattle Win64\r\n`, exit 0 PASS (`run-hello.ps1`, and on the console) | 9e24d6bf4fa2d41a |

`pecheck.py` OK for all; no Linux-form prologue. The exits grew by 512 B: every image now links the page routines and imports `VirtualAlloc`/`VirtualFree`, used or not. Not yet checked: that each of `hello`'s framed functions has its `.pdata` entry (332 entries; the map lists 1127 `.text` items, many of them zero-sized labels and frameless table routines).

## `-Oz`, step 1: the linker (2026-12-22)

`-Oz` (in `cli/src/arguments.rt`, beside `-O3` and `--baseline`) builds with the baseline generator, as `--baseline` does, so its objects are the baseline ones (`NAME.win64.rto`); only the link differs. It needs `--target x86_64-windows-nocrt` (`-Oz` alone is refused), and conflicts with `-O3` and `--baseline`. The profile is not yet written into objects, since it doesn't change them.

In `pe::link`, `Options.prunes` turns on three things:

1. **Reachability.** Only what `Runtime::Start` reaches through code relocations and static pointers is linked; imports, `.pdata` and explicit `UNWIND_INFO` of dropped routines go too. A function's thunk and body are one unit, because the thunk (often an empty label, `define_shared_entry`) runs on into the body, which nothing else names. The first version dropped bodies whose labels it kept: `hello` printed its bytes, then faulted (0xC0000005) jumping into the next item. The second kept whole `object::groups`, which was safe but kept descriptors and their absolute pointers (and so `.reloc`). The map now names each symbol's kind (`[thunk]`, `[function]`, …) to make such cases visible.
2. **Packed code.** Functions are aligned to 1, not 16: `Contents::Code` asks no alignment, and Win64 asks it only of unwind data.
3. **Merged `.rdata`.** `.rdata` (constants, imports, IAT, unwind, `.pdata`) follows the code in `.text`, as `/merge:.rdata=.text` does in the 1024 B C baseline. This makes read-only data executable too, the same trade-off as that C build. `.data` stays separate and virtual-only.

Results (Windows 10 x64, all PASS; `pecheck.py` OK; `pdata_cover.py` OK):

| test | `--baseline` | `-Oz` | `-Oz` sha256 prefix |
| --- | ---: | ---: | --- |
| exit0 / exit42 / exit255 | 38912 | **1024** | 9a18dde7… / 42a8f51e… / 06652d4c… |
| overflow | 38912 | 1536 | 3265ab35… |
| compute | 39936 | 33792 | 076e6e91… |
| hello (`std::io`) | 139776 | 125952 | 2388b6e1… |
| hello_raw (`std::os::linux::write`) | 41472 | 34816 | 1b1f8722… |

The `-Oz` exits have no `.reloc` (nothing absolute is left), which `pecheck.py` notes. ASLR still applies: with `DYNAMIC_BASE` and no fixups to apply, the loader can place the image anywhere. **Not yet done:** a Windows run that proves a load away from the preferred base (spec §7) for an image that has relocations (`hello`, 13 DIR64).

`hello_raw.rt` is B02 at the level of `hello.c`: the `write` system call in a loop, with the same short-write, zero-write and error handling, no `std::io`, no heap.

**Where B02's bytes go.** In `hello_raw` -Oz, 29 KB of the 34 KB are the table runtime (`_table_0` … `_table_114`, `_table_built_in`). Any generic function in baseline code (here `as_ptr`, `len`, `split_at`, range indexing, all reached from `std::os::linux::write`) is built from a recipe at start-up. In `hello`, `std::io` adds the heap (68 KB). The linker can't remove these: they are reached. (An earlier version of this note said `_table_built_in` points to every table routine. It doesn't: it is data with no relocations. The routines reach each other by direct calls from `start`; see step 2.)

## `-Oz`, step 2: the table runtime's layout engine (2026-12-22)

**The table runtime as a graph.** It has 120 routines: the 5 entrances that compiled code calls, then the procedures in the order of `names` in `abi/tables/runtime/src/Procedures.antt`. The generated listings (`build/.../tables/listings/src/lib.rt`) show who calls whom (`Refer`). From `start` (0 → 114), step 1 already drops what isn't called (entrances 1–4, `guess_variant`, `find_variant`). The rest, 28.9 KB in `hello_raw`, is all called directly. So the "only the routines that recipes use" option (b) gains nothing at the level of calls; the dispatch is on the data.

**What can still go.** Half of that (14.4 KB, 60 routines) is reached only through `lay_out_named` (number 99). `lay_out` (`Layouts.antt:246`) calls it only for a table whose head is a type's recipe (`head_of table ≥ first_address`); scalars and built-in types go to `lay_out_built_in`. Every such head is a `Symbol::Recipe` whose first unit is `TYPE_KIND` = 3 (`recipes/src/format.rt`). This was checked in images: functions are 0 or 1, impls 4, types 3 (`Option`, `Slot`, user types).

**The change** (`pe/src/lib.rt`). Under `-Oz`, if no kept recipe is a type's, `link` redirects `Runtime::Table(99)` to `Runtime::Overflow`, then runs reachability again. Calls into `lay_out_named` would end the process, as the runtime's own `Fail` does, but by the rule above none can happen. A recipe whose bytes can't be read counts as a type's. The number 99 is fixed in the linker (`LAY_OUT_NAMED`), so a change to the order in `Procedures.antt` must update it.

**Test.** `tests/win64/generic.rt` has generic enums and structs and `Option<&T>`, so it keeps `lay_out_named`. It exits 77 if every check passes.

Results with compiler `rattle-win64-244089c1` (Windows 10 x64, all 16 runs PASS, `pecheck.py` and `pdata_cover.py` OK):

| test | `--baseline` | `-Oz` step 1 | `-Oz` step 2 | `lay_out_named` |
| --- | ---: | ---: | ---: | --- |
| exit0 / exit42 / exit255 | 38912 | 1024 | 1024 | — (no table runtime) |
| overflow | 38912 | 1536 | 1536 | — |
| compute | 39936 | 33792 | **18944** | cut |
| hello_raw | 41472 | 34816 | **19968** | cut |
| generic | 56320 | — | 50688 | kept (exit 77) |
| hello (`std::io`) | 139776 | 125952 | 125952 | kept |

What remains in `hello_raw` is about 14 KB of table runtime: building and interning tables, impls and witnesses, plus `lay_out_built_in` for slices and arrays. Removing it needs generics specialized at compile time.

## Audit of the optimizing (`-O3`) generator for Win64 (2026-12-22)

This was a read-only review; nothing was changed. Blockers 1–4 are fixed in the next section (option b). Paths are upstream, under `compiler/backend/codegen/optimizing/` unless another root is given. O3 makes no system calls, uses no `fs`/`gs`, needs no stack probes (the image commits its whole stack, `stack_commit = stack`), keeps `r14`/`r15` reserved, and calls runtime routines with SysV registers, as baseline does. What breaks:

**Correctness blockers**
1. **The flag is dropped.** `build/objects/src/lib.rt` returns through `optimize::compile` before `policy.win64_frames` is set (confirmed). Baseline fallbacks and thunks inside an O3 build would come out in the Linux form and get no `.pdata`. The flag must be threaded through `optimize.rt`, `build/src/steps.rt`, `build/lanes/src/pieces.rt`, `build/specializing/src/direct.rt`, the workers (`worker/src/lib.rt`, which are reused, so a setter is needed), and a new `passes/src/options.rt` option.
2. **O3 frames have no unwind data.**
   - Frames are addressed from `rsp` with no frame pointer (`x86/layout/src/frame.rt:240`), and `rbp` is an ordinary register.
   - There are several epilogues and tail jumps. Tail jumps through a register (`jmp r10`, `41 FF E2`) lack the REX.W that the unwinder needs to see an epilogue.
   - The optional `delay` and `stack` searches (`emit/src/lib.rt:120`) move `rsp` mid-body (lazy frames, push/pop runs).
   - Realigned frames (`lower`, wide vectors) can't be described without a frame register.
   - None of these functions starts with our 12-byte prologue, so the linker gives them no `.pdata`.
   - Two ways to fix it:
     - (a) Keep only the `prompt` plan and no `lower`, give register tail jumps REX.W, and emit `UWOP_ALLOC_*` unwind data for each frame size.
     - (b) Reserve `rbp` in O3 and use the baseline's 12-byte prologue, so the shared `UNWIND_INFO` and the linker stay as they are. This costs one register and ~6 B per function.
   - Either way, about 2–4 days.
3. **The shared-generic wrapper** (`lowering/src/shared/wrapper.rt:340`) opens with the Linux form `mov [rsp-8],rbp; lea rbp,[rsp-8]`. It needs the same patch as the baseline's `open_frame`.
4. **The red zone.** `emit/src/shift.rt:23` (`RED_ZONE = 128`) lets frames live below `rsp`. Windows doesn't promise that memory. Using the `prompt` plan only removes this.
5. **Pool alignment under packed code.** `emit/src/relocate.rt` aligns the constant pool to 16 from the function's start (confirmed). With `-Oz` packing code to 1, an aligned SSE operand from the pool would fault. Code items with a pool must keep 16-byte alignment. Baseline code has no such pool, so `-Oz` today is not affected.

**Also found, affecting baseline too: the table runtime.** It keeps its frames below `rsp` (`abi/tables/assembly/src/Compile.antt`: `sub rsp,1424`, then stores below it; calls do `sub rsp,104 … add rsp,104`; `attempt` does `mov rsp,rdx; ret`). It has no unwind data. This only matters if an exception has to be unwound through it. We have no SEH handlers, so today a fault there still ends the process with its own code, but a debugger's stack walk will be wrong. This is the frameless-routine audit from the next steps, now answered.

**Size knobs for an O3-based `-Oz`:**
- `passes/src/options.rt`: turn off `unrolls`, `vectorizes` and `doubles`.
- Inlining heuristics: `passes/optimize/src/heuristics/advisor.rt`.
- Specialization budget: `build/objects/src/optimize.rt:31-47`. This is the lever that removes the table runtime.
- Unrolling: `simplify/src/unroll/counted.rt`.
- Block copying: `x86/layout/src/jumps.rt:57`, set to 0.
- Frame cache-line rounding: `frame.rt:149`.

Rough total for O3 on Win64: about 1 week for correctness, plus 3–4 days for a size profile.

## `-O3` on Win64 with a reserved `rbp` (2026-12-22)

Option (b) from the audit, compiler `rattle-win64-52e38c23`. `rattle build -O3 --target x86_64-windows-nocrt` now compiles the program and its libraries whole (the libraries' `.rtb` bodies) and links the result with the PE linker and the Win64 runtime. Other steps (`object`, `check`) still refuse `-O3` for this target.

**How the frame works**
- A new option `win64_frames` (`passes/src/options.rt`) reaches the O3 passes, the workers (a setter, as they are reused), the baseline fallback inside an O3 build (`build/lanes`) and lowering. It is set on every build, so a reused worker never keeps an old value.
- The register allocator spares `rbp` (`passes/src/back.rt`). Emit and layout plant no second base register.
- A function with a frame opens with the baseline's 12 bytes, `lea rsp,[rsp-8]; mov [rsp],rbp; mov rbp,rsp`. It closes with `mov rsp,rbp; pop rbp; ret`, or `… pop rbp; jmp` for a tail call (`x86/layout/src/frame.rt`). The saved `rbp` is the frame's highest word, so offsets and 16-byte alignment don't change. Leaves with no frame get no prologue and stay leaf functions for the unwinder.
- Only the `prompt` plan is used: `rsp` stays put through the body, and nothing lives in the red zone (`emit/src/lib.rt`). Realigned frames (`lower`) are fine because `rbp` holds the caller's `rsp`.
- The stack check comes after the prologue, because the linker looks for the prologue at the function's first byte, and it counts the 8 extra bytes (`emit/src/rewrite.rt`).
- The shared-generic wrapper opens and closes the same frame (`lowering/src/shared/wrapper.rt`).
- Both encoders write `mov rbp,rsp` as `48 8b ec`. So O3 functions start with the same bytes as baseline ones, and the linker gives them the shared `UNWIND_INFO` with no change. `tools/pe/pdata_cover.py` looked for `48 89 e5`, so it could never report a framed item without `.pdata`. It now accepts both encodings.
- The path is `codegen::code_win64` (it stops where `executable_beside` would link an ELF), then `codegen::link_code_win64` (`codegen/src/linked.rt`, `program.rt`), then `steps::write_win64` in the CLI.

**Results (Windows 10)**

| program | `--baseline` | `-Oz` | `-O3` | `-O3` on Windows |
| --- | ---: | ---: | ---: | --- |
| `exit0` / `exit42` / `exit255` | 38912 | 1024 | 38400 | exit 0 / 42 / 255, PASS |
| `hello` (`std::io`) | 139776 | 125952 | **47104** | exact bytes, PASS |
| `hello_raw` | 41472 | 19968 | 38400 | exact bytes, PASS |
| `generic` | 56320 | 50688 | 38400 | exit 77, PASS |
| `frames` (new: 10 000-byte frame that calls out) | 40448 | 19456 | 39936 | exit 61, PASS (all profiles) |
| `deep` (new: recursion through framed calls) | 39424 | 2048 | 38400 | 0x80000003 from the stack check, PASS (all profiles) |
| `overflow` | 38912 | 1024 | 38400 | exit 0, correct: O3 turns the recursion into a loop, so this test does not reach the check at `-O3`. `deep` covers that. |
| `compute` | 39936 | 18944 | 38912 | **0xC0000005: upstream O3 bug** |

All `-O3` images pass `pecheck` and `pdata_cover` (each function with the prologue has its `.pdata` entry). `--baseline` and `-Oz` pass all 10 programs with the new compiler.

`hello` drops to 47 KB because O3 specializes and inlines the generic heap and I/O code, which shrinks from ~88 KB to ~11 KB of code. The ~32 KB floor of the other `-O3` images is the table runtime: the O3 link does not prune (pruning comes with `-Oz` packing, which would break O3's 16-byte constant pools).

**Upstream O3 bugs (Linux, upstream compiler and libraries, no Win64 code):**
- `compute.rt`'s `wide`: the fill loop `buffer[i] = seed.wrapping_add(i as u8)` loses its exit and writes past the frame. Segfault.
- `here[(n % 256) as usize] = n as u8` on a `[u8; 256]`: the `% 256` is dropped, so it stores to `[rsp+n]`. Segfault with `depth(10_000)`, where `--baseline` returns 8.

Both involve narrowing to `u8`. They are not ours to fix here. `tests/win64/frames.rt` covers the large frame without hitting them.

**Not covered yet:** the startup thunk (`sub rsp,0x28`, then calls) and the table runtime have no unwind data, as before. Unwinding through them only matters for a handler, and we have none.

## `-Oz` on O3 (2026-12-22)

Compiler `rattle-win64-d739c44c`. `-Oz` alone now means O3 tuned for size. `-Oz --baseline` is the earlier profile: the baseline generator with a link for size. `-O3` with `object` is still refused, and nothing needs it: an O3 build reads the libraries' `.rtb` bodies.

What `-Oz` changes:
- **The MIR optimizer** (`build/src/config.rt`, `Config::for_size`) keeps O3's specialization, which is what leaves the table runtime out. It cuts inlining to 64 statements per function and inlines no more at hot calls than anywhere (`hot_size = tiny_size`).
- **The O3 worker** turns off unrolling, vectorizing and the doubling of 128-bit instructions (`Worker::use_size`). It is set on every build, as reused workers would otherwise keep it.
- **The link** prunes to what the start reaches and merges `.rdata` into `.text`, as `-Oz --baseline` does. It keeps 16-byte code alignment, though, because O3 aligns its constant pool from the function's start (`pe::Options.packs`, now separate from `prunes`).

| program | `--baseline` | `-Oz --baseline` | **`-Oz`** | `-O3` | `-Oz` on Windows |
| --- | ---: | ---: | ---: | ---: | --- |
| `exit0` / `exit42` / `exit255` | 38912 | 1024 | **1024** | 38400 | PASS |
| `hello` (`std::io`) | 139776 | 125952 | **1536** | 47104 | exact bytes, PASS |
| `hello_raw` | 41472 | 19968 | **1536** | 38400 | exact bytes, PASS |
| `generic` | 56320 | 50688 | **1024** | 38400 | exit 77, PASS |
| `frames` | 40448 | 19456 | **1536** | 39936 | exit 61, PASS |
| `deep` | 39424 | 2048 | **1024** | 38400 | 0x80000003, PASS |
| `overflow` | 38912 | 1536 | 1024 | 38400 | exit 0, correct for O3 (see above) |
| `compute` | 39936 | 18944 | 1536 | 38912 | 0xC0000005, the upstream O3 bug |

All 40 runs pass except `compute` at `-Oz` and `-O3`. All `-Oz` images pass `pecheck` and `pdata_cover`.

`hello.rt`, through `std::io`, comes out as 489 B of code:
- `main`: 99 B, a loop around `_write`, with the heap gone;
- `_start`: 125 B;
- `_overflow`: 3 B;
- `_write`: 262 B.

The table runtime and the heap are not linked at all. `.text` is 768 B, one 512 B file block too many for 1024. Of `_write`'s 262 B, ~140 B save and restore `xmm0`–`xmm5`, `rdx` and `r8`–`r10` around `WriteFile`. Rattle code expects a system call to keep registers as Linux's `syscall` does. If callers knew which registers the routine destroys, `hello` would fit in 1024 B and tie C.

## Next steps

1. Done: [bench/speed/SPEED_REPORT.md](bench/speed/SPEED_REPORT.md). Rattle `-O3` is 1.11× clang `-O2` (geometric mean of six kernels), and `-Oz` is 1.13× with the smallest images of all. To look at next: collatz (1.56×) and fib (1.27×).
2. Done: [bench/ports/PORT_REPORT.md](bench/ports/PORT_REPORT.md).
   - 6 of 12 crates from crates.io build unchanged, and 9 of 12 after mechanical patches.
   - All 9 match `rustc`'s output on Linux, and on Windows in three profiles.
   - Blocked: memchr (`core::arch`), smallvec and arrayvec (raw pointers to slices).
   - Compiler `rattle-win64-e5bb344f` adds the `report` routine, so code that can panic links on Win64.
3. Done: B02 at 1024 B (`_write` keeps only Rattle's kept registers; import descriptors last, their zero terminator left to the loader's fill). See the size report.
4. Report the two upstream O3 miscompiles: minimal reproducers and issue text are in [docs/upstream-bugs/](docs/upstream-bugs/README.md). Filing them is up to the owner.
5. Prove a load away from the preferred base on Windows for an image with relocations.
6. The table runtime's frames below `rsp` and its missing unwind data (see the audit). This matters less now, since `-Oz` links no table runtime in any test.
7. Done: B03 and B04 (see below). B05 done too (below). Smaller adapters done (below). Next: `rattle.exe` on Windows (compare with openrattleorg's route first, [bench/others](bench/others/OTHERS_REPORT.md)).
8. Proof reconnaissance, stage A only: what theorems about the PE linker alone (sections, IAT slots, `.pdata` coverage) would take.

## B02 to 1024 B, B03 and B04 (compiler `rattle-win64-1cc3c735`)

**B02.** `_write` was 262 B because it saved every register the SysV convention keeps around `WriteFile`. Only the generators and the adapters call runtime routines, and they need only `rbx`, `rbp` and `r12`-`r15` kept, which Windows keeps too; the routine is now 111 B (`tests/win64/shim/write.s`; the page routines got the same contract). That left `.text` at 0x210, 16 B over one file block. The linker now puts the import tables after `.pdata` and the import descriptors last, and a section's raw data stops at its last non-zero byte; the descriptors' 20-byte terminator lies in the zero fill that the loader gives up to the virtual size. `pecheck` reads mapped bytes, so it checks the tables as the loader sees them.

**FFI.** `adapters::add_windows` (`abi/ffi/adapters/src/windows.rt`) writes, for each crossing:

- an import: open a Win64 frame (the same bytes as Rattle code's, so the linker gives it unwind data), check the stack against `r15`, save the argument registers it reads, put the first four arguments in `rcx`/`rdx`/`r8`/`r9` or `xmm0`-`xmm3` by position and the rest above 32 bytes of shadow space, call through the IAT slot, and extend a narrow result;
- a call through a pointer: the same, through the pointer;
- an entry (`extern "C" fn` that Windows calls, e.g. a window procedure): save `rbx`, `rdi`, `rsi`, `r14`, `r15` and `xmm6`-`xmm15`, set `rbx`/`r15`/`r14` as the start does from the thread's `StackLimit`, move Windows' arguments to Rattle's registers, call, restore.

Values of up to 8 bytes only; a larger one is refused with a message. The O3 build leaves out the crossings' constants (no code refers to them), so `whole.rt` reads them from the MIR's statics and passes their bytes to the link. The baseline link no longer loads whole crates for foreign code: it loads what `main` reaches and the crossings. `ThreadEnd` (one thread) and shim imports get no adapter.

**Linker.** The allowed list has KERNEL32 (14), USER32 (30), GDI32 (12) and OPENGL32 (31) functions. A console program that imports from the last three is refused (`NotForConsole`); `--subsystem windows` writes subsystem 2.

**Tests.** `tests/win64/window.rt` and `cube.rt`, with C references `bench/size/c/window.c` and `cube.c` and the same frozen behaviour. `tests/win64/run-window.ps1` checks from outside: client 800×600, the fill color (B03), the clear color in a corner and faces that change at the center (B04), and exit 0 after Esc and after WM_CLOSE. All four profiles pass. `check.ps1` runs them unless `-SkipGui` (CI: a hosted runner has no desktop).

**Quick builds.** `tools/quick-build.sh COMPILER` compiles the dev tree's compiler once with a given compiler and links it with the last bootstrap's image (~40 s), then builds the library with it (~3.5 min). Sizes and timings are still taken from full bootstraps only.

## B05: a playable 3D maze (compiler `rattle-win64-1cc3c735`)

`tests/win64/maze.rt`, with no compiler change: every Windows function it needs was already on the allowed list. A maze of 8 × 8 cells is made by a depth-first walk from an LCG seed; the player walks a square at a time and turns by 90° (arrows or WASD), the camera following over 120 ms; five spinning pickups, an exit that turns from red to green, a count in the corner and in the title, a victory screen with "WIN" in blocks, and R or Enter for the next maze. The game's logic acts on each key at once, so a test can play it: `tests/win64/run-maze.py` makes the same mazes, finds a way through, and sends the keys as the keyboard would (rules frozen in the program's header, shared with `bench/size/c/maze.c`). It passes at all four profiles and for the C builds; a C build without the wall check fails it.

## Smaller adapters (compiler `rattle-win64-7282b140`)

Adapters were ~70% of B03's and B04's code: each opened its frame, checked the stack, saved Rattle's argument registers and loaded Windows' from the saved copies, about 100 B each. Now:

- an import of at most four arguments, all in registers, gets a short adapter: a parallel move of words (`rax` breaks a cycle), `movaps` for floats whose position differs from their index, `lea r11, [slot]` and `jmp win64::call`. 12-24 B. `win64::call` (52 B) opens the frame, checks the stack, and calls `[r11]`. For a narrow result the adapter jumps instead to `win64::call::u32` (or `::i32`, `::u16`, ...), 8-9 B, which calls `win64::call` and extends `rax`; it moves `rsp` only by that call, so it needs no unwind data;
- other imports store the arguments past the fourth into the outgoing area straight from Rattle's registers or stack, then do the same moves for the first four;
- the entry adapter moves Windows' arguments to Rattle's registers directly, and saves `xmm6`-`xmm15` with 8-bit offsets where they fit (389 B → 305 B);
- at `-Oz` the linker packs adapters (foreign symbols) with no alignment, as the runtime's routines.

B03 4608 → 3072 B, B04 7680 → 5120 B, B05 16384 → 12800 B; all four profiles pass `check.ps1`, including the window, cube and maze runs.
