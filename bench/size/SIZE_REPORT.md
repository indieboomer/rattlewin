# Size report

Benchmarks from §8 of [the spec](../../Rattle_Win64_NoCRT.md). 1 KiB = 1024 B. Sizes are whole files on disk. **Rattle at `-Oz` ties C_min on B01 and B02 (1024 B each), builds B03 in 3072 B (1.5× C_min), B04 in 5120 B (1.4×) and B05, a playable 3D maze, in 12800 B (1.8×), all within the spec's budgets.**

## C_min so far

| ID | Budget | C_min | Toolchain and variant | MSVC best |
| --- | ---: | ---: | --- | ---: |
| B01 Return 42 | 4096 | **1024** | Clang 18 `-Oz` + lld-link 18, `/merge:.rdata=.text /merge:.pdata=.text` | 1536 |
| B02 Hello World | 6144 | **1024** | same | 1536 |
| B03 Win32 window | 10240 | **2048** | Clang 18 `-Oz` + lld-link 18, merged as above, `/subsystem:windows` | — |
| B04 OpenGL cube | 16384 | **3584** | same | — |
| B05 3D maze | 65536 | **7168** | same | 8192 (`/O1`, merged) |

All C builds count (`bench/size/sizes.csv`). Each:

- has no CRT: `/nodefaultlib`, its own `start`, imports only from KERNEL32 (checked by `tools/pe/pecheck.py`);
- has `.pdata` for every non-leaf function (Clang needs `-fasynchronous-unwind-tables`; without it, `-ffreestanding` builds have **no** unwind data, which would not be an equivalent comparison);
- has ASLR + NX, and no section that is both writable and executable;
- rebuilds byte-identically (`/Brepro`; checked by building twice);
- runs on Windows 10 x64 with exit codes 0/42/255, and B02 writes exactly `Rattle Win64\r\n` to a redirected stdout (`tests/win64/run-hello.ps1`);
- for B03 and B04 (`bench/size/c/window.c`, `cube.c`, frozen behaviour in their headers, shared with `tests/win64/window.rt` and `cube.rt`) passes `tests/win64/run-window.ps1`, which checks from outside the program the 800 × 600 client area, its pixels (B03's fill color; B04's clear color in a corner and changing faces at the center) and exit code 0 after Esc and after a close (WM_CLOSE, as the X button sends). B03 and B04 import also from USER32, GDI32 and OPENGL32, which the spec allows for them. B05 (`bench/size/c/maze.c`) passes `tests/win64/run-maze.py`, which makes the same mazes from the seed, finds a way through and sends the keys: it checks a walk into a wall, that the exit does nothing before all five items are held, the count in the title after each item, the victory screen, and that R starts the next maze, which it plays through too. A copy of `maze.c` without the wall check fails it. B05's C needs its own `memset`, since both compilers turn the loop that fills the grid into a call to it. MSVC builds of B03 and B04 are not made yet; B05's (`cl /O1`, merged) is 8192 B.

Build: `bench\size\build-c-msvc.cmd` (Windows, VS 18 / MSVC 19.51) and `bench/size/build-c-clang.sh` (build container, `SRC_DIR=/host/bench/size`).

## Why B01/B02 are hard

With `SectionAlignment = 4096` and `FileAlignment = 512`, a spec-conforming image with code is at least **1024 B**: a 512 B header block plus one 512 B section block. Clang/LLD already reaches it, so a spec-conforming Rattle image can only **tie** B01 and B02. A strict win needs a layout outside the letter of the PE format. Tested on Windows 10 x64 (`tools/pe/m0.py`):

| Layout | Bytes | Windows 10 |
| --- | ---: | --- |
| Section raw data at file offset 0, overlapping the headers | 512 | Loads, but the section reads as empty (`PointerToRawData = 0` means "none"), so it crashes |
| Same with `PointerToRawData = 1` | 512 | Refused: "not a valid application" |
| Last section's `SizeOfRawData` = its real length, file ends there | **648** | **Runs correctly.** `llvm-readobj`/`llvm-objdump` read it |
| Last section declared 512 B, file shorter | 648 | Refused |

