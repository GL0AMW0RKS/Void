; Machine-code envelope. Only kernel32 IO/exit is used by the state payload.
%include "compiler/state/native_layout.inc"
extern ns_has_long, ns_blob, ns_length, ns_meta, ns_marker, ns_body, ns_group_bytes
global generated_zero_tail
section .bss
generated_zero_tail resq 1
section .text
; Split a u32 into decimal triplets. Each table entry contains its leading
; spelling and length, plus its three-digit zero-padded spelling and LF.
%macro ns_split_triplet 1
    mov edx,eax
    imul rax,r8
    shr rax,NS_DEC_SHIFT                   ; floor(n/1000) for every u32
    imul esi,eax,1000
    sub edx,esi
    mov %1,[r9+rdx*8+4]
%endmacro
%macro ns_leading_triplet 0
    mov edx,[r9+rax*8]
    mov [rdi],edx
    shr edx,24
    add rdi,rdx
%endmacro
; r13 points to this table of near jumps. The terminal dump reserves
; enough space for a full row and keeps its cursor in rdi across fields.
%macro ns_decimal 2
%%start:
    jmp near %%checked
%%flush:
    jmp near %2
%%table:
    lea r9,[rel %1]
    ret
%%reserved:
%if %%flush-%%start != NS_LINE_FLUSH || %%table-%%start != NS_LINE_TABLE || %%reserved-%%start != NS_LINE_RESERVED
    %error State output entry offsets disagree with the dump emitter
%endif
    ns_format_triplets 0
%%checked:
    lea rdi,[r15+rbp+NS_BYTES+8]
    lea r9,[rel %1]
    ns_format_triplets 1
    mov rbp,rdi
    sub rbp,r15
    sub ebp,NS_BYTES+8
    cmp ebp,65520
    jae %2
    ret
%endmacro
%macro ns_format_triplets 1
    cmp eax,1000
    jae %%split
    ns_leading_triplet
    mov byte [rdi],10
    inc rdi
    jmp %%commit
%%split:
    mov r8d,NS_DEC_MUL
    ns_split_triplet r10d
    cmp eax,1000
    jae %%second
    ns_leading_triplet
    jmp %%last
%%second:
    ns_split_triplet r11d
    cmp eax,1000
    jae %%third
    ns_leading_triplet
    jmp %%middle
%%third:
    ns_split_triplet esi
    ns_leading_triplet
    mov [rdi],esi
    add rdi,3
%%middle:
    mov [rdi],r11d
    add rdi,3
%%last:
    mov [rdi],r10d
    add rdi,4
%%commit:
%if %1 == 0
    ret
%endif
%endmacro
%macro ns_decimal_tables 1
%1:
%assign n 0
%rep 1000
%if n < 10
    db '0'+n,0,0,1
%elif n < 100
    db '0'+n/10,'0'+n % 10,0,2
%else
    db '0'+n/100,'0'+(n/10) % 10,'0'+n % 10,3
%endif
    db '0'+n/100,'0'+(n/10) % 10,'0'+n % 10,10
%assign n n+1
%endrep
%undef n
%ifndef VOID_DISABLE_PREFIX_TABLE
    times NS_PREFIX_BYTES db 0
%endif
%endmacro

; Build packed prefixes from the existing triplets while compiling.
; rsi is the address of the first triplet in the output image.
%ifndef VOID_DISABLE_PREFIX_TABLE
ns_build_prefix:
    lea rdi,[rsi+8000]
    xor ecx,ecx
.short:
    mov eax,[rsi+rcx*8]
    stosd
    shr eax,24
    stosb
    inc ecx
    cmp ecx,1000
    jb .short
    mov edx,'1'
.thousands:
    xor ecx,ecx
.next:
    mov eax,[rsi+rcx*8+4]
    shl eax,8
    or eax,edx
    stosd
    mov al,4
    stosb
    lea rax,[rsi+8000+NS_PREFIX_BYTES]
    cmp rdi,rax
    jae .done
    inc ecx
    cmp ecx,1000
    jb .next
    inc edx
    jmp .thousands
.done:
    ret
%endif
ns_envelope:
    lea r15,[rel $+7]              ; disp32 patched to loader-zeroed arena
    lea r13,[rel ns_out]
    lea r12,[rel ns_exit_error]
    xor ebp,ebp                    ; buffered output length across calls
    mov dword [r15+NS_EXIT_STATUS],0
ns_body_call:
    call $+5
    call ns_flush
    mov ecx,[r15+NS_EXIT_STATUS]
    jmp ns_exit
ns_exit_error:
    mov ecx,1
ns_exit:
    and rsp,-16
    sub rsp,32
    mov rax,strict qword 0         ; Win64 exit slot (patched below)
ns_exit_call:
    call [rax]
ns_out:
    ns_decimal ns_triplets,ns_flush
ns_flush:
    test ebp,ebp
    je ns_flush_done
    mov [r15+NS_BYTES],ebp
    push rbp
    mov rbp,rsp
    and rsp,-16
    sub rsp,64
    mov ecx,-11
    mov rax,strict qword 0
ns_get_handle:
    call [rax]
    mov rcx,rax
    lea rdx,[r15+NS_BYTES+8]
    mov r8d,[r15+NS_BYTES]
    lea r9,[rsp+48]
    mov qword [rsp+32],0
    mov rax,strict qword 0
ns_write_file:
    call [rax]
    test eax,eax
    jz ns_exit_error
    mov eax,[rsp+48]
    cmp eax,[r15+NS_BYTES]
    jne ns_exit_error
    leave
    xor ebp,ebp
ns_flush_done: ret
    ns_decimal_tables ns_triplets
ns_envelope_end:

generate_state_image:
    push rbx
    push r12
    call init_codegen
    mov rax,[ns_group_bytes]
    add rax,NS_BYTES+8+65536+4096
    mov [generated_zero_tail],rax
    lea rdi,[ns_envelope]
    mov rsi,ns_envelope_end-ns_envelope
%ifndef VOID_DISABLE_PREFIX_TABLE
    cmp byte [ns_has_long],0
    jne .copy
    sub esi,NS_PREFIX_BYTES
.copy:
%endif
    call write_template
%ifndef VOID_DISABLE_PREFIX_TABLE
    cmp byte [ns_has_long],0
    je .ready
    lea rsi,[code_buffer+ns_triplets-ns_envelope]
    call ns_build_prefix
.ready:
%endif
    ; Bind the three OS imports through the regular Void IAT writer.
    mov rdi,ns_exit_call-ns_envelope-8
    mov esi,IMPORT_EXITPROCESS
    call store_import_patch
    mov rdi,ns_get_handle-ns_envelope-8
    mov esi,IMPORT_GETSTDHANDLE
    call store_import_patch
    mov rdi,ns_write_file-ns_envelope-8
    mov esi,IMPORT_WRITEFILE
    call store_import_patch
    lea rdi,[ns_meta]
    mov esi,NS_RATES+4*NS_FIELDS
    call write_template
    call get_current_offset
    add rax,[ns_body]
    mov rsi,rax
    mov edi,ns_body_call+1-ns_envelope
    call patch_rel32_at_offset
    lea rdi,[ns_blob]
    mov rsi,[ns_length]
    call write_template
    call get_current_offset
    mov [code_end_offset],rax
    call write_import_block
    call patch_import_references
    call get_current_offset
    mov r12,rax
    lea rsi,[rax+4095]
    and rsi,-4096
    mov edi,3
    call patch_rel32_at_offset
    mov rdx,r12
    lea rax,[code_buffer]
    pop r12
    pop rbx
    ret
