"""Deletes the trait-method overrides that Rattle refuses as `final` ("delete this override"),
reading their places from a build log. Each goes with its attributes and doc comments. Prints the
number of lines removed. The trait's provided method then runs instead, which gives the same
result for every correct override (they are only faster).
    python drop_overrides.py LOG ROOT_PREFIX LOCAL_ROOT
LOG's paths start with ROOT_PREFIX (the container's folder); LOCAL_ROOT is the same folder here."""
import re
import sys

log, prefix, local = sys.argv[1], sys.argv[2], sys.argv[3]
text = open(log, encoding="utf-8").read()
places = re.findall(r"error: delete this override.*?\n\s*--> (\S+):(\d+):\d+", text)
by_file = {}
for path, line in places:
    by_file.setdefault(path.replace(prefix, local, 1), set()).add(int(line))
removed = 0
for path, lines in by_file.items():
    source = open(path, encoding="utf-8").read().split("\n")
    cut = set()
    for line in lines:
        i = line - 1
        # Up to the `fn`, past its attributes.
        while not re.match(r"\s*(pub(\(\w+\))?\s+)?(const\s+)?(unsafe\s+)?fn\s", source[i]):
            i += 1
        start = line - 1
        while start > 0 and re.match(r"\s*(#\[|///)", source[start - 1]):
            start -= 1
        depth, j, opened = 0, i, False
        while True:
            depth += source[j].count("{") - source[j].count("}")
            opened = opened or "{" in source[j]
            if opened and depth == 0:
                break
            j += 1
        cut.update(range(start, j + 1))
    kept = [l for n, l in enumerate(source) if n not in cut]
    removed += len(cut)
    open(path, "w", encoding="utf-8", newline="\n").write("\n".join(kept))
print(removed)
