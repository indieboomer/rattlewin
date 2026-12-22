# Speed report: Rattle on Win64 against CRT-free C

Measured 2026-12-22 on the Windows 10 x64 host (20 threads). Six kernels, each written twice with the same algorithm: in Rattle (`rattle/*.rt`) and in C (`c/*.c`, no CRT). Each exits with its checksum & 255. [reference.py](reference.py) computes the checksums independently, and every run of every variant matched ([reference.txt](reference.txt)).

| kernel | what it stresses |
| --- | --- |
| fib | calls: `fib(40)` by plain recursion |
| sieve | byte stores with strides: primes up to 2,000,000, 60 times |
| collatz | branches and a data-dependent loop: Collatz steps for n < 2,000,000 |
| heapsort | loads, stores, comparisons: 262,144 values, 20 times |
| fnv | a dependent multiply chain: FNV-1a over 200,000,000 bytes |
| matmul | `f64`: a 192×192 product, 30 times |

**Compilers.**
- Rattle `rattle-win64-d739c44c` in four profiles: `-O3`, `-Oz` (O3 tuned for size), `--baseline`, `-Oz --baseline`.
- Clang 18 + lld-link at `-O2` and `-Oz`.
- MSVC 19.51 at `/O2` and `/O1`.

The C builds have no CRT and use `-fno-builtin`. Rattle uses `core::hint::black_box` and C a volatile, so no input is a compile-time constant.

**Method.** `run.ps1` starts each `.exe` 7 times and takes the median wall time. Starting and ending a process costs 3–6 ms (the `empty` program), which is under 2% of every time below. Raw numbers are in [results.csv](results.csv).

## Time (median, ms)

| kernel | clang -O2 | clang -Oz | MSVC /O2 | MSVC /O1 | **Rattle -O3** | **Rattle -Oz** | Rattle baseline | Rattle -Oz baseline |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| fib | 270 | 303 | 370 | 359 | 342 | 348 | 1305 | 1291 |
| sieve | 246 | 304 | 254 | 261 | 246 | 297 | 1348 | 1346 |
| collatz | 211 | 201 | 456 | 223 | 328 | 326 | 1837 | 1882 |
| heapsort | 393 | 408 | 360 | 387 | 367 | 338 | 2004 | 2004 |
| fnv | 178 | 177 | 178 | 175 | 181 | 176 | 1180 | 1190 |
| matmul | 176 | 176 | 180 | 188 | 173 | 183 | 1274 | 1304 |
| **geometric mean vs clang -O2** | 1.00× | 1.05× | 1.19× | 1.07× | **1.11×** | **1.13×** | 6.20× | 6.24× |
| size of the six images, B | 18432 | 14336 | 16896 | 13824 | 234496 | **9216** | 242688 | 121856 |

## Findings

- **Rattle `-O3` is within 11% of clang `-O2`** (geometric mean). It is faster than MSVC `/O2` (1.19×).
  - It ties or wins on sieve, heapsort, fnv and matmul.
  - It loses on collatz (1.56×) and fib (1.27×), which are the branchy and call-heavy kernels. They are the place to look at code quality next.
- **Rattle `-Oz` costs almost nothing in speed against `-O3`** (1.13× vs 1.11×). It makes the smallest images of all eight variants: 9216 B for the six kernels, against 14336 B for clang `-Oz` and 13824 B for MSVC `/O1`. Four of its six images are 1024 B; C's are 2048–2560 B.
- **The baseline generator is 6.2× slower than clang.** It is the bootstrapping generator and was never meant to be fast. `-Oz --baseline` only links differently, so its speed is the same.
- `-O3` images are large (38–40 KB) only because the `-O3` link does not prune the table runtime. `-Oz` shows the code itself is small.

## Compile time and memory (build container, Linux)

| what | time | peak memory |
| --- | ---: | ---: |
| `heapsort.rt`, `--baseline` / `-Oz --baseline` | < 0.01 s | 23 MB |
| `heapsort.rt`, `-Oz` / `-O3` | 0.04 s | 77–79 MB |
| `tests/win64/hello.rt` (`std::io`), `-Oz` / `-O3` | 0.06–0.07 s | 81–89 MB |
| `heapsort.c`, clang `-O2` / `-Oz` (compile only) | 0.04–0.05 s | 97–99 MB |
| Win64 library objects, 7 crates (`object --baseline`) | 2.2 s | 180 MB |

A program's build is as quick as Clang's. The `.rti`/`.rtb` library files that Bazel makes are not counted. Nor is `--unproved` checking: these builds check no proof. The compiler itself is a 112 MB binary, and rebuilding it (bootstrap) takes about 24 minutes.

## Other Rattle compilers

A search of GitHub on 2026-12-22 found no independent implementation of Rattle that compiles these kernels. The candidates:

