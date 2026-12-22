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
