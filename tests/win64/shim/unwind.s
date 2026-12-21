# Checks the UNWIND_INFO that the PE linker gives every Rattle function that opens its frame
# the Win64 way:
#
#   lea rsp, [rsp - 8]    48 8d 64 24 f8     ALLOC_SMALL 8         at 5
#   mov [rsp], rbp        48 89 2c 24        SAVE_NONVOL rbp, 0    at 9
#   mov rbp, rsp          48 89 e5           SET_FPREG rbp, 0      at 12
#
# `start` has an exception handler and calls `middle`, a Rattle frame, which calls `inner`, which
# faults. The handler exits 42 only if Windows unwound through both frames to `start` and gives
# its exact `rsp` as the establisher frame; 43 if that differs. Any other end means the unwind
# failed. CASE picks where `inner` faults: 1 in its body, 2 after the prologue's store, 3 after
# its first instruction.

    .intel_syntax noprefix

    .ifndef CASE
    CASE = 1
    .endif

    .text
    .p2align 4
    .globl start
start:
    sub rsp, 40
start_body:
    mov [rip + start_rsp], rsp
    mov rbp, 0                          # as Rattle's start leaves it
    call middle
    xor ecx, ecx                        # not reached
    call [rip + __imp_ExitProcess]
    int3
start_end:

    .p2align 4
middle:
    lea rsp, [rsp - 8]
    mov [rsp], rbp
    mov rbp, rsp
    sub rsp, 72                         # a frame of any size, as `lower_stack` leaves it
    mov rax, 0x1234567812345678
    mov [rbp - 8], rax
    call inner
    mov rsp, rbp
    mov rbp, [rsp]
    lea rsp, [rsp + 8]
    ret
middle_end:

    .p2align 4
inner:
    lea rsp, [rsp - 8]
    .if CASE == 3
    ud2
    .endif
    mov [rsp], rbp
    .if CASE == 2
    ud2
    .endif
    mov rbp, rsp
    lea rsp, [rbp - 4000]               # past here the unwinder finds the frame from rbp
    ud2
inner_end:

    .p2align 4
# EXCEPTION_DISPOSITION handler(record, establisher_frame = rdx, context, dispatcher)
handler:
    mov ecx, 42
    mov eax, 43
    cmp rdx, [rip + start_rsp]
    cmovne ecx, eax
    and rsp, -16
    sub rsp, 32
    call [rip + __imp_ExitProcess]
    int3

    .data
    .p2align 3
start_rsp:
    .quad 0

    .section .xdata, "dr"
    .p2align 2
start_unwind:
    .byte 0x09, start_body - start, 1, 0    # version 1, UNW_FLAG_EHANDLER
    .byte start_body - start, 0x42, 0, 0    # ALLOC_SMALL 40
    .long handler@IMGREL
    .long 0
frame_unwind:
    .byte 0x01, 12, 4, 0x05                 # 12-byte prologue, 4 slots, frame register rbp
    .byte 12, 0x03                          # SET_FPREG
    .byte 9, 0x54, 0, 0                     # SAVE_NONVOL rbp at [rsp + 0]
    .byte 5, 0x02                           # ALLOC_SMALL 8

    .section .pdata, "dr"
    .p2align 2
    .long start@IMGREL, start_end@IMGREL, start_unwind@IMGREL
    .long middle@IMGREL, middle_end@IMGREL, frame_unwind@IMGREL
    .long inner@IMGREL, inner_end@IMGREL, frame_unwind@IMGREL
