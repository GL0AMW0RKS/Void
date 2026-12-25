%ifndef VOID_NASM_ORACLE_INC
%define VOID_NASM_ORACLE_INC
%ifidn __OUTPUT_FORMAT__,macho64
 %define TEST_MAIN _main
 %define TEST_PUTS _puts
 %define TEST_PRINTF _printf
%else
 %define TEST_MAIN main
 %define TEST_PUTS puts
 %define TEST_PRINTF printf
%endif
extern TEST_PUTS
extern TEST_PRINTF
%macro TEST_ENTRY 0
global TEST_MAIN
TEST_MAIN:
    sub rsp,8
%endmacro
%macro CHECK 2
    cmp %1,%2
    je %%passed
    mov esi,__LINE__
    jmp .bad
%%passed:
%endmacro
%macro CHECK_NE 2
    cmp %1,%2
    jne %%passed
    mov esi,__LINE__
    jmp .bad
%%passed:
%endmacro
%macro APPEND 2
    lea rdi,[ir]
    lea rsi,[%1]
    call si_append
    CHECK rax,%2
%endmacro
%macro OPERAND 6
    lea rdi,[emitter]
    mov esi,%2
    mov edx,%3
    mov ecx,%4
    mov r8d,%5
    call %1
    CHECK eax,%6
%endmacro
%macro TEST_DONE 1
    lea rdi,[%1]
    call TEST_PUTS
    xor eax,eax
    add rsp,8
    ret
.bad:
    lea rdi,[failure_fmt]
    xor eax,eax
    call TEST_PRINTF
    mov eax,1
    add rsp,8
    ret
failure_fmt: db "FAIL (NASM oracle), line %d",10,0
%endmacro
%macro TEST_STACK_NOTE 0
%ifidn __OUTPUT_FORMAT__,elf64
section .note.GNU-stack noalloc noexec nowrite progbits
%endif
%endmacro
%endif
