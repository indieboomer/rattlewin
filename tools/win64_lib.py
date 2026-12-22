"""Builds the library's code for x86_64-windows-nocrt, next to its Bazel-built interfaces.

The `.rto` that `rattle build --baseline` links for a library crate is its O3 object, made for
Linux. A Win64 build reads `{stem}.win64.rto` instead. This makes those: it asks Bazel for the
`object --baseline` action of each crate, and runs it again with the given compiler,
`--target x86_64-windows-nocrt` and another output.

    python3 tools/win64_lib.py RATTLE OUT [CRATE...]     (in the Bazel workspace)

OUT then holds, for each crate, `NAME.rti`, `NAME.rtc` and `NAME.rtb` (links to Bazel's) and
`NAME.win64.rto`. Pass `NAME=OUT/NAME.rti` to `rattle build --target x86_64-windows-nocrt`.
"""

from __future__ import annotations

import json
import os
import subprocess
import sys

DEFAULT_CRATES = ["core", "os", "access", "heap", "global", "alloc", "std"]


def actions(crates: list[str]) -> list[dict]:
    targets = " + ".join(f"//library/{name}" for name in crates)
    query = f'mnemonic("RattleObject", {targets})'
    text = subprocess.run(
        ["bazel", "aquery", query, "--output=jsonproto"],
        check=True, capture_output=True, text=True,
    ).stdout
    found = json.loads(text)
    paths = path_table(found)
    out = []
    for action in found.get("actions", []):
        outputs = [paths[i] for i in action.get("outputIds", [])]
        if any(path.endswith(".baseline.rto") for path in outputs):
            out.append({"arguments": action["arguments"], "output": outputs[0]})
    return out


def path_table(found: dict) -> dict:
    fragments = {f["id"]: f for f in found.get("pathFragments", [])}

    def path(fragment_id: int) -> str:
        parts = []
        while fragment_id:
            fragment = fragments[fragment_id]
            parts.append(fragment["label"])
            fragment_id = fragment.get("parentId", 0)
        return "/".join(reversed(parts))

    return {a["id"]: path(a["pathFragmentId"]) for a in found.get("artifacts", [])}


def rewrite(arguments: list[str], rattle: str, output: str) -> list[str]:
    words = list(arguments)
    words[0] = rattle
    at = words.index("--output")
    words[at + 1] = output
    assert "--baseline" in words, words
    return words[:2] + ["--target", "x86_64-windows-nocrt"] + words[2:]


def main() -> None:
    rattle, out = os.path.abspath(sys.argv[1]), os.path.abspath(sys.argv[2])
    crates = sys.argv[3:] or DEFAULT_CRATES
    os.makedirs(out, exist_ok=True)
    execroot = subprocess.run(["bazel", "info", "execution_root"], check=True,
                              capture_output=True, text=True).stdout.strip()
    found = actions(crates)
    by_name = {}
    for action in found:
        name = os.path.basename(action["output"]).removesuffix(".baseline.rto")
        by_name[name] = action
    missing = [name for name in crates if name not in by_name]
    if missing:
        raise SystemExit(f"no `object --baseline` action for {missing}")

    for name in crates:
        action = by_name[name]
        stem = os.path.join(execroot, action["output"].removesuffix(".baseline.rto"))
        # `.rtb` holds the crate's MIR bodies, which `rattle build -O3` compiles again.
        for extension in ("rti", "rtc", "rtb"):
            link = os.path.join(out, f"{name}.{extension}")
            if os.path.lexists(link):
                os.remove(link)
            os.symlink(f"{stem}.{extension}", link)
        output = os.path.join(out, f"{name}.win64.rto")
        words = rewrite(action["arguments"], rattle, output)
        print(f"{name}: {' '.join(words[1:4])} ... -> {output}", flush=True)
        subprocess.run(words, check=True, cwd=execroot)


if __name__ == "__main__":
    main()