The short-tail layout keeps NX, ASLR, unwind data and imports. It breaks only the rule that `SizeOfRawData` is a multiple of `FileAlignment`. `pecheck.py` reports that as a problem unless `--allow-short-tail` is given. **Whether a short-tail Rattle image counts as a win is a decision for the project owner. Until then it is reported separately and doesn't count.**

## Rattle results

| benchmark | Rattle profile | bytes | C_min | ratio | Windows 10 |
| --- | --- | ---: | ---: | ---: | --- |
| B01 (`tests/win64/exit42.rt`) | `--baseline` | 38912 | 1024 | 38.0× | exit 42, PASS |
| B01 (`tests/win64/exit42.rt`) | **`-Oz`** | **1024** | 1024 | **1.00× (tie)** | exit 42, PASS |
| B02 (`tests/win64/hello.rt`, `std::io`) | `--baseline` | 139776 | 1024 | 136.5× | exact bytes, exit 0, PASS |
| B02 (`tests/win64/hello.rt`, `std::io`) | `-Oz` | 125952 | 1024 | 123.0× | exact bytes, exit 0, PASS |
| B02 (`tests/win64/hello_raw.rt`, `write` call) | `-Oz` step 1 | 34816 | 1024 | 34.0× | exact bytes, exit 0, PASS |
| B02 (`tests/win64/hello_raw.rt`, `write` call) | **`-Oz` step 2** | **19968** | 1024 | 19.5× | exact bytes, exit 0, PASS |
| B01 (`tests/win64/exit42.rt`) | `-O3` | 38400 | 1024 | 37.5× | exit 42, PASS |
| B02 (`tests/win64/hello.rt`, `std::io`) | `-O3` | 47104 | 1024 | 46.0× | exact bytes, exit 0, PASS |
| B02 (`tests/win64/hello_raw.rt`, `write` call) | `-O3` | 38400 | 1024 | 37.5× | exact bytes, exit 0, PASS |
| B01 (`tests/win64/exit42.rt`) | **`-Oz` (O3)** | **1024** | 1024 | **1.00× (tie)** | exit 42, PASS |
| B02 (`tests/win64/hello.rt`, `std::io`) | **`-Oz` (O3)** | **1536** | 1024 | **1.50×** | exact bytes, exit 0, PASS |
| B02 (`tests/win64/hello_raw.rt`, `write` call) | `-Oz` (O3) | 1536 | 1024 | 1.50× | exact bytes, exit 0, PASS |

B01 at `-Oz` is a header block plus one 512 B block holding code, constants, imports, unwind data and `.pdata` (184 B of code, `.rdata` merged into `.text` as in the C baseline). It ties C_min; beating it needs a layout outside the PE format's letter (see above), which is the owner's decision.

B02's gap is the table runtime, which baseline code reaches as soon as it uses a generic function, and for `hello.rt` the heap that `std::io` uses (68 KB). Step 2 cuts the runtime's layout engine for named types when the program links no type recipe (29 KB → ~14 KB in `hello_raw`). The rest needs generics specialized at compile time ([WIN64_STATUS.md](../../WIN64_STATUS.md)).

`-O3` (compiler `rattle-win64-52e38c23`, frames with a reserved `rbp`) specializes all generics. That takes `hello.rt` from 126 KB to 47 KB. Its link does not prune yet, so every image keeps the ~32 KB table runtime. An `-Oz` profile on top of O3 is the next step for B02 ([WIN64_STATUS.md](../../WIN64_STATUS.md)).

