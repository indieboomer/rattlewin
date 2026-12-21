"""Reference PE32+ writer for Windows x64 (M0 loader tests).

This is an independent oracle, not the production linker: the production
linker lives in the Rattle compiler (compiler/backend/pe). It writes an image
from already-placed sections so that loader behaviour can be checked on real
Windows before the Rattle linker exists.

Only the standard library is used.
"""

from __future__ import annotations

import struct
from dataclasses import dataclass, field

IMAGE_BASE = 0x1_4000_0000
SECTION_ALIGN = 0x1000
FILE_ALIGN = 0x200

# Section characteristics.
CODE = 0x0000_0020
INITIALIZED = 0x0000_0040
UNINITIALIZED = 0x0000_0080
DISCARDABLE = 0x0200_0000
EXECUTE = 0x2000_0000
READ = 0x4000_0000
WRITE = 0x8000_0000

# Data directory indices.
DIR_IMPORT = 1
DIR_EXCEPTION = 3
DIR_BASERELOC = 5
DIR_IAT = 12

# DllCharacteristics.
HIGH_ENTROPY_VA = 0x0020
DYNAMIC_BASE = 0x0040
NX_COMPAT = 0x0100
TERMINAL_SERVER_AWARE = 0x8000

SUBSYSTEM_CUI = 3
SUBSYSTEM_GUI = 2

DOS_BYTES = 64
OPTIONAL_BYTES = 240
SECTION_HEADER_BYTES = 40


def align_up(value: int, alignment: int) -> int:
    return (value + alignment - 1) // alignment * alignment


@dataclass
class Section:
    name: str
    flags: int
    data: bytearray
    # Bytes beyond `data` that are zero in memory and absent from the file.
    zeros: int = 0
    rva: int = 0
    file_offset: int = 0

    @property
    def virtual_size(self) -> int:
        return len(self.data) + self.zeros


@dataclass
class Image:
    sections: list[Section]
    entry_rva: int = 0
    subsystem: int = SUBSYSTEM_CUI
    directories: dict[int, tuple[int, int]] = field(default_factory=dict)
    stack_reserve: int = 0x10_0000
    stack_commit: int = 0x1000
    # One section whose raw data starts at file offset 0 and so contains the headers. Its data
    # must leave zeros where the headers go.
    overlap_headers: bool = False
    # The last section's SizeOfRawData is its real length, and the file ends there. The PE
    # format asks for a multiple of FileAlignment; Windows 10 loads such an image anyway.
    exact_tail: bool = False


def place(sections: list[Section]) -> int:
    """Assigns RVAs and file offsets. Returns SizeOfHeaders."""
    headers = DOS_BYTES + 4 + 20 + OPTIONAL_BYTES + SECTION_HEADER_BYTES * len(sections)
    size_of_headers = align_up(headers, FILE_ALIGN)
    rva = align_up(size_of_headers, SECTION_ALIGN)
    offset = size_of_headers
    for section in sections:
        section.rva = rva
        section.file_offset = offset if section.data else 0
        rva = align_up(rva + max(section.virtual_size, 1), SECTION_ALIGN)
        offset += align_up(len(section.data), FILE_ALIGN)
    return size_of_headers


def write(image: Image) -> bytes:
    sections = image.sections
    assert sections[0].rva, "place() the sections first"
    size_of_headers = _headers_size(sections)
    last = sections[-1]
    size_of_image = align_up(last.rva + max(last.virtual_size, 1), SECTION_ALIGN)

    size_of_code = sum(align_up(len(s.data), FILE_ALIGN) for s in sections if s.flags & CODE)
    size_of_init = sum(align_up(len(s.data), FILE_ALIGN) for s in sections if s.flags & INITIALIZED)
    size_of_uninit = sum(s.zeros for s in sections if s.flags & UNINITIALIZED)
    base_of_code = next((s.rva for s in sections if s.flags & CODE), 0)

    out = bytearray()
    # DOS header: only e_magic and e_lfanew matter to the loader.
    dos = bytearray(DOS_BYTES)
    dos[0:2] = b"MZ"
    struct.pack_into("<I", dos, 0x3C, DOS_BYTES)
    out += dos
    out += b"PE\0\0"
    out += struct.pack(
        "<HHIIIHH",
        0x8664,  # AMD64
        len(sections),
        0,  # TimeDateStamp: zero for reproducible builds
        0,
        0,
        OPTIONAL_BYTES,
        0x0022,  # EXECUTABLE_IMAGE | LARGE_ADDRESS_AWARE
    )
    opt = bytearray()
    opt += struct.pack(
        "<HBBIIIII",
        0x20B,
        0,
        0,
        size_of_code,
        size_of_init,
        size_of_uninit,
        image.entry_rva,
        base_of_code,
    )
    opt += struct.pack(
        "<QIIHHHHHHIIIIHHQQQQII",
        IMAGE_BASE,
        SECTION_ALIGN,
        FILE_ALIGN,
        6, 0,  # OS version
        0, 0,  # image version
        6, 0,  # subsystem version
        0,  # Win32VersionValue
        size_of_image,
        size_of_headers,
        0,  # CheckSum
        image.subsystem,
        HIGH_ENTROPY_VA | DYNAMIC_BASE | NX_COMPAT | TERMINAL_SERVER_AWARE,
        image.stack_reserve,
        image.stack_commit,
        0x10_0000,
        0x1000,
        0,  # LoaderFlags
        16,
    )
    for index in range(16):
        rva, size = image.directories.get(index, (0, 0))
        opt += struct.pack("<II", rva, size)
    assert len(opt) == OPTIONAL_BYTES
    out += opt
    def raw_size(s: Section) -> int:
        if image.exact_tail and s is sections[-1]:
            return len(s.data)
        return align_up(len(s.data), FILE_ALIGN)

    for s in sections:
        name = s.name.encode("ascii")
        assert len(name) <= 8
        out += struct.pack(
            "<8sIIIIIIHHI",
            name,
            s.virtual_size,
            s.rva,
            raw_size(s),
            s.file_offset,
            0,
            0,
            0,
            0,
            s.flags,
        )
    assert len(out) <= size_of_headers
    if image.overlap_headers:
        (only,) = sections
        assert only.file_offset == 0
        assert not any(only.data[: len(out)]), "section data overlaps the headers"
        body = bytearray(only.data)
        body[: len(out)] = out
        body += bytes(align_up(len(body), FILE_ALIGN) - len(body))
        return bytes(body)
    out += bytes(size_of_headers - len(out))
    for s in sections:
        if not s.data:
            continue
        assert len(out) == s.file_offset
        out += s.data
        out += bytes(raw_size(s) - len(s.data))
    return bytes(out)


