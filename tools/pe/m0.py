"""M0: loader tests that call ExitProcess without any Rattle code.

These images isolate PE headers, imports, the IAT, unwind data, base
relocations and stack alignment from the compiler. They do NOT count as
compiling Rattle.

    python tools/pe/m0.py OUTDIR

writes:
    m0-exit0.exe, m0-exit42.exe, m0-exit255.exe   two sections, .text + .rdata
    m0-merged42.exe                               one RX section holding everything
    m0-reloc.exe                                  absolute pointer + .reloc; exits
                                                  42 if relocated correctly at a
                                                  non-preferred base, 2 if loaded at
                                                  the preferred base, 1 if the
                                                  pointer is wrong
"""

from __future__ import annotations

import os
import struct
import sys

sys.path.insert(0, os.path.dirname(__file__))
import pewrite as pe  # noqa: E402


def unwind_alloc_small(prolog_size: int, frame: int) -> bytes:
    """UNWIND_INFO v1 for a single `sub rsp, frame` ending at `prolog_size`."""
    assert 8 <= frame <= 128 and frame % 8 == 0
    code = bytes([prolog_size, 2 | (((frame - 8) // 8) << 4)])  # UWOP_ALLOC_SMALL
    info = bytes([1, prolog_size, 1, 0]) + code
    return info + bytes(2)  # the code array is padded to an even count


def build(code_template, *, merged: bool, reloc_target: bool = False,
          stack: tuple[int, int] = (0x10_0000, 0x1000), overlap: bool = False,
          exact_tail: bool = False) -> bytes:
    """`code_template(rvas) -> bytes` gets a dict of RVAs once they are known."""
    text = pe.Section(".text", pe.CODE | pe.EXECUTE | pe.READ, bytearray())
    if merged:
        rdata = text
        sections = [text]
    else:
        rdata = pe.Section(".rdata", pe.INITIALIZED | pe.READ, bytearray())
        sections = [text, rdata]

    if overlap:
        # The section maps the file from offset 0, so its first bytes are the headers.
        assert merged
        text.data += bytes(pe._headers_size_exact([text]))
    b = pe.Builder(sections)
    probe = code_template(None)
    b.add(text, "code", probe, align=16)

    blob, offs, fixup = pe.import_tables({"KERNEL32.dll": ["ExitProcess"]})
    b.add(rdata, "imports", blob, align=8)
    b.add(rdata, "unwind", unwind_alloc_small(4, 40), align=4)
    b.add(rdata, "pdata", bytes(12), align=4)
    if reloc_target:
        b.add(rdata, "target", b"\x2a", align=8)
        b.add(rdata, "pointer", bytes(8), align=8)
        reloc = pe.Section(".reloc", pe.INITIALIZED | pe.READ | pe.DISCARDABLE, bytearray())
        if not merged:
            sections.append(reloc)
    pe.place(sections)
    if overlap:
        text.file_offset = 0

    if reloc_target:
        # The block needs only the pointer's RVA, which is now known.
        relocs = pe.base_relocations([b.rva("pointer")])
        target_section = reloc if not merged else rdata
        if merged:
            raise SystemExit("reloc test uses the split layout")
        b.add(target_section, "relocs", relocs, align=4)
        pe.place(sections)  # sizes changed only in the last section

    rvas = {
        "code": b.rva("code"),
        "slot": b.rva("imports") + offs[("slot", "KERNEL32.dll", "ExitProcess")],
    }
    if reloc_target:
        rvas["target"] = b.rva("target")
        rvas["pointer"] = b.rva("pointer")
        b.patch("pointer", 0, "<Q", pe.IMAGE_BASE + rvas["target"])
    code = code_template(rvas)
    assert len(code) == len(probe)
    section, offset = b.chunks["code"]
    section.data[offset : offset + len(code)] = code

    imports_rva = b.rva("imports")
    section, offset = b.chunks["imports"]
    section.data[offset : offset + len(blob)] = fixup(imports_rva)
    b.patch("pdata", 0, "<I", rvas["code"])
    b.patch("pdata", 4, "<I", rvas["code"] + len(code))
    b.patch("pdata", 8, "<I", b.rva("unwind"))

    dirs = {
        pe.DIR_IMPORT: (imports_rva + offs["descriptors"], offs["descriptors_size"]),
        pe.DIR_IAT: (imports_rva, offs["iat_size"]),
        pe.DIR_EXCEPTION: (b.rva("pdata"), 12),
    }
    if reloc_target:
        dirs[pe.DIR_BASERELOC] = (b.rva("relocs"), len(relocs))
    image = pe.Image(sections, entry_rva=rvas["code"], directories=dirs,
                     stack_reserve=stack[0], stack_commit=stack[1], overlap_headers=overlap,
                     exact_tail=exact_tail)
    return pe.write(image)


def rip(rvas, at_end: int, target: str) -> bytes:
    """disp32 for an instruction whose end is `at_end` bytes into the code."""
    if rvas is None:
        return bytes(4)
    return struct.pack("<i", rvas[target] - (rvas["code"] + at_end))


def exit_with(code: int):
    def template(rvas):
        # The entry is reached with RSP = 8 mod 16, so 40 bytes realign it and
        # leave 32 bytes of shadow space for ExitProcess.
        return (
            b"\x48\x83\xec\x28"  # sub rsp, 40
            + b"\xb9" + struct.pack("<I", code)  # mov ecx, code
            + b"\xff\x15" + rip(rvas, 15, "slot")  # call [rip+IAT]
            + b"\xcc"  # int3
        )

    return template


def reloc_probe(rvas):
    pref = 0 if rvas is None else pe.IMAGE_BASE + rvas["target"]
    code = (
        b"\x48\x83\xec\x28"  # 0  sub rsp, 40
        + b"\x48\x8d\x15" + rip(rvas, 11, "target")  # 4  lea rdx, [rip+target]
        + b"\x48\x8b\x05" + rip(rvas, 18, "pointer")  # 11 mov rax, [rip+pointer]
        + b"\x48\x39\xd0"  # 18 cmp rax, rdx
        + b"\x75\x16"  # 21 jne fail (45)
        + b"\x48\xb9" + struct.pack("<Q", pref)  # 23 mov rcx, preferred address
        + b"\x48\x39\xca"  # 33 cmp rdx, rcx
        + b"\x74\x0e"  # 36 je same (52)
        + b"\xb9\x2a\x00\x00\x00"  # 38 mov ecx, 42
        + b"\xeb\x0c"  # 43 jmp exit (57)
        + b"\xb9\x01\x00\x00\x00"  # 45 fail: mov ecx, 1
        + b"\xeb\x05"  # 50 jmp exit (57)
        + b"\xb9\x02\x00\x00\x00"  # 52 same: mov ecx, 2
        + b"\xff\x15" + rip(rvas, 63, "slot")  # 57 exit: call [rip+IAT]
        + b"\xcc"  # 63 int3
    )
    assert len(code) == 64
    return code


def stack_probe(kind: str):
    """Exits with a measurement of the main thread's stack, read from the TEB.

    committed: (StackBase - StackLimit) / 64 KiB, after writing to the lowest committed byte.
    guard:     (StackLimit - DeallocationStack) / 4 KiB, the pages below the committed ones.
    """
    def template(rvas):
        code = (
            b"\x48\x83\xec\x28"  # sub rsp, 40
            + b"\x65\x48\x8b\x04\x25\x10\x00\x00\x00"  # mov rax, gs:[0x10] StackLimit
            + b"\x65\x48\x8b\x0c\x25\x08\x00\x00\x00"  # mov rcx, gs:[0x08] StackBase
            + b"\x65\x48\x8b\x14\x25\x78\x14\x00\x00"  # mov rdx, gs:[0x1478] DeallocationStack
        )
        if kind == "committed":
            code += (
                b"\xc6\x00\x01"  # mov byte [rax], 1
                + b"\x48\x29\xc1"  # sub rcx, rax
                + b"\x48\xc1\xe9\x10"  # shr rcx, 16
            )
        else:
            code += (
                b"\x48\x89\xc1"  # mov rcx, rax
                + b"\x48\x29\xd1"  # sub rcx, rdx
                + b"\x48\xc1\xe9\x0c"  # shr rcx, 12
            )
        end = len(code) + 6
        return code + b"\xff\x15" + rip(rvas, end, "slot") + b"\xcc"

    return template


def main() -> None:
    out = sys.argv[1] if len(sys.argv) > 1 else "build/m0"
    os.makedirs(out, exist_ok=True)
    images = {
        "m0-exit0.exe": build(exit_with(0), merged=False),
        "m0-exit42.exe": build(exit_with(42), merged=False),
        "m0-exit255.exe": build(exit_with(255), merged=False),
        "m0-merged42.exe": build(exit_with(42), merged=True),
        # Both deviate from the PE format; see WIN64_STATUS.md. Windows refuses the first to run
        # its code (raw data at offset 0 reads as none) and loads the second.
        "m0-overlap42.exe": build(exit_with(42), merged=True, overlap=True),
        "m0-short42.exe": build(exit_with(42), merged=True, exact_tail=True),
        "m0-reloc.exe": build(reloc_probe, merged=False, reloc_target=True),
        # 8 MiB reserved: with the default 4 KiB commit, then with all of it committed.
        "m0-stack-lazy.exe": build(stack_probe("committed"), merged=False, stack=(0x80_0000, 0x1000)),
        "m0-stack-full.exe": build(stack_probe("committed"), merged=False, stack=(0x80_0000, 0x80_0000)),
        "m0-guard-lazy.exe": build(stack_probe("guard"), merged=False, stack=(0x80_0000, 0x1000)),
        "m0-guard-full.exe": build(stack_probe("guard"), merged=False, stack=(0x80_0000, 0x80_0000)),
    }
    for name, data in images.items():
        with open(os.path.join(out, name), "wb") as f:
            f.write(data)
        print(f"{name}: {len(data)} bytes")


if __name__ == "__main__":
    main()
