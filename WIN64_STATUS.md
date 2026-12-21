# Rattle Win64 — status

Last updated 2026-12-21. Spec: [Rattle_Win64_NoCRT.md](Rattle_Win64_NoCRT.md).

| Milestone | State |
| --- | --- |
| Build host + upstream bootstrap | **Running** (Docker, see below) |
| M0 — standalone loader test | **Done, verified on Windows 10 x64** |
| M1 — real Rattle `main` → PE32+ | Designed (below), not started in code |
| M2 — stdout, data, pages | Not started |
| `-Oz`, benchmarks B01–B05 | Not started |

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

Spec errata found so far:

- The §7 PowerShell runner reads `$p.ExitCode` after `Start-Process -PassThru` + `WaitForExit(ms)`. That gives an empty exit code unless `$p.Handle` is read right after start. `run-exits.ps1` does this.

Size floor note for later (§8): with `FileAlignment = 512` the smallest images are 1024 B (headers + one section) and 1536 B (two sections). A C build with `/MERGE` can also reach 1024 B, so winning B01 strictly needs a trick beyond section merging. That's for the `-Oz` phase.

## M1 design (from reading upstream, not yet compiled)

Findings that shape the port:

1. **Linker.** `link::link` lays out fixed ELF sections (`Section::start` hard-codes a headers page, then `.rela`, `.rodata`, `.text`, …, each `in_pages`). It is proved, and ELF-specific in its addresses. The PE linker will be a **new crate `compiler/backend/pe`** that reuses `object` (symbols, `Contents`, `Relocation::apply`) but has its own serial layout: `.text` RX, `.rdata` R (constants, import tables, `.pdata`/`.xdata`), `.data` RW (+ zeroed tail for `Zeroed`/`Cache`/`Settings`), `.reloc` only when there are absolute pointers. `ThreadLocal` and stubs (`NearOrStub`, `FarLow`, …) are refused with the item's name, and so are images ≥ 2 GiB.
2. **Imports.** IAT slots get linker-defined symbols. Runtime code calls them with `call [rip+disp32]` (`FF 15`, a `Field::Near` relocation, since the disp32 ends the instruction). No thunks are needed for runtime-only calls.
3. **Pointers.** `Data::pointers()` become preferred-VA values + one DIR64 per *field*. The Linux `PointersStart/End` list and `fill_in_pointers` are dropped for Win64. Their only consumer is `thread::run_main`, which the Win64 start replaces.
4. **Start.** A new `Starter::Win64` start object, not `with_start` (that one drags in clone/futex/mmap/vDSO/SIGPIPE routines). It reproduces `record_settings` + `run_main`'s register contract: RBX = stack floor, R15 = RBX + reserve, RBP = R14 = 0, `fills.make_tables`, `call main`, then `movzx ecx, al` → `ExitProcess`. The stack floor comes from the TEB/`GetCurrentThreadStackLimits`, with pages committed ahead (probe or `SizeOfStackCommit`). This gets tested on Windows before it's trusted.
5. **Red zone.** `baseline/src/prologue.rt::open_frame` stores RBP at `[rsp-8]` before moving RSP. The Win64 target needs a variant prologue. `thread::spawn` also uses the red zone, but threads are refused on Win64.
6. **CLI.** `--target x86_64-windows-nocrt` on `build` only at first, Linux the default; it requires `--unproved --baseline`; `--image`, verdicts and foreign objects are refused.

## Next steps

1. Bootstrap finishes → record the Linux control result (`bank`), `sha256` of `build/rattle`, wall time and peak RSS.
2. Create `compiler/backend/pe` (format constants, header/section writer, import tables, base relocs) and unit-test it against `pecheck.py`.
3. Win64 start object + byte routines audit; `link_program_win64`; `--target` plumbing; `exit0/42/255.exe` from real Rattle sources, plus a recursive computation test.
