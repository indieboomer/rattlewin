# Size report

Benchmarks from §8 of [the spec](../../Rattle_Win64_NoCRT.md). 1 KiB = 1024 B. Sizes are whole files on disk. **Only B01 and B02 have C baselines so far. Rattle B01 at `-Oz` ties C_min. B02 at `-Oz` (O3 tuned for size) is 1536 B, one file block more than C.**

## C_min so far

| ID | Budget | C_min | Toolchain and variant | MSVC best |
| --- | ---: | ---: | --- | ---: |
| B01 Return 42 | 4096 | **1024** | Clang 18 `-Oz` + lld-link 18, `/merge:.rdata=.text /merge:.pdata=.text` | 1536 |
| B02 Hello World | 6144 | **1024** | same | 1536 |
| B03–B05 | | — | not built yet | |

All C builds count (`bench/size/sizes.csv`). Each:

- has no CRT: `/nodefaultlib`, its own `start`, imports only from KERNEL32 (checked by `tools/pe/pecheck.py`);
- has `.pdata` for every non-leaf function (Clang needs `-fasynchronous-unwind-tables`; without it, `-ffreestanding` builds have **no** unwind data, which would not be an equivalent comparison);
- has ASLR + NX, and no section that is both writable and executable;
- rebuilds byte-identically (`/Brepro`; checked by building twice);
- runs on Windows 10 x64 with exit codes 0/42/255, and B02 writes exactly `Rattle Win64\r\n` to a redirected stdout (`tests/win64/run-hello.ps1`).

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

`-Oz` is now O3 tuned for size (compiler `rattle-win64-d739c44c`); the rows above marked `-Oz` without "(O3)" are the earlier baseline profile, now `-Oz --baseline`. At `-Oz`, `hello.rt` through `std::io` links neither the table runtime nor the heap: 489 B of code, of which the `_write` routine is 262 B. ~140 B of that saves registers around `WriteFile`, and without it B02 would tie C at 1024 B.
