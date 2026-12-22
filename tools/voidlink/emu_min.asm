; Minimal driver: one call to write_stdout, then exit. Used to pin the tool's
; register/stack discipline independently of the rest of voidlink.
BITS 64
%define VOIDLINK_EMU 1
%define PLATFORM_WINDOWS 1
DEFAULT REL

global _start
extern voidlink_write_stdout

section .data
    test_bytes db "ABC", 0

section .text
_start:
    cld
    lea rsi, [rel test_bytes]
    mov rdx, 3
    call voidlink_write_stdout
    mov r10d, 2                     ; ExitProcess slot
    xor ecx, ecx
    int3
    mov rax, 60
    xor rdi, rdi
    syscall
