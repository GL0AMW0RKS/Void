BITS 64
default rel
section .text
%include "compiler/state/ir/builder.inc"
%include "compiler/state/arm64/emitter.inc"
%include "compiler/state/arm64/operands.inc"
%include "compiler/state/arm64/instruction_select.inc"
%include "compiler/tests/arm64/nasm_oracle.inc"
%macro COMPILE 0
    lea rdi,[ir]
    lea rsi,[emitter]
    lea rdx,[scratch]
    mov ecx,4
    call si_compile_leaf
%endmacro
TEST_ENTRY
    COMPILE
    CHECK eax,0
    CHECK dword [code],0xd10083ff
    lea rdx,[code]
    mov rax,[emitter+AE_LEN]
    CHECK dword [rdx+rax-4],0xd65f03c0
    CHECK dword [code+4],0xd280054b
    CHECK dword [code+20],0xf90003eb
    CHECK dword [code+52],0x8b0a012b
    CHECK dword [code+68],0xcb0a012b
    CHECK dword [rdx+rax-12],0xf9400fe0
    mov qword [emitter+AE_LEN],0
    mov qword [records+SI_RECORD+8],99
    COMPILE
    CHECK eax,0
    CHECK dword [code+4],0xd2800c6b
    mov qword [emitter+AE_LEN],0
    mov qword [records+3*SI_RECORD+8],3
    COMPILE
    CHECK_NE eax,0
    CHECK qword [emitter+AE_LEN],0
    mov qword [records+3*SI_RECORD+8],0
    mov qword [emitter+AE_CAP],4
    COMPILE
    CHECK_NE eax,0
    CHECK qword [emitter+AE_LEN],0
    TEST_DONE success
section .data
align 8
ir: dq records,6,6,4,1
emitter: dq code,512,0,0,0,0,0,0,0
%macro REC 5
dd %1,%2
dq %3,%4,%5
%endmacro
records:
REC SI_BLOCK,0,0,0,0
REC SI_CONST,0,42,0,0
REC SI_CONST,1,17,0,0
REC SI_ADD,2,0,1,0
REC SI_SUB,3,2,1,0
REC SI_RETURN,0,3,0,0
success: db "PASS: dynamic leaf instruction selection and stack homes (NASM oracle)",0
section .bss
align 8
code: resd 128
scratch: resb 4
TEST_STACK_NOTE
