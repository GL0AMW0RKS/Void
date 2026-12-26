; Private VIR2 transport. The native compiler is the only producer.
bits 64
default rel
%ifidn __OUTPUT_FORMAT__,macho64
%define READ 0x2000003
%define WRITE 0x2000004
%define EXIT 0x2000001
%else
%define READ 0
%define WRITE 1
%define EXIT 60
%endif
section .bss
buffer: resb 2097152
outbuf: resb 4194304
outpos: resq 1
tables: resq 21
sizes: resq 21
state: resq 1048576
virend: resq 1
vircur: resq 1
seencnt: resq 1
matched: resb 512
seenexp: resb 65536
section .text
extern translate
extern expr
global lowerexpr
lowerexpr: jmp expr
global lower_from_memory
global main, die, atword, atbyte, extent, show, lookup, remember, doublebits, mainname
main:
    cmp edi,2
    jb die
    sub edi,2
    mov [state+6400],rdi
    lea rax,[rsi+16]
    mov [state+6408],rax
    mov rax,[rsi+8]
    movzx eax,byte [rax]
    mov [state],rax
    mov rax,[rsi+8]
    cmp byte [rax+1],'0'
    sete al
    movzx eax,al
    mov [state+30013*8],rax
    lea rsi,[buffer]
    mov edx,2097152
.read:
    xor edi,edi
    mov eax,READ
    push rdx
    syscall
    pop rdx
%ifidn __OUTPUT_FORMAT__,macho64
    jc die
%endif
    test rax,rax
    js die
    jz .loaded
    add rsi,rax
    sub rdx,rax
    jnz .read
    jmp die
.loaded:
    cmp byte [state],'p'
    jne .vir
    lea rax,[buffer]
    mov [tables],rax
    sub rsi,rax
    mov [sizes],rsi
    jmp .run
.vir:
    mov [virend],rsi
    lea rax,[buffer]
    mov [vircur],rax
    call parsevir
    mov rax,[state]
    cmp rax,65
    jb .single
    cmp rax,90
    jbe .run
.single:
    mov rax,[vircur]
    cmp rax,[virend]
    jne die
.run:
    sub rsp,8
    call translate
    add rsp,8
    lea rsi,[outbuf]
    mov rdx,[outpos]
.write:
    test rdx,rdx
    jz .done
    mov edi,1
    mov eax,WRITE
    push rdx
    syscall
    pop rdx
%ifidn __OUTPUT_FORMAT__,macho64
    jc die
%endif
    test rax,rax
    jle die
    add rsi,rax
    sub rdx,rax
    jmp .write
.done:
    xor eax,eax
    ret
; rdi=checked VIR buffer, rsi=length, rdx=target mode. Same transport, no file or process.
lower_from_memory:
    mov rax,rdx
    shr rax,8
    cmp al,'0'
    sete al
    movzx eax,al
    mov [state+30013*8],rax
    and edx,255
    mov [state],rdx
    mov rcx,rsi
    mov rsi,rdi
    lea rdi,[buffer]
    rep movsb
    mov rsi,rdi
    jmp main.loaded

die:
    mov edi,2
    mov eax,EXIT
    syscall
    ud2
lookup:
    cmp rdi,1048576
    jae die
    lea rax,[state]
    mov rax,[rax+rdi*8]
    ret
remember:
    cmp rdi,1048576
    jae die
    lea rax,[state]
    mov [rax+rdi*8],rsi
    ret
extent:
    cmp rdi,21
    jae die
    lea rax,[sizes]
    mov rax,[rax+rdi*8]
    ret
atword:
    call extent
    shr rax,3
    cmp rsi,rax
    jae die
    lea rax,[tables]
    mov rax,[rax+rdi*8]
    mov rax,[rax+rsi*8]
    ret
atbyte:
    call extent
    cmp rsi,rax
    jae die
    lea rax,[tables]
    mov rax,[rax+rdi*8]
    movzx eax,byte [rax+rsi]
    ret
mainname:
    shl rdi,6
    cmp rdi,[sizes]
    jae die
    add rdi,[tables]
    xor eax,eax
    cmp dword [rdi],'main'
    jne .ret
    cmp byte [rdi+4],0
    sete al
.ret:
    ret
doublebits:
    cmp rsi,18
    ja die
    mov eax,1
.pow:
    test rsi,rsi
    jz .finish
    imul rax,10
    dec rsi
    jmp .pow
.finish:
    cvtsi2sd xmm0,rdi
    cvtsi2sd xmm1,rax
    divsd xmm0,xmm1
    movq rax,xmm0
    ret
; show(format,a,b,c). ~ emits a signed decimal, ^ a function name,
; | a C string pointer. All text is buffered until validation succeeds.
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
    jae die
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
    cmp al,'^'
    je .name
    cmp al,'|'
    je .string
    stosb
    jmp .next
.name:
    mov rdx,[r8]
    mov rax,[sizes]
    shr rax,6
    cmp rdx,rax
    jae die
    shl rdx,6
    add rdx,[tables]
    jmp .str
.string:
    mov rdx,[r8]
.str:
    add r8,8
.strloop:
    cmp rdi,r9
    jae die
    mov al,[rdx]
    inc rdx
    test al,al
    jz .next
    stosb
    jmp .strloop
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

section .text
parsevir:
    mov rdi,[vircur]
    mov rsi,[virend]
    lea rax,[rdi+12]
    cmp rax,rsi
    ja die
    cmp dword [rdi],'VIR2'
    jne die
    mov rax,[rdi+4]
    mov [state+8],rax
    add rdi,12
    lea r8,[tables]
    lea r9,[sizes]
    xor ecx,ecx
