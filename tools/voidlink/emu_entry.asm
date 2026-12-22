; Emulator entry for voidlink: builds a fake command line and calls the tool.
BITS 64
%define VOIDLINK_EMU 1
%define PLATFORM_WINDOWS 1
DEFAULT REL

global _start
extern voidlink_main

section .data
    fake_cmdline db "voidlink /in.obj,/in2.obj /out.exe", 0

section .text
_start:
    cld
    lea rcx, [rel fake_cmdline]
    call voidlink_main
    mov rax, 60
    xor rdi, rdi
    syscall
