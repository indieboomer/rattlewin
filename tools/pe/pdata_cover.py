"""Checks, function by function, that every Rattle frame in an image has its `.pdata` entry.

    python tools/pe/pdata_cover.py IMAGE.exe [MAP]      (MAP defaults to IMAGE.exe.map)

For each `.text` item in the link map with bytes, it reads the item's first bytes. An item that
opens the Win64 frame (`lea rsp, [rsp-8]; mov [rsp], rbp; mov rbp, rsp`) must have a
RUNTIME_FUNCTION that begins at its RVA and ends at its end. So must any item that `.pdata`
names. Items with neither are listed by count only: frameless leaves, which need none.
Exits 1 on any problem.
"""

from __future__ import annotations

import re
import struct
import sys

# The Win64 prologue `lea rsp,[rsp-8]; mov [rsp],rbp; mov rbp,rsp`. Both Rattle encoders write
# `mov rbp,rsp` as 48 8b ec; the other encoding (48 89 e5) is listed too. An earlier version
# looked only for that one, so it never found a framed item without .pdata.
PROLOGUES = (
    bytes.fromhex("488d6424f848892c24488bec"),
    bytes.fromhex("488d6424f848892c244889e5"),
)
PROLOGUE_SIZE = 12


def sections(image: bytes):
    pe = struct.unpack_from("<I", image, 0x3C)[0]
    count = struct.unpack_from("<H", image, pe + 6)[0]
    optional = struct.unpack_from("<H", image, pe + 20)[0]
    directories = pe + 24 + 112
    exception = struct.unpack_from("<II", image, directories + 8 * 3)
    found = []
    for index in range(count):
        at = pe + 24 + optional + 40 * index
        vsize, rva, raw_size, raw = struct.unpack_from("<IIII", image, at + 8)
        found.append((rva, vsize, raw, raw_size))
    return found, exception


def read(image: bytes, found, rva: int, size: int) -> bytes:
    for start, vsize, raw, raw_size in found:
        if start <= rva < start + vsize:
            offset = raw + rva - start
            return image[offset : offset + size]
    raise ValueError(f"RVA {rva:#x} is in no section")


def main() -> int:
    path = sys.argv[1]
    map_path = sys.argv[2] if len(sys.argv) > 2 else path + ".map"
    image = open(path, "rb").read()
    found, (pdata_rva, pdata_size) = sections(image)
    entries = {}
    table = read(image, found, pdata_rva, pdata_size) if pdata_size else b""
    for at in range(0, len(table), 12):
        begin, end, _ = struct.unpack_from("<III", table, at)
        entries[begin] = end

    problems = []
    framed = leaves = 0
    seen = set()
    for line in open(map_path, encoding="utf-8"):
        match = re.match(r"([0-9a-f]{8})\s+(\d+)\s+\.text\s+(.*)", line)
        if not match:
            continue
        rva, size, name = int(match[1], 16), int(match[2]), match[3]
        if size == 0 or rva in seen:
            continue
        seen.add(rva)
        opens = read(image, found, rva, PROLOGUE_SIZE) in PROLOGUES
        if rva in entries:
            framed += 1
            if entries[rva] != rva + size:
                problems.append(f"{name}: .pdata ends at {entries[rva]:#x}, the item at {rva + size:#x}")
        elif opens:
            problems.append(f"{name} at {rva:#x} opens a frame but has no .pdata entry")
        else:
            leaves += 1
    stray = set(entries) - seen
    for begin in sorted(stray):
        problems.append(f".pdata entry at {begin:#x} begins no map item")

    for problem in problems:
        print("PROBLEM", problem)
    state = "OK  " if not problems else "FAIL"
    print(f"{state} {path}: {framed} items with .pdata, {leaves} frameless, {len(entries)} entries")
    return 1 if problems else 0


if __name__ == "__main__":
    sys.exit(main())
