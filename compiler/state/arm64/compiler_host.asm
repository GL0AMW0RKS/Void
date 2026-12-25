; Build-time IR-to-AArch64 host driver (x86-64 SysV).
; Input: eight-byte magic VSI64IR1, u64 count, u64 registers, u64 blocks,
; then count 32-byte SI records, little-endian, no trailing bytes.
; stdout: raw ARM64 function; fd 3: pairs u64 offset, u64 external symbol ID.
; Nonzero exit on invalid/unsupported input or missing fd 3 for external calls.
BITS 64
default rel
section .text
%include "compiler/state/ir/builder.inc"
%include "compiler/state/ir/liveness.inc"
%include "compiler/state/ir/optimizer.inc"
%include "compiler/state/arm64/emitter.inc"
%include "compiler/state/arm64/operands.inc"
%include "compiler/state/arm64/register_alloc.inc"
%include "compiler/state/arm64/allocated_select.inc"
%ifidn __OUTPUT_FORMAT__,macho64
global _main
extern _read,_write
%define READ _read
%define WRITE _write
_main:
%else
global main
extern read,write
%define READ read
%define WRITE write
main:
%endif
    sub rsp,8
    lea rsi,[header]
    mov edx,32
    call read_exact
    test eax,eax
    jnz .bad
    mov rax,0x3152493436495356 ; bytes VSI64IR1
    cmp [rel header],rax
    jne .bad
    mov rax,[rel header+8]
    cmp rax,4096
    ja .bad
    cmp rax,2
    jb .bad
    mov [rel ctx+SI_COUNT],rax
    mov rax,[rel header+16]
    cmp rax,64
    ja .bad
    mov [rel ctx+SI_REGS],rax
    mov rax,[rel header+24]
    cmp rax,SI_MAX_BLOCKS
    ja .bad
    test rax,rax
    jz .bad
    mov [rel ctx+SI_BLOCKS],rax
    lea rsi,[records]
    mov rdx,[rel ctx+SI_COUNT]
    shl rdx,5
    call read_exact
    test eax,eax
    jnz .bad
    xor edi,edi
    lea rsi,[header]
    mov edx,1
    call READ
    test rax,rax
    jnz .bad
    ; Validate entire original IR through selector before optimization.
    call generate
    test eax,eax
    jnz .bad
    lea rdi,[ctx]
    lea rsi,[optwork]
    mov edx,SI_OPT_MAX_WORKSPACE
    call si_optimize
    test eax,eax
    jnz .output ; extension opcodes currently use verified original emission
    mov qword [rel emitter+AE_LEN],0
    mov qword [rel emitter+AE_LCOUNT],0
    mov qword [rel emitter+AE_FCOUNT],0
    call generate
    test eax,eax
    jnz .bad
.output:
    call export_fixups
    test eax,eax
    jnz .bad
    lea rsi,[code]
    mov rdx,[rel emitter+AE_LEN]
    call write_exact
    test eax,eax
    jnz .bad
    xor eax,eax
    jmp .exit
.bad:
    mov eax,1
.exit:
    add rsp,8
    ret
generate:
    sub rsp,8
    lea rdi,[ctx]
    lea rsi,[emitter]
    lea rdx,[workspace]
    mov ecx,320+SI_OPT_MAX_WORKSPACE
    call si_compile_allocated_cfg
    add rsp,8
    ret
; Export only symbolic CALL26 relocations, after final optimized emission.
export_fixups:
    push r12
    push r13
    push r14
    xor r12d,r12d
    lea r13,[fixups]
.loop:
    cmp r12,[rel emitter+AE_FCOUNT]
    jae .done
    cmp dword [r13+16],AE_EXTERNAL_CALL
    jne .next
    mov rsi,r13
    mov edx,16
    call write_fixup
    test eax,eax
    jnz .exit
.next:
    inc r12
    add r13,AE_FIX_SIZE
    jmp .loop
.done:
    xor eax,eax
.exit:
    pop r14
    pop r13
    pop r12
    ret
; X86-64 SysV wrapper for exact-size libc reads/writes.
%macro EXACT_IO 3
%1:
    push r12
    push r13
    push r14
    mov r12,rsi
    mov r13,rdx
.loop:
    test r13,r13
    jz .success
    mov edi,%2
    mov rsi,r12
    mov rdx,r13
    call %3
    test rax,rax
    jle .fail
    cmp rax,r13
    ja .fail
    add r12,rax
    sub r13,rax
    jmp .loop
.success:
    xor eax,eax
    jmp .done
.fail:
    mov eax,-1
.done:
    pop r14
    pop r13
    pop r12
    ret
%endmacro
EXACT_IO read_exact,0,READ
EXACT_IO write_exact,1,WRITE
EXACT_IO write_fixup,3,WRITE
section .data
align 8
ctx: dq records,4096,0,0,0
emitter: dq code,262144,0,labels,SI_MAX_BLOCKS,0,fixups,8192,0
section .bss
align 8
header: resb 32
records: resb 4096*SI_RECORD
workspace: resb 320+SI_OPT_MAX_WORKSPACE
optwork: resb SI_OPT_MAX_WORKSPACE
code: resb 262144
labels: resq SI_MAX_BLOCKS
fixups: resb 8192*AE_FIX_SIZE
%ifidn __OUTPUT_FORMAT__,elf64
section .note.GNU-stack noalloc noexec nowrite progbits
%endif