| project | what it is | used here |
| --- | --- | --- |
| [anthropics/rattle](https://github.com/anthropics/rattle) at `f33002fb` | upstream, Linux ELF only | **yes**, run on Windows through rattle-win |
| [mohamedmastouri-hue/rattle-win](https://github.com/mohamedmastouri-hue/rattle-win) | not a compiler: a Windows loader that runs Linux Rattle ELF files by rewriting `syscall` into Windows calls, and bundles one into an `.exe` (`rattle2exe`) | **yes**, as the way to run Linux code on Windows |
| [olekspa/rattle-windows-compiler](https://github.com/olekspa/rattle-windows-compiler) | upstream compiler hosted on Windows, plus its own PE linker. It needs a seed compiler, MSVC and a prepared workspace that the repo does not ship. Its README reports only two `-O3` test programs and no speed data | no: no binary, and the build is not repeatable from the repo |
| [SamG-Coder/rattle](https://github.com/SamG-Coder/rattle) `backend/windows` | an AnTT program that turns a small subset of Rattle (scalars, pointers, `while`) into C for clang | no: no arrays, `use` or `std`, so no kernel compiles |
| [punnerud/rattle-macos](https://github.com/punnerud/rattle-macos) and other ARM64 ports | other targets | no: not x86-64 |

**How.** Each kernel was built for Linux at `-O3` twice: by upstream `rattle-upstream-f33002fb` with its own libraries, and by our `rattle-win64-d739c44c`. Each ELF was bundled into an `.exe` with rattle-win's `rattle2exe` and run like the other variants. Both compilers give the same checksums.

rattle-win needed one fix ([rattle-win-stack.patch](rattle-win-stack.patch)). It commits only 256 KB of the guest's 8 MB stack and commits the rest when a page faults. sieve, heapsort and matmul have frames of 0.3–2 MB, so their first store lands far below the committed part. Windows then has no stack left to deliver the fault to the handler, and the process dies with 0xC0000005. The fix commits 4 MB at the start.

| kernel | clang -O2 | **Rattle -O3 (Win64)** | upstream -O3, Linux ELF via rattle-win | ours -O3, Linux ELF via rattle-win |
| --- | ---: | ---: | ---: | ---: |
| fib | 264 | 340 | 265 | 267 |
| sieve | 246 | 248 | 249 | 251 |
| collatz | 209 | 334 | 334 | 333 |
| heapsort | 391 | 361 | 369 | 368 |
| fnv | 178 | 178 | 183 | 183 |
| matmul | 180 | 172 | 176 | 179 |
| **geometric mean vs clang -O2** | 1.00× | **1.11×** | 1.07× | 1.08× |
| size of one image, B | 2048–3584 | 38400–39936 | 374463 | 374463 |

These times are from a second run of `run.ps1` on the same day; the table above is from the first.

- **Upstream and our compiler make Linux code of the same speed.** The Win64 changes leave the Linux path alone.
- **Win64 `-O3` is slower than Linux `-O3` only on fib: 1.29× against 1.00×.** fib is all calls. On Win64, rbp is reserved for frames and every function has the rbp prologue, so recursion costs more. The other five kernels are within 3%.
- **collatz is 1.6× slower in every Rattle variant.** It is a weakness of the O3 generator, not of Win64.
- Going through rattle-win costs nothing measurable in time (`empty`: 5 ms against 4 ms). But every image is 374 KB, the size of the loader, against 1–2.5 KB for Rattle `-Oz`. Also, the result is not a native Windows program: it is a Linux program run by an emulation layer.

## Rattle compilers built in this project

The speed of baseline code has not changed across them, since each step changed only the link or added a generator. Sizes are from [SIZE_REPORT.md](../size/SIZE_REPORT.md).

| compiler | what it added | B01 exit42 | B02 hello (`std::io`) |
| --- | --- | ---: | ---: |
| `rattle-upstream-f33002fb` | upstream, Linux only | — | — |
| `rattle-win64-44e0f802` | M1/M2: Win64 baseline | 38912 | 139776 |
| `rattle-win64-c3fa9a3b` | `-Oz` step 1: pruned, packed link | 1024 | 125952 |
| `rattle-win64-244089c1` | `-Oz` step 2: no `lay_out_named` without type recipes | 1024 | 125952 |
| `rattle-win64-52e38c23` | `-O3` on Win64 (rbp frames) | 38400 (`-O3`) | 47104 (`-O3`) |
| `rattle-win64-d739c44c` | `-Oz` on O3 | **1024** | **1536** |

C_min for both is 1024 B.

## Reproducing

```
# container, from /work/dev/rattle; LIB is build-all.sh's OUT/lib
bash /host/bench/speed/build.sh /work/compilers/rattle-win64-d739c44c LIB /work/out/speed
# Windows
docker cp rattlewin:/work/out/speed build\speed      (then remove build\speed\linux-*)
bench\speed\build-c-msvc.cmd
.\bench\speed\run.ps1 -Root build\speed -Runs 7 -Csv bench\speed\results.csv
python bench\speed\reference.py                      (fnv takes minutes; --quick skips it)
```

Other compilers through rattle-win:

```
# container: rattle-win at e349491 with rattle-win-stack.patch, built with x86_64-w64-mingw32-gcc
make CC=x86_64-w64-mingw32-gcc build/rattle-win.exe build/rattle2exe.exe
# upstream -O3 Linux ELF, from /work/rattle/rattle (its own bazel-bin/library)
build/rattle build --unproved -O3 --crate-name K --output OUT/K \
  --library-crates core,os,access,heap,global,alloc,std core=bazel-bin/library/core/core.rti ... \
  K=/host/bench/speed/rattle/K.rt,core,std
# ours: the linux-rattle-o3 output of build.sh
# Windows: rattle2exe.exe ELF build\speed\linux-elf-via-rattle-win-up-o3\K.exe, then run.ps1 as above
```
