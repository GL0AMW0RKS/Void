; Win64 adapters for the Void register convention. The PE entry resolves
; imports once, before any worker starts. Only referenced thunks are called.
extern foreign_types, function_return_type
section .data
win_crt_name db "msvcrt.dll",0
win_load_name db "atomic_load",0
win_store_name db "atomic_store",0
win_add_name db "atomic_add",0
win_cas_name db "atomic_cas",0
win_entry_name db "win_worker_address",0
win_apply_name db "win_apply",0
win_root_name db "vos_root",0
win_ctl_name db "vos_ctl",0
section .bss
win_slots resq 512
win_threads resb 1
section .text

; Fragments copied into the PE. R15 holds the current allocator control
; block only for threaded programs. Windows preserves R15 across API calls.
win_set_ctl: mov r15,rax
win_get_ctl: mov rax,r15
win_ret:     ret
win_load:    mov rax,[rcx]
             ret
win_store:   mov rax,rdx
             xchg [rcx],rax
             ret
win_add:     mov rax,rdx
             lock xadd [rcx],rax
             ret
win_cas:     mov rax,rdx
             lock cmpxchg [rcx],r8
             sete al
             movzx eax,al
             ret
win_apply:   mov r11,rcx
             mov rcx,rdx
             jmp [r11+8]
win_entry:
    lea rax,[rel .worker]
    ret
.worker:
    push rbp
    mov rbp,rsp
    push rbx
    push rdi
    push rsi
    push r12
    push r13
    push r14
    push r15
    sub rsp,200
    ; Win64 also requires preserving the low halves of XMM6..15.
%assign wreg 6
%rep 10
    movdqu [rsp+32+16*(wreg-6)],xmm%+wreg
%assign wreg wreg+1
%endrep
    mov r15,rcx
    lea rax,[r15+256]
    mov [r15+8],rax
    add rax,262144
    mov [r15+24],rax
    mov r11,[r15+168]
    mov rcx,[r15+176]
    call [r11+8]
    mov [r15+184],rax
%assign wreg 6
%rep 10
    movdqu xmm%+wreg,[rsp+32+16*(wreg-6)]
%assign wreg wreg+1
%endrep
    add rsp,200
    pop r15
    pop r14
    pop r13
    pop r12
    pop rsi
    pop rdi
    pop rbx
    xor eax,eax
    leave
    ret
win_entry_end:
win_save_handle: mov r12,rax
win_move_handle: mov rcx,r12
win_save_crt: mov r13,rax
win_move_crt: mov rcx,r13
win_slot_store: mov [rcx],rax
win_slot_end:
win_frame:
    push rbp
    mov rbp,rsp
    and rsp,-16
    sub rsp,96
win_frame_end:
win_mirror:
    movq xmm0,rcx
    movq xmm1,rdx
    movq xmm2,r8
    movq xmm3,r9
    mov rax,[rax]
    test rax,rax
    jnz win_found
    mov ecx,127
win_missing:
    times 12 db 0
win_found:
    call rax
win_called:
    movq rax,xmm0
win_fp_done:
    leave
    ret
win_end:

%macro win_match 2
    mov rdi,r12
    lea rsi,[%1]
    call strcmp
    test eax,eax
    jz %2
%endmacro

win_init_externals:
    mov byte [win_threads],0
    cmp qword [external_count],0
    je .done
    push rbx
    push r12
    push r13
    lea rdi,[kernel32_dll_name]
    call append_rodata_string
    mov rdi,rax
    call emit_mov_rcx_imm64_patch
    mov edi,IMPORT_LOADLIBRARYA
    call emit_call_import
    surface_fragment win_save_handle,win_move_handle
    lea rdi,[win_crt_name]
    call append_rodata_string
    mov rdi,rax
    call emit_mov_rcx_imm64_patch
    mov edi,IMPORT_LOADLIBRARYA
    call emit_call_import
    surface_fragment win_save_crt,win_move_crt
    xor ebx,ebx
.loop:
    cmp rbx,[current_function_count]
    jae .ready
    cmp byte [function_external+rbx],0
    je .next
    mov r12,rbx
    shl r12,6
    add r12,function_name_storage
    win_match win_entry_name,.thread
    win_match win_apply_name,.next
    win_match win_ctl_name,.thread
    win_match win_root_name,.next
    win_match win_add_name,.next
    win_match win_load_name,.next
    win_match win_store_name,.next
    win_match win_cas_name,.next
    mov rdi,r12
    call append_rodata_string
    mov r13,rax
    surface_fragment win_move_handle,win_save_crt
    mov rdi,r13
    call emit_mov_rdx_imm64_patch
    mov edi,IMPORT_GETPROCADDRESS
    call emit_call_import
    call emit_test_rax_rax
    call emit_jnz_placeholder
    push rax
    surface_fragment win_move_crt,win_slot_store
    mov rdi,r13
    call emit_mov_rdx_imm64_patch
    mov edi,IMPORT_GETPROCADDRESS
    call emit_call_import
    call get_current_offset
    mov rsi,rax
    pop rdi
    call patch_rel32_at_offset
    call get_rodata_offset
    mov [win_slots+rbx*8],rax
    add qword [rodata_buffer_ptr],8
    mov rdi,rax
    call emit_mov_rcx_imm64_patch
    surface_fragment win_slot_store,win_slot_end
    jmp .next
.thread:
    mov byte [win_threads],1
.next:
    inc rbx
    jmp .loop
.ready:
    cmp byte [win_threads],0
    je .pop
    mov rdi,[t23_ctl_off]
    call emit_mov_rax_imm64_patch
    surface_fragment win_set_ctl,win_get_ctl
.pop:
    pop r13
    pop r12
    pop rbx
.done:
    ret

; RBX = external function index. Copy extra arguments to an aligned
; Win64 frame even if an outer expression has spilled temporary values.
win_emit_external:
    push r12
    push r13
    mov r12,rbx
    shl r12,6
    add r12,function_name_storage
    win_match win_load_name,.load
    win_match win_store_name,.store
    win_match win_add_name,.add
    win_match win_cas_name,.cas
    win_match win_ctl_name,.ctl
    win_match win_root_name,.root
    win_match win_entry_name,.worker
    win_match win_apply_name,.apply
    surface_fragment win_frame,win_frame_end
    mov r12d,4
    mov rax,[current_param_counts_ptr]
    mov r13,[rax+rbx*8]
.copy:
    cmp r12,r13
    jae .call
    lea rdi,[r12*8+16]
    call emit_mov_rax_from_rbp_disp32
    lea rdi,[r12*8]
    call emit_mov_rsp_disp32_from_rax
    inc r12
    jmp .copy
.call:
    mov rdi,[win_slots+rbx*8]
    call emit_mov_rax_imm64_patch
    surface_fragment win_mirror,win_missing
    mov edi,IMPORT_EXITPROCESS
    call emit_call_import
    surface_fragment win_found,win_called
    mov rax,[function_return_type+rbx*8]
    cmp eax,4
    jne .integer
    surface_fragment win_called,win_fp_done
    jmp .return
.integer:
    call emit_width
.return:
    surface_fragment win_fp_done,win_end
    jmp .done
.load:
    surface_fragment win_load,win_store
    jmp .done
.store:
    surface_fragment win_store,win_add
    jmp .done
.add:
    surface_fragment win_add,win_cas
    jmp .done
.cas:
    surface_fragment win_cas,win_apply
    jmp .done
.apply:
    surface_fragment win_apply,win_entry
    jmp .done
.ctl:
    surface_fragment win_get_ctl,win_load
    jmp .done
.root:
    mov rdi,[t23_ctl_off]
    call emit_mov_rax_imm64_patch
    surface_fragment win_ret,win_load
    jmp .done
.worker:
    surface_fragment win_entry,win_entry_end
.done:
    pop r13
    pop r12
    ret
%unmacro win_match 2