.next:
    lea rax,[rdi+8]
    cmp rax,rsi
    ja die
    mov rdx,[rdi]
    cmp rdx,2097152
    ja die
    mov [r8+rcx*8],rax
    mov [r9+rcx*8],rdx
    lea rdi,[rax+rdx]
    inc ecx
    cmp ecx,21
    jb .next
    cmp rdi,rsi
    ja die
    mov [vircur],rdi
    ret

global nextvir, rewindvir, noteexport, checkexports
rewindvir:
    lea rax,[buffer]
    mov [vircur],rax
    call parsevir
    mov eax,1
    ret
nextvir:
    mov rax,[vircur]
    cmp rax,[virend]
    je .done
    call parsevir
    mov eax,1
    ret
.done:
    xor eax,eax
    ret

noteexport:
    shl rdi,6
    cmp rdi,[sizes]
    jae die
    add rdi,[tables]
    cmp byte [rdi+63],0
    jne die
    movzx eax,byte [rdi]
    or eax,32
    sub eax,'a'
    cmp eax,25
    ja die
    mov ecx,1
.ident:
    movzx eax,byte [rdi+rcx]
    test eax,eax
    jz .unique
    cmp eax,'_'
    je .okch
    mov edx,eax
    sub edx,'0'
    cmp edx,9
    jbe .okch
    or eax,32
    sub eax,'a'
    cmp eax,25
    ja die
.okch:
    inc ecx
    cmp ecx,64
    jb .ident
    jmp die
.unique:
    mov r8,[seencnt]
    lea r9,[seenexp]
    xor ecx,ecx
.chk:
    cmp rcx,r8
    jae .store
    mov rdx,rcx
    shl rdx,6
    lea rsi,[r9+rdx]
    xor eax,eax
.cmp:
    mov r10b,[rdi+rax]
    cmp r10b,[rsi+rax]
    jne .nextseen
    test r10b,r10b
    jz die
    inc eax
    jmp .cmp
.nextseen:
    inc rcx
    jmp .chk
.store:
    cmp r8,512
    jae die
    mov rdx,r8
    shl rdx,6
    lea rsi,[r9+rdx]
    xor eax,eax
.cpy:
    mov r10b,[rdi+rax]
    mov [rsi+rax],r10b
    inc eax
    cmp eax,64
    jb .cpy
    inc r8
    mov [seencnt],r8
    xor eax,eax
    ret

checkexports:
    mov rcx,[state+6400]
    cmp rcx,512
    ja die
    test rcx,rcx
    jz .ok
    lea rdx,[matched]
.chk:
    cmp byte [rdx+rcx-1],0
    je die
    loop .chk
.ok:
    xor eax,eax
    ret

global selected
selected:
    shl rdi,6
    cmp rdi,[sizes]
    jae die
    add rdi,[tables]
    mov rcx,[state+6400]
    cmp rcx,512
    ja die
    mov rdx,[state+6408]
    test rcx,rcx
    jz .yes
    xor r9d,r9d
    lea r10,[matched]
.next:
    mov rsi,[rdx+rcx*8-8]
    xor eax,eax
.loop:
    mov r8b,[rdi+rax]
    cmp r8b,[rsi+rax]
    jne .skip
    test r8b,r8b
    jnz .cont
    mov byte [r10+rcx-1],1
    mov r9d,1
    jmp .skip
.cont:
    inc eax
    jmp .loop
.skip:
    loop .next
    mov eax,r9d
    ret
.yes:
    mov eax,1
    ret

global literal, fixedargs
literal:
    movzx eax,byte [rdi+rsi]
    ret
fixedargs:
    shl rdi,6
    cmp rdi,[sizes]
    jae die
    add rdi,[tables]
    mov rcx,[state+6400]
    mov rdx,[state+6408]
    test rcx,rcx
    jz .none
.next:
    mov rsi,[rdx+rcx*8-8]
    xor eax,eax
.match:
    mov r8b,[rdi+rax]
    test r8b,r8b
    jz .end
    cmp r8b,[rsi+rax]
    jne .skip
    inc eax
    jmp .match
.end:
    cmp byte [rsi+rax],'='
    jne .skip
    lea rsi,[rsi+rax+1]
    xor eax,eax
.num:
    movzx r8d,byte [rsi]
    test r8d,r8d
    jz .ret
    sub r8d,48
    cmp r8d,9
    ja die
    imul eax,10
    add eax,r8d
    cmp eax,12
    ja die
    inc rsi
    jmp .num
.skip:
    loop .next
.none:
    xor eax,eax
.ret:
    ret

; Names of the runtime's existing leaf memory routines. The IR only inlines
; the access operations in the runtime translation unit (vrt_alloc marker).
global lin_primitive
lin_primitive:
    shl rdi,6
    add rdi,[tables]
    mov rax,[rdi]
    mov rdx,0x007465675f736f76 ; vos_get
    cmp rax,rdx
    je .get
    mov rdx,0x64726f775f736f76 ; vos_word
    cmp rax,rdx
    jne .store
    cmp byte [rdi+8],0
    jne .none
    mov eax,2
    ret
.store:
    mov rdx,0x726f74735f736f76 ; vos_stor
    cmp rax,rdx
    jne .put
    cmp word [rdi+8],0x0065
    jne .none
    mov eax,3
    ret
.put:
    mov rdx,0x007475705f736f76 ; vos_put
    cmp rax,rdx
    jne .marker
    mov eax,4
    ret
.marker:
    mov rdx,0x6f6c6c615f747276 ; vrt_allo
    cmp rax,rdx
    jne .none
    cmp word [rdi+8],0x0063
    jne .none
    mov eax,5
    ret
.get:
    mov eax,1
    ret
.none:
    xor eax,eax
    ret
