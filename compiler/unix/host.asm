; NASM is the bootstrap assembler. The executable headers, compiler and OS
; entry points are repository code. nasm -f bin [-DVOID_DARWIN=1] this-file
bits 64
default rel
%define BASE 0x40000000
%define VOID_UNIX_HOST 1
%define PLATFORM_WINDOWS 0
org BASE
%imacro extern 1-*
%endmacro
%imacro global 1-*
%endmacro
section .text align=4096
%ifdef VOID_DARWIN
    dd 0xfeedfacf,0x01000007,3,2,9,commands_end-commands,0x85,0
commands:
    dd 0x19,72
    db '__PAGEZERO',0,0,0,0,0,0
    dq 0,BASE,0,0
    dd 0,0,0,0
    dd 0x19,152
    db '__TEXT',0,0,0,0,0,0,0,0,0,0
    dq BASE,data_begin-BASE,0,data_begin-BASE
    dd 5,5,1,0
    db '__text',0,0,0,0,0,0,0,0,0,0
    db '__TEXT',0,0,0,0,0,0,0,0,0,0
    dq BASE+4096,data_begin-BASE-4096
    dd 4096,4,0,0,0x80000400,0,0,0
    dd 0x19,72
    db '__DATA',0,0,0,0,0,0,0,0,0,0
    dq data_begin,0x1000000,data_begin-BASE,data_end-data_begin
    dd 3,3,0,0
    dd 0x19,72
    db '__LINKEDIT',0,0,0,0,0,0
    dq data_begin+0x1000000,4096,data_end-BASE,16
    dd 1,1,0,0
    dd 0xe,32,12
    db '/usr/lib/dyld',0
    times 6 db 0
    dd 0xc,56,24,0,0x10000,0x10000
    db '/usr/lib/libSystem.B.dylib',0
    times 5 db 0
    dd 0x80000028,24
    dq _start-BASE,0
    dd 0x32,24,1,0xb0000,0xb0000,0
    dd 0x80000022,48
    times 10 dd 0
commands_end:
%else
    db 0x7f,'ELF',2,1,1,0
    times 8 db 0
    dw 2,62
    dd 1
    dq linux_start,64,0
    dd 0
    dw 64,56,3,0,0,0
    dd 1,5
    dq 0,BASE,BASE,data_begin-BASE,data_begin-BASE,4096
    dd 1,6
    dq data_begin-BASE,data_begin,data_begin,data_end-data_begin,0x1000000,4096
    dd 0x6474e551,6
    dq 0,0,0,0,0,16
%endif
    times 4096-($-$$) db 0
linux_start:
    mov rdi,[rsp]
    lea rsi,[rsp+8]
    jmp _start
section .data align=4096
data_begin:
%include "compiler/main.asm"
%include "compiler/parser.asm"
%include "compiler/codegen.asm"
%include "compiler/pe.asm"
section .data
align 4096
data_end:
    times 16 db 0
section .bss align=4096
