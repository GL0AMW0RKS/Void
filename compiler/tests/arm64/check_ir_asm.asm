BITS 64
default rel
section .text
%include "compiler/state/ir/builder.inc"
%include "compiler/state/arm64/emitter.inc"
%include "compiler/state/arm64/operands.inc"
%include "compiler/tests/arm64/nasm_oracle.inc"
TEST_ENTRY
    lea rdi,[ir]
    call si_new_reg
    CHECK rax,0
    lea rdi,[ir]
    call si_new_reg
    CHECK rax,1
    lea rdi,[ir]
    call si_new_block
    CHECK rax,0
    APPEND block,0
    APPEND constant,0
    APPEND add_invalid,-1
    CHECK qword [ir+SI_COUNT],2
    APPEND add_valid,0
    APPEND jump_invalid,-1
    APPEND ret_valid,0
    CHECK qword [records+SI_RECORD+8],42
    CHECK dword [records+2*SI_RECORD+4],1
    mov rax,[ir+SI_COUNT]
    mov [ir+SI_CAP],rax
    APPEND ret_valid,-1
    OPERAND a64_emit_addsub_imm,2,3,4095,0x91000000,0
    CHECK dword [words],0x913ffc62
    OPERAND a64_emit_mem,0,1,8,0xf9400000,0
    CHECK dword [words+4],0xf9400420
    OPERAND a64_emit_mem,0,1,7,0xf9400000,-1
    CHECK qword [emitter+AE_LEN],8
    OPERAND a64_emit_addsub_imm,2,3,4096,0x91000000,-1
    CHECK qword [emitter+AE_LEN],8
    OPERAND a64_emit_mem,0,1,32768,0xf9400000,-1
    CHECK qword [emitter+AE_LEN],8
    TEST_DONE success
section .data
align 8
ir: dq records,6,0,0,0
emitter: dq words,16,0,0,0,0,0,0,0
%macro RECORD 5
    dd %1,%2
    dq %3,%4,%5
%endmacro
block: RECORD SI_BLOCK,0,0,0,0
constant: RECORD SI_CONST,0,42,0,0
add_invalid: RECORD SI_ADD,1,0,2,0
add_valid: RECORD SI_ADD,1,0,0,0
jump_invalid: RECORD SI_JUMP,0,1,0,0
ret_valid: RECORD SI_RETURN,0,1,0,0
success: db "PASS: IR record builder and dynamic operands (NASM oracle)",0
section .bss
align 8
records: resb 6*SI_RECORD
words: resd 4
TEST_STACK_NOTE
