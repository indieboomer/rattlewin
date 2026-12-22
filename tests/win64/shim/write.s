# The Win64 stand-in for Rattle's `write` system call routine, and a harness that checks
# its contract on Windows. The routine's bytes are what runtime/src/win64.rt emits.
#
# Contract: that of a call under the SysV ABI, which is how Rattle's code generators call it.
#   in:  edi = file (u32, upper half may be dirty), rsi = bytes, rdx = size; rsp any alignment
#   out: rax = bytes written, or -errno (-EBADF for files other than 1 and 2, -EIO when
#        Windows fails). rbx, rbp and r12-r15 are kept; every other register may change.
#   It writes at most 0x7FFFF000 bytes, as Linux does; callers loop on short writes.
#   Windows keeps rbx, rbp, rdi, rsi and r12-r15 across its calls, so nothing needs saving: the
#   size waits in rdi and the bytes in rsi.
#
# Build (build container): tests/win64/shim/build.sh

    .intel_syntax noprefix
    .text

    .globl rattle_write
    .def rattle_write; .scl 2; .type 32; .endef
    .seh_proc rattle_write
    .p2align 4
rattle_write:
    push rbp
    .seh_pushreg rbp
    mov rbp, rsp
    .seh_setframe rbp, 0
    .seh_endprologue
    and rsp, -16
    sub rsp, 48                         # 0..31 shadow space, 32 fifth argument, 40 bytes written
    mov ecx, -11                        # STD_OUTPUT_HANDLE
    cmp edi, 1
    je 1f
    mov ecx, -12                        # STD_ERROR_HANDLE
    cmp edi, 2
    jne 4f
1:  mov rdi, rdx
    call [rip + __imp_GetStdHandle]
    lea rcx, [rax + 1]
    cmp rcx, 1
    jbe 5f                              # NULL or INVALID_HANDLE_VALUE
    mov rcx, rax
    mov rdx, rsi
    mov r8d, 0x7FFFF000
    cmp rdi, r8
    cmovb r8, rdi
    lea r9, [rsp + 40]
    and qword ptr [rsp + 32], 0
    call [rip + __imp_WriteFile]
    test eax, eax
    jz 5f
    mov eax, [rsp + 40]
    jmp 6f
4:  push -9                             # EBADF
    pop rax
    jmp 6f
5:  push -5                             # EIO
    pop rax
6:  lea rsp, [rbp]
    pop rbp
    ret
    .seh_endproc
    .globl rattle_write_end
rattle_write_end:

# ---- Harness. Exits 0 if every check passes, else the number of the first failed check.

    .section .rdata, "dr"
message:
    .ascii "Rattle Win64\r\n"

    .text
    .macro sentinels
    mov rbx, 0x1111111111111111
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

    # Fails with `code` unless `reg` holds `value`.
    .macro expect reg, value, code
    mov rcx, \value
    cmp \reg, rcx
    mov ecx, \code
    jne fail
    .endm

    .macro expect_xmm xreg, value, code
    movq rax, \xreg
    mov rcx, \value
    cmp rax, rcx
    mov ecx, \code
    jne fail
    .endm

    .macro preserved base, size, saved_rsp
    expect rbx, 0x1111111111111111, \base + 1
    expect r12, 0xCCCCCCCCCCCCCCCC, \base + 5
    expect r13, 0xDDDDDDDDDDDDDDDD, \base + 6
    expect r14, 0xEEEEEEEEEEEEEEEE, \base + 7
    expect r15, 0xFFFFFFFFFFFFFFF0, \base + 8
    expect rbp, 0x5555555555555555, \base + 9
    .endm

    .globl start
start:
    # The entry is reached with rsp = 8 mod 16.

    # 1: stdout, "Rattle", rsp = 0 mod 16 at the call (so 8 mod 16 inside).
    sub rsp, 8
    sentinels
    mov edi, 1
    lea rsi, [rip + message]
    mov edx, 6
    call rattle_write
    mov r11, rax
    expect r11, 6, 20
    preserved 20, 6

    # 2: stdout, " Win64\r\n", rsp = 8 mod 16 at the call, upper half of rdi dirty.
    add rsp, 8
    sentinels
    mov rdi, 0xFFFFFFFF00000001
    lea rsi, [rip + message + 6]
    mov edx, 8
    call rattle_write
    mov r11, rax
    expect r11, 8, 40
    preserved 40, 8

    # 3: stderr, nothing to write.
    sub rsp, 8
    sentinels
    mov edi, 2
    lea rsi, [rip + message]
    xor edx, edx
    call rattle_write
    mov r11, rax
    expect r11, 0, 60
    preserved 60, 0

    # 4: a file Windows has no standard handle for.
    sentinels
    mov edi, 7
    mov edx, 3
    call rattle_write
    mov r11, rax
    expect r11, -9, 80
    preserved 80, 3

    xor ecx, ecx
fail:
    and rsp, -16
    sub rsp, 32
    call [rip + __imp_ExitProcess]
    int3