| B02 (`tests/win64/hello.rt`, `std::io`) | **`-Oz` (O3), `1cc3c735`** | **1024** | 1024 | **1.00× (tie)** | exact bytes, exit 0, PASS |
| B03 (`tests/win64/window.rt`) | **`-Oz` (O3), `1cc3c735`** | **4608** | 2048 | 2.25× | client 800×600, color, Esc and close exit 0, PASS |
| B03 (`tests/win64/window.rt`) | `-O3`, `1cc3c735` | 41472 | 2048 | 20.3× | PASS |
| B04 (`tests/win64/cube.rt`) | **`-Oz` (O3), `1cc3c735`** | **7680** | 3584 | 2.14× | clear color, turning, Esc and close exit 0, PASS |
| B04 (`tests/win64/cube.rt`) | `-O3`, `1cc3c735` | 47616 | 3584 | 13.3× | PASS |
| B05 (`tests/win64/maze.rt`) | **`-Oz` (O3), `1cc3c735`** | **16384** | 7168 | 2.29× | two mazes played to the end, restart, Esc and close exit 0, PASS |
| B05 (`tests/win64/maze.rt`) | `-O3`, `1cc3c735` | 57856 | 7168 | 8.1× | PASS |

`-Oz` is now O3 tuned for size (compiler `rattle-win64-d739c44c`); the rows above marked `-Oz` without "(O3)" are the earlier baseline profile, now `-Oz --baseline`. At `-Oz`, `hello.rt` through `std::io` links neither the table runtime nor the heap: 489 B of code, of which the `_write` routine is 262 B. ~140 B of that saves registers around `WriteFile`, and without it B02 would tie C at 1024 B.

**B02 tie** (compiler `rattle-win64-1cc3c735`). Two changes took `hello.rt` from 1536 B to 1024 B. `_write` now keeps only the registers that Rattle's convention needs kept (`rbx`, `rbp`, `r12`-`r15`), which Windows keeps anyway: 262 B → 111 B. And the import tables come last in the section, ending with the descriptors' 20-byte terminator of zeros, which the file leaves out: a section's raw data stops at its last non-zero byte, and the loader fills the rest of its virtual size with zeros, as the PE format specifies. `.text` is 0x210 bytes in memory and 0x1FC on disk.

**B03 and B04.** Of `.text`, the adapters to Microsoft's convention take most: B03 has 2606 B of code, of which 1831 B are 17 adapters, 700 B the program and 75 B the runtime; B04 has 5164 B, of which 3258 B are 31 adapters and 1831 B the program. An adapter opens a Win64 frame, checks the stack, saves the argument registers it reads, fills Windows' registers and calls through the IAT slot (about 100 B each; a window procedure's entry adapter, which saves what Windows keeps, 389 B). Sharing adapters of the same shape, or calling Windows directly from O3 code, would bring both close to C.

**B05.** 13168 B of `.text`: 37 adapters 3835 B, the runtime 75 B, the program 9258 B. The C program's whole image is 7168 B, so here the gap is in O3's code for the program as much as in the adapters: it inlines the drawing loops and keeps every float constant as its own load.

**Smaller adapters** (compiler `rattle-win64-7282b140`). An import of at most four arguments now gets a short adapter: it moves the arguments from Rattle's registers to Windows' as one parallel move (none at all for `glVertex3f`, whose floats are already in `xmm0`-`xmm2`), puts the address of its IAT slot in `r11` and jumps to `win64::call`, a routine all of them share, which opens the frame, checks the stack and calls. A narrow result is extended by a routine of 8-9 bytes that calls the shared one. Imports with more arguments store those past the fourth straight from where Rattle passed them and move the rest; the window procedure's adapter moves Windows' arguments to Rattle's registers instead of through memory. At `-Oz` adapters are packed with no alignment, as the runtime's routines are.

| program | before | now | C_min | adapters before → now | program code |
| --- | ---: | ---: | ---: | ---: | ---: |
| B03 `window.rt` | 4608 | **3072** | 2048 | 1831 B (17) → 777 B (20 with shared) | 700 B |
| B04 `cube.rt` | 7680 | **5120** | 3584 | 3258 B (31) → 1096 B (35) | 1831 B |
| B05 `maze.rt` | 16384 | **12800** | 7168 | 3835 B (37) → 1244 B (41) | 9258 B |

What is left of the gap is mostly the program's own code at O3; the window procedure's adapter (305 B, of which 160 B save and restore `xmm6`-`xmm15`) is the largest adapter left.