def _headers_size_exact(sections: list[Section]) -> int:
    return DOS_BYTES + 4 + 20 + OPTIONAL_BYTES + SECTION_HEADER_BYTES * len(sections)


def _headers_size(sections: list[Section]) -> int:
    headers = DOS_BYTES + 4 + 20 + OPTIONAL_BYTES + SECTION_HEADER_BYTES * len(sections)
    return align_up(headers, FILE_ALIGN)


class Builder:
    """Lays out bytes inside sections and records symbol RVAs once placed.

    Usage: append chunks to sections, call `place()`, then patch.
    """

    def __init__(self, sections: list[Section]):
        self.sections = sections
        self.chunks: dict[str, tuple[Section, int]] = {}

    def add(self, section: Section, name: str, data: bytes, align: int = 1) -> int:
        pad = align_up(len(section.data), align) - len(section.data)
        section.data += bytes(pad)
        offset = len(section.data)
        section.data += data
        self.chunks[name] = (section, offset)
        return offset

    def rva(self, name: str) -> int:
        section, offset = self.chunks[name]
        assert section.rva, "place() first"
        return section.rva + offset

    def patch(self, name: str, at: int, fmt: str, value: int) -> None:
        section, offset = self.chunks[name]
        struct.pack_into(fmt, section.data, offset + at, value)


def import_tables(imports: dict[str, list[str]]) -> tuple[bytes, dict, callable]:
    """Builds IAT, descriptors, ILT, hint/name and DLL names as one blob.

    Returns (blob, offsets, fixup) where `fixup(blob_rva)` returns the final
    blob with RVAs filled in, and offsets maps "iat", "descriptors",
    ("slot", dll, func) to offsets within the blob.
    """
    dlls = list(imports.items())
    offsets: dict = {}
    blob = bytearray()
    # IAT first, 8-byte aligned, one zero-terminated list per DLL.
    offsets["iat"] = 0
    for dll, funcs in dlls:
        offsets[("iat_of", dll)] = len(blob)
        for func in funcs:
            offsets[("slot", dll, func)] = len(blob)
            blob += bytes(8)
        blob += bytes(8)
    offsets["iat_size"] = len(blob)
    offsets["descriptors"] = len(blob)
    blob += bytes(20 * (len(dlls) + 1))
    offsets["descriptors_size"] = 20 * (len(dlls) + 1)
    for dll, funcs in dlls:
        while len(blob) % 8:
            blob += b"\0"
        offsets[("ilt_of", dll)] = len(blob)
        blob += bytes(8 * (len(funcs) + 1))
    for dll, funcs in dlls:
        for func in funcs:
            while len(blob) % 2:
                blob += b"\0"
            offsets[("hint", dll, func)] = len(blob)
            blob += struct.pack("<H", 0) + func.encode("ascii") + b"\0"
    for dll, _ in dlls:
        offsets[("name", dll)] = len(blob)
        blob += dll.encode("ascii") + b"\0"

    def fixup(base: int) -> bytes:
        final = bytearray(blob)
        for i, (dll, funcs) in enumerate(dlls):
            d = offsets["descriptors"] + 20 * i
            struct.pack_into(
                "<IIIII",
                final,
                d,
                base + offsets[("ilt_of", dll)],
                0,
                0,
                base + offsets[("name", dll)],
                base + offsets[("iat_of", dll)],
            )
            for j, func in enumerate(funcs):
                hint = base + offsets[("hint", dll, func)]
                struct.pack_into("<Q", final, offsets[("ilt_of", dll)] + 8 * j, hint)
                struct.pack_into("<Q", final, offsets[("iat_of", dll)] + 8 * j, hint)
        return bytes(final)

    return bytes(blob), offsets, fixup


def base_relocations(places: list[int]) -> bytes:
    """IMAGE_REL_BASED_DIR64 entries for each absolute 8-byte field RVA."""
    out = bytearray()
    pages: dict[int, list[int]] = {}
    for rva in sorted(places):
        pages.setdefault(rva & ~0xFFF, []).append(rva & 0xFFF)
    for page, entries in sorted(pages.items()):
        words = [(10 << 12) | e for e in entries]
        if len(words) % 2:
            words.append(0)  # IMAGE_REL_BASED_ABSOLUTE pads the block to 4 bytes
        out += struct.pack("<II", page, 8 + 2 * len(words))
        out += struct.pack(f"<{len(words)}H", *words)
    return bytes(out)
