# Changes to upstream Rattle

This folder is an overlay on [anthropics/rattle](https://github.com/anthropics/rattle) at commit `3237c1496bb7566637d2bacf51c67d8c984d4e56`, under `rattle/`. Each path below is relative to `rattle/`.

As the Apache License 2.0 (section 4b) asks, this file states which upstream files were changed. The changes were made in 2026 by the Rattle Win64 contributors. They add a Windows x64 target: a PE32+ linker, a Windows start routine and system-call routines, Win64 stack frames and unwind data, the `-Oz` profile, and calls between Rattle and Windows (FFI adapters, the GUI subsystem). `git diff` against the upstream commit shows each change exactly.

## Changed upstream files (53)

- `compiler/backend/abi/ffi/adapters/src/lib.rt`
- `compiler/backend/build/lanes/src/context.rt`
- `compiler/backend/build/lanes/src/pieces.rt`
- `compiler/backend/build/objects/src/emitter.rt`
- `compiler/backend/build/objects/src/lib.rt`
- `compiler/backend/build/src/config.rt`
- `compiler/backend/build/src/generate.rt`
- `compiler/backend/build/src/lib.rt`
- `compiler/backend/build/src/quick.rt`
- `compiler/backend/codegen/BUILD.bazel`
- `compiler/backend/codegen/baseline/src/call/results.rt`
- `compiler/backend/codegen/baseline/src/codegen.rt`
- `compiler/backend/codegen/baseline/src/function.rt`
- `compiler/backend/codegen/baseline/src/prologue.rt`
- `compiler/backend/codegen/baseline/src/scopes/witness.rt`
- `compiler/backend/codegen/baseline/src/scratch.rt`
- `compiler/backend/codegen/baseline/src/thunks.rt`
- `compiler/backend/codegen/baseline/src/thunks/short.rt`
- `compiler/backend/codegen/optimizing/emit/src/base.rt`
- `compiler/backend/codegen/optimizing/emit/src/lib.rt`
- `compiler/backend/codegen/optimizing/emit/src/rewrite.rt`
- `compiler/backend/codegen/optimizing/emit/src/scan.rt`
- `compiler/backend/codegen/optimizing/lowering/src/function.rt`
- `compiler/backend/codegen/optimizing/lowering/src/shared.rt`
- `compiler/backend/codegen/optimizing/lowering/src/shared/wrapper.rt`
- `compiler/backend/codegen/optimizing/passes/src/back.rt`
- `compiler/backend/codegen/optimizing/passes/src/options.rt`
- `compiler/backend/codegen/optimizing/pipeline/src/lib.rt`
- `compiler/backend/codegen/optimizing/src/lib.rt`
- `compiler/backend/codegen/optimizing/worker/src/lib.rt`
- `compiler/backend/codegen/optimizing/x86/layout/src/apart.rt`
- `compiler/backend/codegen/optimizing/x86/layout/src/base.rt`
- `compiler/backend/codegen/optimizing/x86/layout/src/frame.rt`
- `compiler/backend/codegen/optimizing/x86/layout/src/lib.rt`
- `compiler/backend/codegen/optimizing/x86/layout/src/saves.rt`
- `compiler/backend/codegen/src/define.rt`
- `compiler/backend/codegen/src/lib.rt`
- `compiler/backend/codegen/src/linked.rt`
- `compiler/backend/codegen/src/program.rt`
- `compiler/backend/passes/quick-specialize/src/policy.rt`
- `compiler/backend/runtime/src/lib.rt`
- `compiler/cli/BUILD.bazel`
- `compiler/cli/rattle/src/build/crates.rt`
- `compiler/cli/rattle/src/build/jobs.rt`
- `compiler/cli/rattle/src/build/schedule.rt`
- `compiler/cli/rattle/src/build/whole.rt`
- `compiler/cli/rattle/src/config.rt`
- `compiler/cli/src/arguments.rt`
- `compiler/cli/src/steps.rt`
- `compiler/driver/src/back.rt`
- `compiler/driver/src/back/series.rt`
- `compiler/driver/src/query.rt`
- `compiler/driver/src/session.rt`

## New files (20)

- `compiler/backend/abi/ffi/adapters/src/windows.rt`
- `compiler/backend/pe/BUILD.bazel`
- `compiler/backend/pe/src/format.rt`
- `compiler/backend/pe/src/imports.rt`
- `compiler/backend/pe/src/lib.rt`
- `compiler/backend/pe/src/write.rt`
- `compiler/backend/runtime/src/win64.rt`
- `tests/win64/compute.rt`
- `tests/win64/cube.rt`
- `tests/win64/deep.rt`
- `tests/win64/exit0.rt`
- `tests/win64/exit255.rt`
- `tests/win64/exit42.rt`
- `tests/win64/frames.rt`
- `tests/win64/generic.rt`
- `tests/win64/hello.rt`
- `tests/win64/hello_raw.rt`
- `tests/win64/maze.rt`
- `tests/win64/overflow.rt`
- `tests/win64/window.rt`
