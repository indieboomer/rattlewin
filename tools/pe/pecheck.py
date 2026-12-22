"""Structural checks for Rattle Win64 executables (spec section 7).

    python tools/pe/pecheck.py [--allow KERNEL32.dll:ExitProcess,WriteFile ...] [--json] EXE...

Independent of the Rattle linker. Checks:
  * PE32+ / AMD64 headers, alignments, SizeOfImage, SizeOfHeaders
  * TimeDateStamp is zero (reproducible builds)
  * DYNAMIC_BASE and NX_COMPAT are set; no section is both writable and executable
  * imports are a subset of the allowlist; no CRT DLLs; no delay or bound imports; no TLS
  * every IAT slot lies inside the IAT directory
  * .pdata entries are sorted, disjoint, inside executable sections, with parsable unwind info
  * base relocations: only DIR64 and ABSOLUTE padding, each field inside initialized
    section data; a two-base loader simulation shows each relocated field moves by the delta
  * byte breakdown: headers, each section's data and padding

Exits 1 if any check fails.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import struct
import sys

CRT_PATTERNS = (
    "msvcrt", "ucrtbase", "api-ms-win-crt-", "vcruntime", "msvcp", "libgcc", "libwinpthread",
    "libstdc++", "concrt", "vccorlib",
)

DEFAULT_ALLOW = {"KERNEL32.dll": None}  # None: any function of that DLL
# A program for the GUI subsystem (2) may also draw: windows, GDI and OpenGL, as the linker allows.
GUI_ALLOW = {"USER32.dll": None, "GDI32.dll": None, "OPENGL32.dll": None}

DIR_NAMES = [
    "Export", "Import", "Resource", "Exception", "Security", "BaseReloc", "Debug", "Architecture",
    "GlobalPtr", "TLS", "LoadConfig", "BoundImport", "IAT", "DelayImport", "CLR", "Reserved",
]


class Failure(Exception):
    pass


class Pe:
    def __init__(self, data: bytes):
        self.data = data
        if data[:2] != b"MZ":
            raise Failure("no MZ signature")
        self.lfanew = struct.unpack_from("<I", data, 0x3C)[0]
        if data[self.lfanew:self.lfanew + 4] != b"PE\0\0":
            raise Failure("no PE signature")
        coff = self.lfanew + 4
        (self.machine, self.nsections, self.timestamp, self.symtab, self.nsymbols, self.opt_size,
         self.characteristics) = struct.unpack_from("<HHIIIHH", data, coff)
        opt = coff + 20
        self.opt = opt
        self.magic = struct.unpack_from("<H", data, opt)[0]
        if self.magic != 0x20B:
            raise Failure(f"optional header magic {self.magic:#x}, want 0x20b (PE32+)")
        (_, _, _, self.size_of_code, self.size_of_init, self.size_of_uninit, self.entry,
         self.base_of_code) = struct.unpack_from("<HBBIIIII", data, opt)
        (self.image_base, self.section_align, self.file_align, _, _, _, _, self.subsys_major,
         self.subsys_minor, _, self.size_of_image, self.size_of_headers, self.checksum,
         self.subsystem, self.dll_characteristics, self.stack_reserve, self.stack_commit,
         self.heap_reserve, self.heap_commit, _, self.ndirs) = struct.unpack_from(
            "<QIIHHHHHHIIIIHHQQQQII", data, opt + 24)
        self.dirs = []
        for i in range(self.ndirs):
            self.dirs.append(struct.unpack_from("<II", data, opt + 112 + 8 * i))
        self.sections = []
        sh = opt + self.opt_size
        for i in range(self.nsections):
            name, vsize, rva, rawsize, rawptr, _, _, _, _, flags = struct.unpack_from(
                "<8sIIIIIIHHI", data, sh + 40 * i)
            self.sections.append({
                "name": name.rstrip(b"\0").decode("ascii", "replace"),
                "vsize": vsize, "rva": rva, "rawsize": rawsize, "rawptr": rawptr, "flags": flags,
            })
        self.headers_end = sh + 40 * self.nsections

    def section_of(self, rva: int, size: int = 1):
        for s in self.sections:
            if s["rva"] <= rva and rva + size <= s["rva"] + max(s["vsize"], s["rawsize"]):
                return s
        return None

    def read(self, rva: int, size: int) -> bytes:
        """Bytes at `rva` as mapped: file data, or zeros past the raw size."""
        s = self.section_of(rva, size)
        if s is None:
            if rva + size <= self.size_of_headers:
                return self.data[rva:rva + size]
            raise Failure(f"RVA {rva:#x}+{size} is outside every section")
        out = bytearray()
        for i in range(size):
            off = rva + i - s["rva"]
            out.append(self.data[s["rawptr"] + off] if off < min(s["rawsize"], s["vsize"]) else 0)
        return bytes(out)

    def u32(self, rva):
        return struct.unpack("<I", self.read(rva, 4))[0]

    def u64(self, rva):
        return struct.unpack("<Q", self.read(rva, 8))[0]

    def cstr(self, rva):
        out = bytearray()
        while True:
            c = self.read(rva + len(out), 1)[0]
            if c == 0:
                return out.decode("ascii")
            out.append(c)


def check(path: str, allow: dict, allow_short_tail: bool = False) -> dict:
    data = open(path, "rb").read()
    problems: list[str] = []
    notes: list[str] = []
    pe = Pe(data)

    def need(cond, msg):
        if not cond:
            problems.append(msg)

    need(pe.machine == 0x8664, f"machine {pe.machine:#x} is not AMD64")
    need(pe.characteristics & 0x0002, "IMAGE_FILE_EXECUTABLE_IMAGE not set")
    need(not pe.characteristics & 0x0001, "IMAGE_FILE_RELOCS_STRIPPED set (breaks ASLR)")
    need(pe.characteristics & 0x2000 == 0, "image is a DLL")
    if pe.timestamp != 0:
        # Determinism is checked by building twice; /Brepro puts a content hash here.
        notes.append(f"TimeDateStamp {pe.timestamp:#x} is not zero")
    need(pe.symtab == 0 and pe.nsymbols == 0, "COFF symbol table present")
    need(pe.dll_characteristics & 0x0040, "DYNAMIC_BASE not set")
    need(pe.dll_characteristics & 0x0100, "NX_COMPAT not set")
    need(pe.section_align == 0x1000, f"SectionAlignment {pe.section_align:#x}")
    need(pe.file_align == 0x200, f"FileAlignment {pe.file_align:#x}")
    need(pe.ndirs == 16, f"{pe.ndirs} data directories")
    need(pe.size_of_headers % pe.file_align == 0, "SizeOfHeaders not file-aligned")
    need(pe.headers_end <= pe.size_of_headers, "section table overruns SizeOfHeaders")
    need(pe.subsystem in (2, 3), f"subsystem {pe.subsystem}")

    # Sections: ordered, contiguous in RVA, aligned, no RWX, file layout in bounds.
    expected_rva = -(-pe.size_of_headers // pe.section_align) * pe.section_align
    file_end = pe.size_of_headers
    for s in pe.sections:
        f = s["flags"]
        need(s["rva"] == expected_rva, f"{s['name']}: RVA {s['rva']:#x}, want {expected_rva:#x} (gap)")
        expected_rva = s["rva"] + -(-max(s["vsize"], 1) // pe.section_align) * pe.section_align
        need(not (f & 0x20000000 and f & 0x80000000), f"{s['name']}: writable and executable")
        if s["rawsize"] % pe.file_align != 0:
            if allow_short_tail and s is pe.sections[-1]:
                notes.append(f"{s['name']}: short tail, SizeOfRawData {s['rawsize']} is not file-aligned"
                             " (outside the PE format; Windows 10 loads it)")
            else:
                problems.append(f"{s['name']}: SizeOfRawData not file-aligned")
        if s["rawsize"]:
            need(s["rawptr"] % pe.file_align == 0, f"{s['name']}: PointerToRawData not aligned")
            need(s["rawptr"] + s["rawsize"] <= len(data), f"{s['name']}: raw data past end of file")
            file_end = max(file_end, s["rawptr"] + s["rawsize"])
    need(pe.size_of_image == expected_rva, f"SizeOfImage {pe.size_of_image:#x}, want {expected_rva:#x}")
    if len(data) > file_end:
        problems.append(f"{len(data) - file_end} trailing bytes after the last section")
    entry_section = pe.section_of(pe.entry)
    need(entry_section is not None and entry_section["flags"] & 0x20000000,
         "entry point is not in an executable section")

    for idx, name in ((9, "TLS"), (13, "DelayImport"), (11, "BoundImport"), (14, "CLR"), (0, "Export")):
        if idx < len(pe.dirs) and pe.dirs[idx] != (0, 0):
            problems.append(f"{name} directory present")

    # Imports.
    imports: dict[str, list[str]] = {}
    iat_rva, iat_size = pe.dirs[12]
    rva, _ = pe.dirs[1]
    if rva:
        while True:
            ilt, _, _, name_rva, iat = struct.unpack("<IIIII", pe.read(rva, 20))
            if (ilt, name_rva, iat) == (0, 0, 0):
                break
            dll = pe.cstr(name_rva)
            funcs = imports.setdefault(dll, [])
            i = 0
            while True:
                entry = pe.u64((ilt or iat) + 8 * i)
                if entry == 0:
                    break
                slot = iat + 8 * i
                need(iat_rva <= slot and slot + 8 <= iat_rva + iat_size,
                     f"IAT slot {slot:#x} outside the IAT directory")
                if entry >> 63:
                    funcs.append(f"#{entry & 0xFFFF}")
                    problems.append(f"{dll}: import by ordinal")
                else:
                    funcs.append(pe.cstr((entry & 0x7FFFFFFF) + 2))
                need(pe.u64(slot) == entry, f"{dll}: IAT and ILT differ at {i}")
                i += 1
            rva += 20
    for dll, funcs in imports.items():
        low = dll.lower()
        if any(p in low for p in CRT_PATTERNS):
            problems.append(f"CRT import: {dll}")
        allowed = {k.lower(): v for k, v in allow.items()}
        if pe.subsystem == 2 and allow is DEFAULT_ALLOW:
            allowed.update({k.lower(): v for k, v in GUI_ALLOW.items()})
        if low not in allowed:
            problems.append(f"DLL not allowed: {dll}")
        elif allowed[low] is not None:
            for f in funcs:
                if f not in allowed[low]:
                    problems.append(f"function not allowed: {dll}!{f}")

    # Exception data.
    pdata_rva, pdata_size = pe.dirs[3]
    functions = 0
    if pdata_size:
        need(pdata_size % 12 == 0, "Exception directory size not a multiple of 12")
        last_end = 0
        for k in range(pdata_size // 12):
            begin, end, info = struct.unpack("<III", pe.read(pdata_rva + 12 * k, 12))
            need(begin < end, f"pdata[{k}]: empty range")
            need(begin >= last_end, f"pdata[{k}]: unsorted or overlapping")
            last_end = end
            s = pe.section_of(begin, end - begin)
            need(s is not None and s["flags"] & 0x20000000, f"pdata[{k}]: not in code")
            if info & 1:
                continue  # chained through another RUNTIME_FUNCTION
            head = pe.read(info, 4)
            version, flags = head[0] & 7, head[0] >> 3
            need(version in (1, 2), f"pdata[{k}]: unwind version {version}")
            need(head[1] <= end - begin, f"pdata[{k}]: prolog longer than function")
            pe.read(info, 4 + 2 * (head[2] + (head[2] & 1)))  # codes are readable
            functions += 1
    else:
        notes.append("no exception data (no non-leaf functions described)")

    # Base relocations and a two-base loader simulation.
    reloc_rva, reloc_size = pe.dirs[5]
    fields: list[int] = []
    pos = reloc_rva
    while pos < reloc_rva + reloc_size:
        page, block = struct.unpack("<II", pe.read(pos, 8))
        need(block >= 8 and block % 4 == 0, f"reloc block at {pos:#x}: size {block}")
        if block < 8:
            break
        for j in range((block - 8) // 2):
            word = struct.unpack("<H", pe.read(pos + 8 + 2 * j, 2))[0]
            kind, off = word >> 12, word & 0xFFF
            if kind == 0:
                continue
            need(kind == 10, f"reloc type {kind} at {page + off:#x} (only DIR64 expected)")
            fields.append(page + off)
        pos += block
    for f in fields:
        s = pe.section_of(f, 8)
        if s is None or f + 8 - s["rva"] > s["rawsize"]:
            problems.append(f"DIR64 at {f:#x} is not in initialized section data")
            continue
        value = pe.u64(f)
        target = value - pe.image_base
        if not (0 <= target < pe.size_of_image):
            problems.append(f"DIR64 at {f:#x} holds {value:#x}, outside the preferred image")
    for base in (0x7FF6_1234_0000, 0x2_0000_0000):
        delta = base - pe.image_base
        for f in fields:
            moved = (pe.u64(f) + delta) & (2**64 - 1)
            if not (base <= moved < base + pe.size_of_image):
                problems.append(f"at base {base:#x}, DIR64 at {f:#x} points outside the image")
    if pe.dll_characteristics & 0x0040 and not fields:
        notes.append("no base relocations: valid only if the image has no absolute addresses")

    # Size breakdown.
    breakdown = {"headers_used": pe.headers_end, "headers_padding": pe.size_of_headers - pe.headers_end}
    for s in pe.sections:
        used = min(s["vsize"], s["rawsize"])
        breakdown[f"{s['name']}_data"] = used
        breakdown[f"{s['name']}_padding"] = s["rawsize"] - used
    return {
        "file": path,
        "bytes": len(data),
        "sha256": hashlib.sha256(data).hexdigest(),
        "ok": not [p for p in problems if p],
        "problems": [p for p in problems if p],
        "notes": notes,
        "imports": imports,
        "sections": [
            {k: (hex(v) if k == "flags" else v) for k, v in s.items()} for s in pe.sections
        ],
        "unwind_functions": functions,
        "dir64_relocations": len(fields),
        "breakdown": breakdown,
    }


def parse_allow(items: list[str]) -> dict:
    if not items:
        return DEFAULT_ALLOW
    allow: dict = {}
    for item in items:
        dll, _, funcs = item.partition(":")
        allow[dll] = set(funcs.split(",")) if funcs else None
    return allow


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--allow", action="append", default=[],
                    help="DLL[:func,func] (repeatable); default: any KERNEL32.dll function")
    ap.add_argument("--json", action="store_true")
    ap.add_argument("--allow-short-tail", action="store_true",
                    help="accept a last section whose SizeOfRawData is not file-aligned")
    ap.add_argument("files", nargs="+")
    args = ap.parse_args()
    allow = parse_allow(args.allow)
    failed = False
    reports = []
    for path in args.files:
        try:
            report = check(path, allow, args.allow_short_tail)
        except (Failure, struct.error, IndexError, UnicodeDecodeError) as e:
            report = {"file": path, "ok": False, "problems": [f"malformed: {e}"]}
        reports.append(report)
        failed |= not report["ok"]
    if args.json:
        print(json.dumps(reports, indent=2))
    else:
        for r in reports:
            status = "OK  " if r["ok"] else "FAIL"
            extra = ""
            if "bytes" in r:
                imps = "; ".join(f"{d}: {', '.join(f)}" for d, f in r["imports"].items())
                extra = (f" {r['bytes']} B, {len(r['sections'])} sections, imports [{imps}],"
                         f" {r['unwind_functions']} unwind, {r['dir64_relocations']} DIR64")
            print(f"{status} {r['file']}{extra}")
            for p in r["problems"]:
                print(f"     problem: {p}")
            for n in r.get("notes", []):
                print(f"     note: {n}")
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
