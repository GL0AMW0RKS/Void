; Bootstrap the Windows compiler using NASM alone. Absolute labels fit in 32 bits
; at the fixed image base required by the existing x64 compiler sources.
bits 64
default rel
%define PLATFORM_WINDOWS 1
%define BASE 0x40000000
org BASE
%imacro extern 1-*
%endmacro
%imacro global 1-*
%endmacro

section .text align=4096
    dw 0x5a4d
    times 60-($-$$) db 0
    dd pe-$$
pe: dd 0x4550
    dw 0x8664,1
    dd 0,0,0
    dw optional_end-optional,0x23
optional:
    dw 0x20b
    db 0,0
    dd raw_end-BASE-4096,0,0,_start-BASE,4096
    dq BASE
    dd 4096,512
    dw 6,0,0,0,6,0
    dd 0,virtual_end-BASE,4096,0
    dw 3,0
    dq 0x100000,0x4000,0x100000,0x2000
    dd 0,16
    dq 0
    dd imports-BASE,40
    times 14 dq 0
optional_end:
    db '.void',0,0,0
    dd virtual_end-BASE-4096,4096,raw_end-BASE-4096,4096,0,0
    dw 0,0
    dd 0xe0000060
    times 4096-($-$$) db 0
%include "compiler/main.asm"
%include "compiler/parser.asm"
%include "compiler/codegen.asm"
%include "compiler/pe.asm"

section .text
%macro kernel_stub 1
%1:
    ; Internal compiler helpers use their own calling convention. Realign and
    ; provide Windows home space before entering the operating system.
    push rbp
    mov rbp,rsp
    and rsp,-16
    sub rsp,64
%ifidni %1,CreateFileA
    mov rax,[rbp+64]
    mov [rsp+48],rax
    mov rax,[rbp+56]
    mov [rsp+40],rax
%endif
%ifidni %1,CreateFileA
    mov rax,[rbp+48]
    mov [rsp+32],rax
%elifidni %1,ReadFile
    mov rax,[rbp+48]
    mov [rsp+32],rax
%elifidni %1,WriteFile
    mov rax,[rbp+48]
    mov [rsp+32],rax
%endif
    call [rel iat_%1]
    leave
    ret
%endmacro
%macro api_entries 1
    %1 CreateFileA
    %1 ReadFile
    %1 WriteFile
    %1 GetFileSize
    %1 CloseHandle
    %1 GetCommandLineA
    %1 GetStdHandle
    %1 ExitProcess
%endmacro
api_entries kernel_stub
section .data align=4096
align 8
imports: dd ilt-BASE,0,0,kernel_dll-BASE,iat-BASE
    times 5 dd 0
%macro lookup 1
    dq name_%1-BASE
%endmacro
ilt:
    api_entries lookup
    dq 0
%macro address 1
iat_%1: dq name_%1-BASE
%endmacro
iat:
    api_entries address
    dq 0
kernel_dll: db 'kernel32.dll',0
%macro hint 1
align 2
name_%1: dw 0
    %defstr %%name %1
    db %%name,0
%endmacro
api_entries hint
align 512
raw_end:
section .bss align=4096
alignb 4096
virtual_end:
