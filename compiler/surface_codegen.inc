; x86-64 executable fragments. The dynamic array header counts argv[0].
; Keep both the array and the cursor on the target stack over RT_ARG.
section .text
args_size:
    push rax
    lea rcx,[rax*8+8]
args_init:
    pop rcx
    mov [rax],rcx
    push rax
    push byte 0
args_test:
    mov rcx,[rsp]
    mov rdx,[rsp+8]
    cmp rcx,[rdx]
args_get:
    mov rcx,[rsp]
    mov rdx,[rsp+8]
    mov [rdx+rcx*8+8],rax
    inc qword [rsp]
args_next:
    pop rcx
    pop rax
args_done:
copy_begin:
    push rax
    push byte 0
copy_length:
    push qword [rax]
copy_length_done:
    xor ecx,ecx
.scan:
    cmp byte [rax+rcx],0
    je .end
    inc rcx
    jmp .scan
.end:
    push rcx
copy_end:
%macro surface_fragment 2
    lea rdi,[%1]
    mov esi,%2-%1
    call write_template
%endmacro
emit_args_array:
    push r12
    push r13
    mov edi,RT_ARGC
    call emit_call_runtime
    surface_fragment args_size,args_init
    call t23_emit_scoped_alloc
    surface_fragment args_init,args_test
    call get_current_offset
    mov r12,rax
    surface_fragment args_test,args_get
    call emit_jge_placeholder
    mov r13,rax
    mov edi,RT_ARG
    call emit_call_runtime
    surface_fragment args_get,args_next
    call emit_jmp_placeholder
    mov rdi,rax
    mov rsi,r12
    call patch_rel32_at_offset
    call get_current_offset
    mov rdi,r13
    mov rsi,rax
    call patch_rel32_at_offset
    surface_fragment args_next,args_done
    pop r13
    pop r12
    mov eax,1
    ret
