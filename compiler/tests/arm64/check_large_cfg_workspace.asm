BITS 64
default rel
section .text
%include "compiler/state/ir/optimizer.inc"
%include "compiler/state/arm64/emitter.inc"
%include "compiler/state/arm64/operands.inc"
%include "compiler/state/arm64/register_alloc.inc"
%include "compiler/state/arm64/allocated_select.inc"
%include "compiler/tests/arm64/nasm_oracle.inc"
%define BLOCKS 65
%define BIG_LIVE (BLOCKS*SL_STRIDE)
%define BIG_SELECT (320+BIG_LIVE)
TEST_ENTRY
    ; Historical 3072-byte minimum no longer sufficient for block 65.
    mov qword [scratch],0x1234
    lea rdi,[ctx]
    lea rsi,[scratch]
    mov edx,3072
    call si_liveness
    CHECK eax,-1
    CHECK qword [scratch],0x1234
    lea rdi,[ctx]
    lea rsi,[scratch]
    mov edx,BIG_LIVE
    call si_liveness
    CHECK eax,0
    CHECK qword [scratch+SL_OUT],1
    CHECK qword [scratch+SL_SUCC],2 ; successor block 1 encoded +1
    CHECK dword [scratch+63*SL_STRIDE+SL_SUCC],65 ; true successor 64
    CHECK dword [scratch+63*SL_STRIDE+SL_SUCC+4],64 ; false successor 63
    CHECK qword [scratch+64*SL_STRIDE+SL_SUCC],0
    CHECK qword [scratch+64*SL_STRIDE+SL_IN],1
    ; Optimizer fixed old small workspace is also safely rejected.
    lea rdi,[ctx]
    lea rsi,[scratch]
    mov edx,3072
    call si_optimize
    CHECK eax,-1
    CHECK qword [ctx+SI_COUNT],(records_end-records)/SI_RECORD
    lea rdi,[ctx]
    lea rsi,[scratch]
    mov edx,BIG_LIVE
    call si_optimize
    CHECK eax,0
    ; Selector reserves exactly 320 plus dynamic liveness bytes.
    mov qword [workspace],0x5678
    lea rdi,[ctx]
    lea rsi,[emitter]
    lea rdx,[workspace]
    mov ecx,3392
    call si_compile_allocated_cfg
    CHECK eax,-1
    CHECK qword [workspace],0x5678
    CHECK qword [emitter+AE_LEN],0
    lea rdi,[ctx]
    lea rsi,[emitter]
    lea rdx,[workspace]
    mov ecx,BIG_SELECT
    call si_compile_allocated_cfg
    CHECK eax,0
    CHECK qword [emitter+AE_LCOUNT],BLOCKS
    CHECK_NE qword [emitter+AE_LEN],0
    TEST_DONE success
section .data
align 8
ctx: dq records,(records_end-records)/SI_RECORD,(records_end-records)/SI_RECORD,1,BLOCKS
emitter: dq code,8192,0,labels,BLOCKS,0,fixes,128,0
%macro REC 5
    dd %1,%2
    dq %3,%4,%5
%endmacro
records:
    REC SI_BLOCK,0,0,0,0
    REC SI_CONST,0,5,0,0
    REC SI_JUMP,0,1,0,0
%assign i 1
%rep 62
    REC SI_BLOCK,0,i,0,0
    REC SI_JUMP,0,i+1,0,0
%assign i i+1
%endrep
    REC SI_BLOCK,0,63,0,0
    REC SI_BRANCH,0,0,64,63
    REC SI_BLOCK,0,64,0,0
    REC SI_RETURN,0,0,0,0
records_end:
success: db "PASS: 65-block successor pairs, live-out, precise scratch capacity and failure atomicity",0
section .bss
align 8
scratch: resb BIG_LIVE
workspace: resb BIG_SELECT
code: resb 8192
labels: resq BLOCKS
fixes: resb 128*AE_FIX_SIZE
TEST_STACK_NOTE
