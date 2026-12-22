; Emulator entry for multi-object voidlink (multilink.asm).
BITS 64
%define VOIDLINK_EMU 1
%define PLATFORM_WINDOWS 1
DEFAULT REL

global _start
global ml_cmdline
extern multilink_main

section .data
    ml_cmdline:
        db "multilink /o0.obj,/o1.obj,/o2.obj,/o3.obj /out.exe", 0
        times 256 - ($ - ml_cmdline) db 0

section .text
_start:
    cld
    lea rcx, [rel ml_cmdline]
    call multilink_main
    xor ecx, ecx
    extern ExitProcess
    call ExitProcess
