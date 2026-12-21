# The Win64 stand-ins for Rattle's page routines, and a harness that checks their contract on
# Windows. The routines' bytes are what runtime/src/win64.rt emits.
#
# Contract (that of runtime/src/pages.rt, called like a function with SysV registers):
#   rattle_map_pages:   rdi = size; rax = zeroed read-write pages of at least that size, or null.
#                       A size of 0 maps one page, as Linux maps one byte.
#   rattle_unmap_pages: rdi = start, rsi = size of a whole mapping from rattle_map_pages; a size
#                       of 0 does nothing. A refusal leaks the pages, as on Linux.
#   rattle_remap_pages: always null, which the contract allows ("may give null for no reason").
#   rsp may have any alignment. Everything but rax, rcx, r11 and flags is preserved, xmm0-15 too:
#   more than the Linux routines keep, so callers can't tell.
#
# Build (build container): tests/win64/shim/build.sh

    .intel_syntax noprefix
    .text

    # The frame: 0..31 shadow space, 32..127 xmm0-5, 128..159 rdx, r8, r9, r10.
    .macro enter_windows
    push rbp
    .seh_pushreg rbp
    mov rbp, rsp
    .seh_setframe rbp, 0
    .seh_endprologue
    and rsp, -16
    sub rsp, 160
    movaps [rsp + 32], xmm0
    movaps [rsp + 48], xmm1
    movaps [rsp + 64], xmm2
    movaps [rsp + 80], xmm3
    movaps [rsp + 96], xmm4
    movaps [rsp + 112], xmm5
    mov [rsp + 128], rdx
    mov [rsp + 136], r8
    mov [rsp + 144], r9
    mov [rsp + 152], r10
    .endm

    .macro leave_windows
    movaps xmm0, [rsp + 32]
    movaps xmm1, [rsp + 48]
    movaps xmm2, [rsp + 64]
    movaps xmm3, [rsp + 80]
    movaps xmm4, [rsp + 96]
    movaps xmm5, [rsp + 112]
    mov rdx, [rsp + 128]
    mov r8, [rsp + 136]
    mov r9, [rsp + 144]
    mov r10, [rsp + 152]
    lea rsp, [rbp]
    pop rbp
    ret
    .endm

    .globl rattle_map_pages
    .def rattle_map_pages; .scl 2; .type 32; .endef
    .p2align 4
    .seh_proc rattle_map_pages
rattle_map_pages:
    enter_windows
    xor ecx, ecx                        # anywhere
    mov rdx, rdi
    test rdx, rdx
    jnz 1f
    mov edx, 1
1:  mov r8d, 0x3000                     # MEM_COMMIT | MEM_RESERVE
    mov r9d, 4                          # PAGE_READWRITE
    call [rip + __imp_VirtualAlloc]
    leave_windows
    .seh_endproc
    .globl rattle_map_pages_end
rattle_map_pages_end:

    .globl rattle_unmap_pages
    .def rattle_unmap_pages; .scl 2; .type 32; .endef
    .p2align 4
    .seh_proc rattle_unmap_pages
rattle_unmap_pages:
    enter_windows
    test rsi, rsi
    jz 1f
    mov rcx, rdi
    xor edx, edx                        # the whole region
    mov r8d, 0x8000                     # MEM_RELEASE
    call [rip + __imp_VirtualFree]
1:  leave_windows
    .seh_endproc
    .globl rattle_unmap_pages_end
rattle_unmap_pages_end:

# ---- Harness. Exits 0 if every check passes, else the number of the first failed check.

    .text
    .macro sentinels
    mov rbx, 0x1111111111111111
    mov rdx, 0x2222222222222222
    mov r8, 0x8888888888888888
    mov r9, 0x9999999999999999
    mov r10, 0xAAAAAAAAAAAAAAAA
    mov r12, 0xCCCCCCCCCCCCCCCC
    mov r13, 0xDDDDDDDDDDDDDDDD
    mov r14, 0xEEEEEEEEEEEEEEEE
    mov r15, 0xFFFFFFFFFFFFFFF0
    mov rbp, 0x5555555555555555
    movq xmm0, rbx
    movq xmm1, r8
    movq xmm2, r9
    movq xmm3, r10
    movq xmm4, r12
    movq xmm5, r13
    .endm

    .macro expect reg, value, code
    mov rcx, \value
    cmp \reg, rcx
    mov ecx, \code
    jne fail
    .endm

    .macro expect_xmm xreg, value, code
    movq r11, \xreg
    mov rcx, \value
    cmp r11, rcx
    mov ecx, \code
    jne fail
    .endm

    # rdi and rsi are the caller's to check.
    .macro preserved base
    expect rbx, 0x1111111111111111, \base + 1
    expect rdx, 0x2222222222222222, \base + 2
    expect r8, 0x8888888888888888, \base + 3
    expect r9, 0x9999999999999999, \base + 4
    expect r10, 0xAAAAAAAAAAAAAAAA, \base + 5
    expect r12, 0xCCCCCCCCCCCCCCCC, \base + 6
    expect r13, 0xDDDDDDDDDDDDDDDD, \base + 7
    expect r14, 0xEEEEEEEEEEEEEEEE, \base + 8
    expect r15, 0xFFFFFFFFFFFFFFF0, \base + 9
    expect rbp, 0x5555555555555555, \base + 10
    expect_xmm xmm0, 0x1111111111111111, \base + 11
    expect_xmm xmm1, 0x8888888888888888, \base + 12
    expect_xmm xmm2, 0x9999999999999999, \base + 13
    expect_xmm xmm3, 0xAAAAAAAAAAAAAAAA, \base + 14
    expect_xmm xmm4, 0xCCCCCCCCCCCCCCCC, \base + 15
    expect_xmm xmm5, 0xDDDDDDDDDDDDDDDD, \base + 16
    .endm

    # Fails with `code` unless VirtualQuery says the page at rdi is in `state`.
    .macro page_state state, code
    mov rbx, rsp                        # rbx, rdi and rsi survive the call
    and rsp, -16
    sub rsp, 80                         # 32 shadow + 48 MEMORY_BASIC_INFORMATION
    mov rcx, rdi
    lea rdx, [rsp + 32]
    mov r8d, 48
    call [rip + __imp_VirtualQuery]
    mov r11d, [rsp + 32 + 32]           # State
    mov rsp, rbx
    cmp r11d, \state
    mov ecx, \code
    jne fail
    .endm

    .globl start
start:
    # The entry is reached with rsp = 8 mod 16. What must survive a check is kept in rdi or rsi.

    # 1: map 100000 bytes, rsp = 0 mod 16 at the call.
    sub rsp, 8
    sentinels
    mov edi, 100000
    call rattle_map_pages
    expect rdi, 100000, 20
    preserved 20
    test rax, rax
    mov ecx, 37
    jz fail
    test eax, 0xFFF
    mov ecx, 38
    jnz fail
    mov rdi, rax
    # zeroed and writable, first and last byte
    cmp qword ptr [rdi], 0
    mov ecx, 39
    jne fail
    cmp byte ptr [rdi + 99999], 0
    mov ecx, 39
    jne fail
    mov byte ptr [rdi + 99999], 7
    mov qword ptr [rdi], 7
    page_state 0x1000, 40               # MEM_COMMIT

    # 2: unmap it, rsp = 8 mod 16 at the call.
    add rsp, 8
    sentinels
    mov esi, 100000
    call rattle_unmap_pages
    preserved 40
    expect rsi, 100000, 57
    page_state 0x10000, 58              # MEM_FREE

    # 3: map 0 bytes gives a page.
    sentinels
    xor edi, edi
    call rattle_map_pages
    preserved 60
    test rax, rax
    mov ecx, 77
    jz fail
    mov rdi, rax
    mov qword ptr [rdi + 4088], 1

    # 4: unmapping 0 bytes does nothing.
    sentinels
    xor esi, esi
    call rattle_unmap_pages
    preserved 80
    page_state 0x1000, 97

    # 5: a size no one can map gives null.
    sentinels
    mov rdi, 0x4000000000000000
    call rattle_map_pages
    preserved 100
    test rax, rax
    mov ecx, 117
    jnz fail

    xor ecx, ecx
fail:
    and rsp, -16
    sub rsp, 32
    call [rip + __imp_ExitProcess]
    int3
