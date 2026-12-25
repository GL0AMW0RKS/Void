; x86-64 bootstrap I/O for the standalone .vstate adapter.
; stdin -> validated output buffer -> stdout. argv[1] selects a/s/h.
bits 64
default rel
%ifidn __OUTPUT_FORMAT__,macho64
%define SYS_READ 0x2000003
%define SYS_WRITE 0x2000004
%define SYS_EXIT 0x2000001
%else
%define SYS_READ 0
%define SYS_WRITE 1
%define SYS_EXIT 60
%endif
section .data
prefix: incbin "compiler/state/arm64/state_frontend_prefix.S.in"
db 0
suffix: incbin "compiler/state/arm64/state_frontend_suffix.S.in"
db 0
section .bss
source: resb 65537
outbuf: resb 4194304
alignb 8
cells: resq 1024
objmode: resq 1
irmode: resq 1
outpos: resq 1
record_count: resq 1
record_regs: resq 1
record_blocks: resq 1
records: resb 4096*32
irheader: resb 32
section .text
global main,raw,cell,savecell,patternbyte,emitbyte,failplan,literal,show,object_mode,ir_mode,ir_record,ir_finish,ir_unsupported
extern compile_state_source, a64_expr, vsi_expr
global a64_nested_expr, vsi_nested_expr
a64_nested_expr: jmp a64_expr
vsi_nested_expr: jmp vsi_expr
main:
    cmp edi,1
    je .start
    cmp edi,2
    jne failplan
    mov rax,[rsi+8]
    cmp word [rax],'ir'
    jne .object
    cmp byte [rax+2],0
    je .ir
    cmp byte [rax+2],'-'
    jne failplan
    add rax,3
    mov qword [irmode],1
    jmp .object
.ir:
    mov qword [irmode],1
    jmp .start
.object:
    cmp dword [rax],'obje'
    jne failplan
    cmp word [rax+4],'ct'
    jne failplan
    cmp byte [rax+6],0
    jne failplan
    mov qword [objmode],1
.start:
    lea rsi,[source]
    mov edx,65536
.read:
    xor edi,edi
    mov eax,SYS_READ
    push rdx
    syscall
    pop rdx
%ifdef VOID_DARWIN
    jc failplan
%endif
    test rax,rax
    js failplan
    jz .ready
    mov rdi,rsi
    mov rcx,rax
    push rax
    xor eax,eax
    repne scasb
    pop rax
    je failplan
    add rsi,rax
    sub rdx,rax
    jnz .read
    jmp failplan
.ready:
    sub rsp,8
    call compile_state_source
    add rsp,8
    cmp qword [irmode],0
    je .text_output
    mov rax,0x3152493436495356
    mov [irheader],rax
    mov rax,[record_count]
    mov [irheader+8],rax
    mov rax,[record_regs]
    mov [irheader+16],rax
    mov rax,[record_blocks]
    mov [irheader+24],rax
    lea rsi,[irheader]
    mov edx,32
    call write_ir
    lea rsi,[records]
    mov rdx,[record_count]
    shl rdx,5
    call write_ir
.text_output:
    lea rsi,[outbuf]
    mov rdx,[outpos]
.write:
    mov edi,1
    mov eax,SYS_WRITE
    push rdx
    syscall
    pop rdx
%ifdef VOID_DARWIN
    jc failplan
%endif
    test rax,rax
    jle failplan
    add rsi,rax
    sub rdx,rax
    jnz .write
    xor eax,eax
    ret
write_ir:
    mov edi,3
    mov eax,SYS_WRITE
    push rdx
    syscall
    pop rdx
%ifdef VOID_DARWIN
    jc failplan
%endif
    test rax,rax
    jle failplan
    cmp rax,rdx
    ja failplan
    add rsi,rax
    sub rdx,rax
    jnz write_ir
    ret
ir_unsupported:
    mov edi,77
    jmp exit_plan
failplan:
    mov edi,2
exit_plan:
    mov eax,SYS_EXIT
    push rdx
    syscall
    pop rdx
    ud2
raw:
    cmp rdi,65536
    ja failplan
    lea rax,[source]
    movzx eax,byte [rax+rdi]
    ret
cell:
    cmp rdi,1024
    jae failplan
    lea rax,[cells]
    mov rax,[rax+rdi*8]
    ret
savecell:
    cmp rdi,1024
    jae failplan
    lea rax,[cells]
    mov [rax+rdi*8],rsi
    ret
object_mode:
    mov rax,[objmode]
    ret
ir_mode:
    mov rax,[irmode]
    ret
ir_record:
    mov rax,[record_count]
    cmp rax,4096
    jae ir_unsupported
    shl rax,5
    lea r9,[records]
    mov [r9+rax],edi
    mov [r9+rax+4],esi
    mov [r9+rax+8],rdx
    mov [r9+rax+16],rcx
    mov [r9+rax+24],r8
    inc qword [record_count]
    xor eax,eax
    ret
ir_finish:
    cmp rdi,6
    jb failplan
    cmp rdi,64
    ja ir_unsupported
    cmp rsi,256
    ja ir_unsupported
    mov [record_regs],rdi
    mov [record_blocks],rsi
    ; Entry contains 7 fixed records plus zero definitions v6..v63.
    ; Retain only the proven high-water register range, compacting the
    ; body forward before writing the serialized header. No label or
    ; register IDs change.
    mov rax,[record_count]
    cmp rax,65
    jb failplan
    mov rcx,64
    sub rcx,rdi
    jz .done
    sub [record_count],rcx
    sub rax,65
    shl rax,2
    mov rcx,rax
    inc rdi
    shl rdi,5
    lea rax,[records]
    add rdi,rax
    lea rsi,[rax+65*32]
    cld
    rep movsq
.done:
    xor eax,eax
    ret
patternbyte:
    lea rax,[prefix]
    test rdi,rdi
    jz .ready
    lea rax,[suffix]
.ready:
    movzx eax,byte [rax+rsi]
    ret
emitbyte:
    mov rcx,[outpos]
    cmp rcx,4194304
    jae failplan
    lea rax,[outbuf]
    mov [rax+rcx],dil
    inc qword [outpos]
    ret
literal:
    movzx eax,byte [rdi+rsi]
    ret
show:
    push rcx
    push rdx
    push rsi
    mov r8,rsp
    mov rsi,rdi
    lea rdi,[outbuf]
    lea r9,[rdi+4194304-128]
    add rdi,[outpos]
.next:
    cmp rdi,r9
    jae failplan
    lodsb
    test al,al
    jz .end
    cmp al,'%'
    jne .notchar
    mov al,[r8]
    add r8,8
    stosb
    jmp .next
.notchar:
    cmp al,'~'
    je .num
    stosb
    jmp .next
.num:
    mov rax,[r8]
    add r8,8
    test rax,rax
    jns .digits
    mov byte [rdi],'-'
    inc rdi
    neg rax
.digits:
    mov r10d,10
    xor ecx,ecx
.loop:
    xor edx,edx
    div r10
    add dl,48
    push rdx
    inc ecx
    test rax,rax
    jnz .loop
.pop:
    pop rax
    stosb
    loop .pop
    jmp .next
.end:
    add rsp,24
    lea rax,[outbuf]
    sub rdi,rax
    mov [outpos],rdi
    ret
%ifidn __OUTPUT_FORMAT__,elf64
section .note.GNU-stack noalloc noexec nowrite progbits
%endif
