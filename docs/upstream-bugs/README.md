# Two upstream O3 miscompiles

Found while porting Rattle to Win64, then reproduced on Linux with the **unmodified** upstream compiler (anthropics/rattle at `3237c1496bb7566637d2bacf51c67d8c984d4e56`, `build/rattle` from `./bootstrap.sh`, sha256 `f33002fb…`) and its own Bazel-built libraries. No Win64 code is involved.

Both involve narrowing to `u8`, and both store outside the array they index.

| program | `--baseline` | `-O3` |
| --- | --- | --- |
| [fill_u8.rt](fill_u8.rt) | exit 7 (correct) | segmentation fault |
| [mod256_index.rt](mod256_index.rt) | exit 16 (correct) | segmentation fault |

1. **`fill_u8.rt`: a fill loop loses its exit.** `while i < buffer.len() { buffer[i] = seed.wrapping_add(i as u8); i += 1; }` on a `[u8; 10_000]` writes past the frame.
2. **`mod256_index.rt`: `% 256` is dropped from an index.** `here[(n % 256) as usize] = n as u8` on a `[u8; 256]` stores to `[here + n]`.

To reproduce, from upstream's `rattle/` folder after `./bootstrap.sh` and `bazel build //library/...`:

```sh
L=bazel-bin/library; c="core os access heap global alloc std"
for lv in --baseline -O3; do
  build/rattle build --unproved $lv --crate-name t --output /tmp/t \
    --library-crates ${c// /,} $(for x in $c; do echo $x=$L/$x/$x.rti; done) t=fill_u8.rt,core,std
  /tmp/t; echo "$lv exit=$?"
done
```

`--unproved` only skips proof checking. Upstream is "not accepting contributions", so this is meant for community forks that maintain the O3 generator.
