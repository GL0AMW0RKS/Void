%ifndef VOID_A64_ALLOCATED_SELECT_INC
%define VOID_A64_ALLOCATED_SELECT_INC
%ifndef VOID_A64_DARWIN_ABI
%define VOID_A64_DARWIN_ABI 0
%endif
%include "compiler/state/arm64/abi_layout.inc"
; Conservative definite assignment: entry definitions dominate all blocks;
; other definitions are local to their block. No entry backedges.
; Scratch requires 320 + max(64, blocks)*48 bytes (3392 for <=64,
; 12608 maximum for 256). Assignment flags, colors, spill offsets, liveness.
; 64 virtual registers, up to SI_MAX_BLOCKS blocks; X12-X15 allocated,
; X9-X11 scratch. Fixed scalar and classifier-managed by-value aggregate,
; HFA/short-vector/HVA ABI, static and dynamic promoted scalar varargs.
; Shared aggregate copy pool 2048 bytes; stack argument overflow 448 bytes.
; Calls preserve allocated caller registers, FP/LR and 16-byte aligned SP.
%macro SELECT_CHECK 0
    test eax,eax
    jnz .fail
%endmacro
%macro SELECT_WORD 1
    mov rdi,r13
    mov esi,%1
    call a64_emit_word
    SELECT_CHECK
%endmacro
%macro SELECT_LOAD 2
    mov rcx,[r15+%2]
    cmp rcx,[r12+SI_REGS]
    jae .fail
    cmp byte [r14+rcx],1
    jne .fail
    movzx edx,byte [r14+128+rcx]
    cmp edx,255
    je %%spill
    mov rdi,r13
    mov esi,%1
    mov ecx,edx
    mov edx,31
    mov r8d,0xaa000000
    call a64_emit_rrr
    SELECT_CHECK
    jmp %%done
%%spill:
    movzx ecx,word [r14+192+rcx*2]
    mov rdi,r13
    mov esi,%1
    mov edx,31
    mov r8d,0xf9400000
    call a64_emit_mem
    SELECT_CHECK
%%done:
%endmacro
si_compile_allocated_cfg:
    push rbp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp,296
    mov r12,rdi
    mov r13,rsi
    mov r14,rdx
    cmp qword [r13+AE_LEN],0
    jne .reject
    cmp qword [r13+AE_LCOUNT],0
    jne .reject
    cmp qword [r13+AE_FCOUNT],0
    jne .reject
    mov rax,[r12+SI_REGS]
    cmp rax,64
    ja .fail
    mov rax,[r12+SI_BLOCKS]
    test rax,rax
    jz .fail
    cmp rax,SI_MAX_BLOCKS
    ja .fail
    mov edx,64
    cmp rax,rdx
    cmovb rax,rdx
    imul rax,SL_STRIDE
    add rax,320
    cmp rcx,rax
    jb .fail
    mov rcx,rax
    mov rdi,r14
    xor eax,eax
    cld
    rep stosb
    mov rax,[r12+SI_COUNT]
    cmp rax,[r12+SI_CAP]
    ja .fail
    cmp rax,2
    jb .fail
    cmp qword [r12+SI_BLOCKS],0
    je .fail
    mov rdi,r12
    lea rsi,[r14+320]
    imul rdx,[r12+SI_BLOCKS],SL_STRIDE
    call si_liveness
    SELECT_CHECK
    lea rdi,[r14+320]
    mov rsi,[r12+SI_BLOCKS]
    mov rdx,[r12+SI_REGS]
    lea rcx,[r14+128]
    call a64_allocate_blocks
    SELECT_CHECK
    ; Keep original compact frame for leaf functions.
    mov qword [rsp+16],0 ; nonleaf
    mov qword [rsp+24],0 ; pending argument count
    mov qword [rsp+32],0 ; parameters still allowed
    mov qword [rsp+40],0 ; pending mode: 0 unset, 1 legacy, 2 typed
    mov qword [rsp+48],0 ; staged GP register count
    mov qword [rsp+56],0 ; staged FP register count
    mov qword [rsp+64],0 ; staged overflow byte count
    mov qword [rsp+72],0 ; function requires typed-call frame
    mov qword [rsp+80],0 ; explicit GP register mask
    mov qword [rsp+88],0 ; explicit FP register mask
    mov qword [rsp+96],0 ; staged hidden result pointer
    mov qword [rsp+104],0 ; pending multi-register call result shape
    mov qword [rsp+112],0 ; next result lane
    mov qword [rsp+120],0 ; staged return lane count
    mov qword [rsp+128],0 ; staged return lane bank
    mov qword [rsp+176],0 ; reserved aggregate-copy pool bytes used
    mov qword [rsp+184],0 ; function has memory argument/parameter
    mov qword [rsp+200],0 ; incoming GP register count
    mov qword [rsp+208],0 ; incoming FP register count
    mov qword [rsp+216],0 ; incoming stack byte offset
    mov qword [rsp+224],0 ; incoming copy pool bytes reserved
    mov qword [rsp+232],0 ; incoming auto ABI signature mode
    mov qword [rsp+240],0 ; incoming explicit signature observed
    mov qword [rsp+256],0 ; outgoing Q-register mask
    mov qword [rsp+264],0 ; outgoing unnamed variadic scalar phase
    mov qword [rsp+272],0 ; incoming unnamed variadic scalar phase
    mov qword [rsp+280],0 ; function has one dynamic variadic cursor
    mov qword [rsp+288],0 ; VA_START emitted
    mov r15,[r12+SI_BUF]
    xor ebx,ebx
.scan_calls:
    cmp rbx,[r12+SI_COUNT]
    jae .scan_done
    cmp dword [r15],SI_CALL
    je .has_call
    cmp dword [r15],SI_CALL_EXTERNAL
    je .has_call
    cmp dword [r15],SI_CALL_TYPED
    je .has_typed_call
    cmp dword [r15],SI_CALL_EXTERNAL_TYPED
    je .has_typed_call
    cmp dword [r15],SI_ARG_MEMORY
    je .has_memory_arg
    cmp dword [r15],SI_PARAM_MEMORY
    je .has_memory_arg
    cmp dword [r15],SI_VA_START
    je .has_va_start
.advance_scan:
    add r15,SI_RECORD
    inc rbx
    jmp .scan_calls
.has_call:
    mov qword [rsp+16],1
    jmp .advance_scan
.has_typed_call:
    mov qword [rsp+16],1
    mov qword [rsp+72],1
    jmp .advance_scan
.has_memory_arg:
    mov qword [rsp+184],1
    jmp .advance_scan
.has_va_start:
    cmp qword [rsp+280],0
    jne .fail
    mov qword [rsp+280],1
    jmp .advance_scan
.scan_done:
    xor ecx,ecx
    xor ebp,ebp
    cmp qword [rsp+280],0
    jne .va_frame
    cmp qword [rsp+184],0
    jne .memory_frame
    cmp qword [rsp+16],0
    je .spill_layout
    mov ebp,560 ; 512 staging + 32 caller regs + 16 FP/LR
    cmp qword [rsp+72],0
    je .spill_layout
    add ebp,144 ; eight 16-byte FP/Q staging slots and hidden X8 pointer, aligned
    jmp .spill_layout
.memory_frame:
    mov ebp,2752 ; common staging + shared 2 KiB outgoing/incoming copy pool
    jmp .spill_layout
.va_frame:
    mov ebp,2992 ; common staging, GP/Q saves, 48-byte dynamic cursor
.spill_layout:
    cmp rcx,[r12+SI_REGS]
    jae .spill_done
    cmp byte [r14+128+rcx],255
    jne .spill_next
    mov [r14+192+rcx*2],bp
    add ebp,8
.spill_next:
    inc rcx
    jmp .spill_layout
.spill_done:
    add ebp,15
    and ebp,-16
    xor ebx,ebx
.alloc:
    cmp rbx,[r12+SI_BLOCKS]
    jae .allocated
    mov rdi,r13
    call a64_new_label
    test rax,rax
    js .fail
    inc rbx
    jmp .alloc
.allocated:
    mov r15,[r12+SI_BUF]
    cmp dword [r15],SI_BLOCK
    jne .fail
    cmp qword [r15+8],0
    jne .fail
    mov rdi,r13
    mov esi,31
    mov edx,31
    mov ecx,ebp
    mov r8d,0xd1000000
    call a64_emit_addsub_imm
    SELECT_CHECK
    cmp qword [rsp+16],0
    je .leaf_prologue
    mov rdi,r13
    mov esi,29
    mov edx,31
    mov ecx,544
    mov r8d,0xf9000000
    call a64_emit_mem
    SELECT_CHECK
    mov rdi,r13
    mov esi,30
    mov edx,31
    mov ecx,552
    mov r8d,0xf9000000
    call a64_emit_mem
    SELECT_CHECK
    mov rdi,r13
    mov esi,29
    mov edx,31
    mov ecx,544
    mov r8d,0x91000000
    call a64_emit_addsub_imm
    SELECT_CHECK
.leaf_prologue:
%if !VOID_A64_DARWIN_ABI
    cmp qword [rsp+280],0
    je .no_va_saves
    ; Save incoming argument registers before any named parameter capture.
%assign va_reg 0
%rep 8
    mov rdi,r13
    mov esi,va_reg
    mov edx,31
    mov ecx,2752+va_reg*8
    mov r8d,0xf9000000
    call a64_emit_mem
    SELECT_CHECK
    SELECT_WORD (0x3d8003e0 | (((2816+va_reg*16)/16)<<10) | va_reg)
%assign va_reg va_reg+1
%endrep
.no_va_saves:
%endif
    mov qword [rsp],0 ; entry block flag
    mov qword [rsp+8],0 ; terminated flag
    mov rdi,r13
    xor esi,esi
    call a64_bind_label
    SELECT_CHECK
    mov ebx,1
.next:
    add r15,SI_RECORD
    cmp rbx,[r12+SI_COUNT]
    jae .finish
    mov eax,[r15]
    cmp eax,SI_RETURN_LANE
    je .return_lane
    cmp eax,SI_RETURN_HFA
    je .return_hfa
    cmp qword [rsp+120],0
    jne .fail
    cmp eax,SI_RESULT_LANE
    je .result_lane
    cmp eax,SI_RESULT_HVA_MEMORY
    je .result_hva_memory
    mov qword [rsp+104],0
    cmp eax,SI_PARAM
    je .param
    cmp eax,SI_PARAM_F64
    je .param
    cmp eax,SI_PARAM_F32
    je .param
    cmp eax,SI_PARAM_STACK32
    je .param
    cmp eax,SI_PARAM_SRET
    je .param
    cmp eax,SI_PARAM_MEMORY
    je .param
    cmp eax,SI_PARAM_AUTO
    je .param
    cmp eax,SI_PARAM_VAR
    je .param
    cmp eax,SI_PARAM_STACK
    je .param
    mov qword [rsp+32],1
    cmp eax,SI_ARG
    je .arg
    cmp eax,SI_ARG_TYPED
    je .arg
    cmp eax,SI_ARG_LANE
    je .arg
    cmp eax,SI_ARG_MEMORY
    je .arg
    cmp eax,SI_ARG_VAR
    je .arg
    cmp eax,SI_ARG_SRET
    je .arg_sret
    cmp eax,SI_CALL
    je .call
    cmp eax,SI_CALL_EXTERNAL
    je .call
    cmp eax,SI_CALL_TYPED
    je .call
    cmp eax,SI_CALL_EXTERNAL_TYPED
    je .call
    cmp qword [rsp+24],0
    jne .fail
    cmp qword [rsp+96],0
    jne .fail
    cmp eax,SI_BLOCK
    je .block
    cmp qword [rsp+8],0
    jne .fail
    cmp eax,SI_JUMP
    je .jump
    cmp eax,SI_BRANCH
    je .branch
    cmp eax,SI_RETURN
    je .return
    cmp eax,SI_RETURN_F64
    je .return
    cmp eax,SI_RETURN_F32
    je .return
    cmp eax,SI_RETURN_PAIR
    je .return_pair
    cmp eax,SI_RETURN_VECTOR
    je .return_vector
    cmp eax,SI_RETURN_VECTOR_REG
    je .return_vector_reg
    cmp eax,SI_RETURN_HVA_MEMORY
    je .return_hva_memory
    cmp eax,SI_RETURN_VOID
    je .return_rest
    cmp eax,SI_STORE64
    je .store64
    cmp eax,SI_LOAD64
    je .load64
    cmp eax,SI_VA_START
    je .va_start
    cmp eax,SI_VA_ARG
    je .va_arg
    cmp eax,SI_VA_END
    je .va_end
    cmp eax,SI_CONST
    je .constant
    cmp eax,SI_ADD
    je .binary
    cmp eax,SI_SUB
    je .binary
    cmp eax,SI_U32
    je .truncate32
    cmp eax,SI_MUL
    jb .fail
    cmp eax,SI_ULT
    ja .fail
    jmp .binary
.param:
    cmp qword [rsp+32],0
    jne .fail
    cmp qword [rsp+8],0
    jne .fail
    mov rcx,[r15+8]
    cmp dword [r15],SI_PARAM_VAR
    je .param_var
    cmp qword [rsp+272],0
    jne .fail
    cmp dword [r15],SI_PARAM_SRET
    je .param_sret
    cmp dword [r15],SI_PARAM_MEMORY
    je .param_memory
    cmp dword [r15],SI_PARAM_AUTO
    je .param_auto
    cmp qword [rsp+232],0
    jne .fail
    mov qword [rsp+240],1
    cmp dword [r15],SI_PARAM_F64
    je .fp_param
    cmp dword [r15],SI_PARAM_F32
    je .fp_param
    cmp dword [r15],SI_PARAM_STACK32
    je .overflow_param32
    cmp dword [r15],SI_PARAM_STACK
    je .overflow_param
    cmp rcx,64
    jae .fail
    cmp rcx,8
    jae .stack_param
    mov rdi,r13
    mov esi,11
    mov edx,31
    mov r8d,0xaa000000
    call a64_emit_rrr
    SELECT_CHECK
    jmp .store
    ; Hidden X8 is independent of the GP argument bank.
.param_var:
    cmp qword [rsp+240],0
    jne .fail
    cmp qword [r15+8],1
    ja .fail
    mov qword [rsp+272],1
    mov qword [rsp+232],1
%if VOID_A64_DARWIN_ABI
    ; Darwin va_list points into 8-byte unnamed-argument stack slots.
    mov rcx,[rsp+216]
    add rcx,7
    and rcx,-8
    cmp rcx,440
    ja .fail
    lea rax,[rcx+8]
    mov [rsp+216],rax
    mov [rsp+156],ecx
    jmp .param_capture_stack64
%else
    jmp .param_auto
%endif
.param_auto:
    cmp qword [rsp+240],0
    jne .fail
    mov qword [rsp+232],1
    mov qword [rsp+148],0
    cmp rcx,0
    je .param_auto_gp
    cmp rcx,1
    je .param_auto_f64
    mov dword [rsp+136],ALA_F32
    mov dword [rsp+140],4
    mov dword [rsp+144],4
    jmp .param_classify
.param_auto_gp:
    mov dword [rsp+136],ALA_GP
    jmp .param_auto64
.param_auto_f64:
    mov dword [rsp+136],ALA_F64
.param_auto64:
    mov dword [rsp+140],8
    mov dword [rsp+144],8
    jmp .param_classify
.param_memory:
    cmp qword [rsp+240],0
    jne .fail
    mov qword [rsp+232],1
    mov eax,[r15+24]
    mov [rsp+136],eax
    mov eax,[r15+16]
    mov [rsp+140],eax
    mov eax,[r15+20]
    mov [rsp+144],eax
    mov eax,[r15+28]
    mov [rsp+148],eax
.param_classify:
    lea rdi,[rsp+200]
    lea rsi,[rsp+136]
    mov edx,VOID_A64_DARWIN_ABI
    lea rcx,[rsp+152]
    call a64_abi_classify_arg
    SELECT_CHECK
    cmp qword [rsp+216],448
    ja .fail
    cmp dword [r15],SI_PARAM_MEMORY
    jne .param_auto_capture
    cmp dword [rsp+164],0
    jne .param_indirect
    mov rax,[rsp+224]
    mov ecx,[rsp+140]
    lea rax,[rax+rcx+15]
    and rax,-16
    cmp rax,2048
    ja .fail
    mov [rsp+224],rax
    mov edx,2752
    sub rdx,rax
    mov [rsp+192],rdx
    cmp dword [rsp+152],ALA_LOC_GP
    je .param_memory_gp
    cmp dword [rsp+152],ALA_LOC_FP
    je .param_memory_fp
    cmp dword [rsp+152],ALA_LOC_STACK
    jne .fail
    mov rdi,r13
    mov esi,9
    mov edx,31
    mov ecx,ebp
    mov r8d,0x91000000
    call a64_emit_addsub_imm
    SELECT_CHECK
    mov rdi,r13
    mov esi,[rsp+156]
    mov edx,[rsp+192]
    mov ecx,[rsp+140]
    call a64_abi_copy_bytes
    SELECT_CHECK
    jmp .param_local_address
.param_memory_gp:
    mov qword [rsp+248],0
.param_memory_gp_loop:
    mov eax,[rsp+248]
    cmp eax,[rsp+160]
    jae .param_local_address
    mov esi,eax
    add esi,[rsp+156]
    lea ecx,[rax*8]
    add ecx,[rsp+192]
    mov rdi,r13
    mov edx,31
    mov r8d,0xf9000000
    call a64_emit_mem
    SELECT_CHECK
    inc qword [rsp+248]
    jmp .param_memory_gp_loop
.param_memory_fp:
    mov qword [rsp+248],0
.param_memory_fp_loop:
    mov eax,[rsp+248]
    cmp eax,[rsp+160]
    jae .param_local_address
    mov esi,eax
    add esi,[rsp+156]
    imul eax,[rsp+144]
    add eax,[rsp+192]
    cmp dword [rsp+136],ALA_VECTOR
    je .param_memory_q
    cmp dword [rsp+136],ALA_HVA
    je .param_memory_q
    cmp dword [rsp+144],4
    je .param_memory_fp32
    shr eax,3
    shl eax,10
    or eax,0xfd0003e0
    jmp .param_memory_fp_emit
.param_memory_q:
    shr eax,4
    shl eax,10
    or eax,0x3d8003e0
    jmp .param_memory_fp_emit
.param_memory_fp32:
    shr eax,2
    shl eax,10
    or eax,0xbd0003e0
.param_memory_fp_emit:
    or eax,esi
    mov rdi,r13
    mov esi,eax
    call a64_emit_word
    SELECT_CHECK
    inc qword [rsp+248]
    jmp .param_memory_fp_loop
.param_local_address:
    mov rdi,r13
    mov esi,11
    mov edx,31
    mov ecx,[rsp+192]
    mov r8d,0x91000000
    call a64_emit_addsub_imm
    SELECT_CHECK
    jmp .store
.param_indirect:
    cmp dword [rsp+152],ALA_LOC_GP
    je .param_capture_gp
    cmp dword [rsp+152],ALA_LOC_STACK
    jne .fail
    jmp .param_capture_stack64
.param_auto_capture:
    cmp dword [rsp+152],ALA_LOC_GP
    je .param_capture_gp
    cmp dword [rsp+152],ALA_LOC_FP
    je .param_capture_fp
    cmp dword [rsp+152],ALA_LOC_STACK
    jne .fail
    cmp dword [rsp+140],4
    jne .param_capture_stack64
    mov r8d,0xb9400000
    jmp .param_capture_stack
.param_capture_stack64:
    mov r8d,0xf9400000
.param_capture_stack:
    mov rdi,r13
    mov esi,11
    mov edx,31
    mov ecx,[rsp+156]
    add ecx,ebp
    call a64_emit_mem
    SELECT_CHECK
    jmp .store
.param_capture_gp:
    mov rdi,r13
    mov esi,11
    mov edx,31
    mov ecx,[rsp+156]
    mov r8d,0xaa000000
    call a64_emit_rrr
    SELECT_CHECK
    jmp .store
.param_capture_fp:
    mov eax,[rsp+156]
    shl eax,5
    cmp dword [rsp+140],4
    je .param_capture_fp32
    or eax,0x9e66000b
    jmp .param_capture_fp_emit
.param_capture_fp32:
    or eax,0x1e26000b
.param_capture_fp_emit:
    mov rdi,r13
    mov esi,eax
    call a64_emit_word
    SELECT_CHECK
    jmp .store
.param_sret:
    SELECT_WORD 0xaa0803eb
    jmp .store
.fp_param:
    cmp rcx,8
    jae .fail
    shl ecx,5
    cmp dword [r15],SI_PARAM_F32
    je .fp_param32
    or ecx,0x9e66000b ; fmov x11,dN
    jmp .fp_param_emit
.fp_param32:
    or ecx,0x1e26000b ; fmov w11,sN
.fp_param_emit:
    mov rdi,r13
    mov esi,ecx
    call a64_emit_word
    SELECT_CHECK
    jmp .store
.overflow_param32:
    cmp rcx,448
    jae .fail
%if VOID_A64_DARWIN_ABI
    test cl,3
%else
    test cl,7
%endif
    jnz .fail
    add rcx,rbp
    mov rdi,r13
    mov esi,11
    mov edx,31
    mov r8d,0xb9400000 ; ldr w11
    call a64_emit_mem
    SELECT_CHECK
    jmp .store
.stack_param:
    sub rcx,8
.overflow_param:
    cmp rcx,56
    jae .fail
    lea rcx,[rbp+rcx*8]
    mov rdi,r13
    mov esi,11
    mov edx,31
    mov r8d,0xf9400000
    call a64_emit_mem
    SELECT_CHECK
    jmp .store
    .arg_sret:
    cmp qword [rsp+264],0
    jne .fail
    cmp qword [rsp+8],0
    jne .fail
    cmp qword [rsp+72],1
    jne .fail
    cmp qword [rsp+40],1
    je .fail
    cmp qword [rsp+96],0
    jne .fail
    SELECT_LOAD 9,8
    mov rdi,r13
    mov esi,9
    mov edx,31
    mov ecx,688
    mov r8d,0xf9000000
    call a64_emit_mem
    SELECT_CHECK
    mov qword [rsp+96],1
    inc rbx
    jmp .next
.arg:
    cmp qword [rsp+8],0
    jne .fail
    cmp qword [rsp+16],1
    jne .fail
    mov eax,[r15+4]
    cmp rax,[rsp+24]
    jne .fail
    cmp eax,64
    jae .fail
    SELECT_LOAD 9,8
    cmp dword [r15],SI_ARG_VAR
    je .arg_var
    cmp qword [rsp+264],0
    jne .fail
    cmp dword [r15],SI_ARG_TYPED
    je .typed_arg
    cmp dword [r15],SI_ARG_LANE
    je .lane_arg
    cmp dword [r15],SI_ARG_MEMORY
    je .memory_arg
    cmp qword [rsp+40],1
    ja .fail
    cmp qword [rsp+96],0
    jne .fail
    mov qword [rsp+40],1
    mov ecx,[r15+4]
    cmp ecx,8
    jae .stack_arg
    lea ecx,[rcx*8+448]
    jmp .save_arg
.stack_arg:
    lea ecx,[rcx*8-64]
    jmp .save_arg
.arg_var:
    cmp qword [rsp+72],1
    jne .fail
    cmp qword [rsp+40],0
    je .var_mode
    cmp qword [rsp+40],2
    jne .fail
.var_mode:
    mov qword [rsp+40],2
    mov qword [rsp+264],1
    cmp qword [r15+16],1
    ja .fail
%if VOID_A64_DARWIN_ABI
    mov rcx,[rsp+64]
    add rcx,7
    and rcx,-8
    cmp rcx,440
    ja .fail
    lea rax,[rcx+8]
    mov [rsp+64],rax
    jmp .save_arg
%else
    jmp .typed_arg
%endif
.memory_arg:
    cmp qword [rsp+72],1
    jne .fail
    cmp qword [rsp+40],0
    je .memory_mode
    cmp qword [rsp+40],2
    jne .fail
.memory_mode:
    mov qword [rsp+40],2
    ; Build the checked ABI descriptor for the same classifier used by
    ; the standalone planning tests. Selector state at rsp+48 is a
    ; contiguous GP/FP/overflow-byte context.
    mov eax,[r15+24]
    mov [rsp+136],eax
    mov eax,[r15+16]
    mov [rsp+140],eax
    mov eax,[r15+20]
    mov [rsp+144],eax
    mov eax,[r15+28]
    mov [rsp+148],eax
    lea rdi,[rsp+48]
    lea rsi,[rsp+136]
    mov edx,VOID_A64_DARWIN_ABI
    lea rcx,[rsp+152]
    call a64_abi_classify_arg
    SELECT_CHECK
    cmp qword [rsp+64],448
    ja .fail
    cmp dword [rsp+164],0
    jne .memory_indirect
    cmp dword [rsp+152],ALA_LOC_GP
    je .memory_gp
    cmp dword [rsp+152],ALA_LOC_FP
    je .memory_fp
    cmp dword [rsp+152],ALA_LOC_STACK
    jne .fail
    xor esi,esi
    mov edx,[rsp+156]
    mov ecx,[rsp+140]
    mov rdi,r13
    call a64_abi_copy_bytes
    SELECT_CHECK
    jmp .arg_saved
.memory_gp:
    mov ecx,[rsp+156]
    lea ecx,[rcx*8+448]
    mov [rsp+192],rcx
    ; Zero only padding in the last staged register, never read past the
    ; aggregate object's actual extent.
    mov eax,[rsp+140]
    test al,7
    jz .memory_gp_copy
    and eax,-8
    add ecx,eax
    mov rdi,r13
    mov esi,31
    mov edx,31
    mov r8d,0xf9000000
    call a64_emit_mem
    SELECT_CHECK
.memory_gp_copy:
    xor esi,esi
    mov edx,[rsp+192]
    mov ecx,[rsp+140]
    mov rdi,r13
    call a64_abi_copy_bytes
    SELECT_CHECK
    jmp .arg_saved
.memory_fp:
    ; Homogeneous members use their own natural source size and a
    ; 16-byte aligned FP/Q register staging slot per lane.
    mov qword [rsp+192],0
.memory_fp_loop:
    mov eax,[rsp+192]
    cmp eax,[rsp+160]
    jae .arg_saved
    mov esi,eax
    imul esi,[rsp+144]
    add eax,[rsp+156]
    cmp dword [rsp+136],ALA_VECTOR
    je .mark_q
    cmp dword [rsp+136],ALA_HVA
    jne .fp_copy
.mark_q:
    bts qword [rsp+256],rax
.fp_copy:
    shl eax,4
    lea edx,[rax+560]
    mov ecx,[rsp+144]
    mov rdi,r13
    call a64_abi_copy_bytes
    SELECT_CHECK
    inc qword [rsp+192]
    jmp .memory_fp_loop
.memory_indirect:
    ; Copy by value into a private, aligned outgoing-frame object. Never
    ; pass the original pointer for a large by-value C aggregate.
    mov rax,[rsp+176]
    mov ecx,[rsp+140]
    lea rdx,[rax+rcx+15]
    and rdx,-16
    mov rax,[rsp+224]
    add rax,rdx
    cmp rax,2048
    ja .fail
    mov rax,[rsp+176]
    mov [rsp+176],rdx
    lea edx,[rax+704]
    mov [rsp+192],rdx
    xor esi,esi
    mov rdi,r13
    call a64_abi_copy_bytes
    SELECT_CHECK
    mov rdi,r13
    mov esi,9
    mov edx,31
    mov ecx,[rsp+192]
    mov r8d,0x91000000
    call a64_emit_addsub_imm
    SELECT_CHECK
    mov ecx,[rsp+156]
    cmp dword [rsp+152],ALA_LOC_STACK
    je .save_arg
    cmp dword [rsp+152],ALA_LOC_GP
    jne .fail
    lea ecx,[rcx*8+448]
    jmp .save_arg
.lane_arg:
    cmp qword [rsp+40],0
    je .lane_mode
    cmp qword [rsp+40],3
    jne .fail
.lane_mode:
    mov qword [rsp+40],3
    mov rcx,[r15+24]
    cmp rcx,8
    jae .fail
    cmp qword [r15+16],0
    jne .lane_fp
    bts qword [rsp+80],rcx
    jc .fail
    lea ecx,[rcx*8+448]
    jmp .save_arg
.lane_fp:
    cmp qword [r15+16],2
    ja .fail
    bts qword [rsp+88],rcx
    jc .fail
    shl ecx,4
    add ecx,560
    jmp .save_arg
.typed_arg:
    cmp qword [rsp+40],0
    je .typed_mode
    cmp qword [rsp+40],2
    jne .fail
.typed_mode:
    mov qword [rsp+40],2
    cmp qword [r15+16],0
    jne .fp_arg
    mov rcx,[rsp+48]
    cmp rcx,8
    jae .typed_overflow
    inc qword [rsp+48]
    lea ecx,[rcx*8+448]
    jmp .save_arg
.fp_arg:
    cmp qword [r15+16],2
    ja .fail
    mov rcx,[rsp+56]
    cmp rcx,8
    jae .typed_overflow
    inc qword [rsp+56]
    shl ecx,4
    add ecx,560
    jmp .save_arg
.typed_overflow:
    ; Byte offset, not slot count. Apple fixed F32 args pack at 4-byte
    ; alignment; ELF reserves 8. GP64/F64 overflow aligns to 8 on both.
    mov rcx,[rsp+64]
    cmp qword [r15+16],2
    je .typed_overflow32
    add rcx,7
    and rcx,-8
    cmp rcx,440
    ja .fail
    lea rax,[rcx+8]
    mov [rsp+64],rax
    jmp .save_arg
.typed_overflow32:
%if VOID_A64_DARWIN_ABI
    add rcx,3
    and rcx,-4
    cmp rcx,444
    ja .fail
    lea rax,[rcx+4]
%else
    add rcx,7
    and rcx,-8
    cmp rcx,440
    ja .fail
    lea rax,[rcx+8]
%endif
    mov [rsp+64],rax
    mov rdi,r13
    mov esi,9
    mov edx,31
    mov r8d,0xb9000000 ; str w9, leave padding unspecified
    call a64_emit_mem
    SELECT_CHECK
    jmp .arg_saved
.save_arg:
    mov rdi,r13
    mov esi,9
    mov edx,31
    mov r8d,0xf9000000
    call a64_emit_mem
    SELECT_CHECK
.arg_saved:
    inc qword [rsp+24]
    inc rbx
    jmp .next
.call:
    cmp qword [rsp+8],0
    jne .fail
    mov rax,[r15+16]
    cmp rax,[rsp+24]
    jne .fail
    cmp rax,64
    ja .fail
    cmp dword [r15],SI_CALL_TYPED
    je .typed_call
    cmp dword [r15],SI_CALL_EXTERNAL_TYPED
    je .typed_call
    cmp qword [rsp+40],1
    ja .fail
    cmp qword [rsp+96],0
    jne .fail
    mov rcx,rax
    cmp rcx,8
    jbe .save_gp_count
    mov ecx,8
.save_gp_count:
    mov [rsp+48],rcx
    jmp .select_target
.typed_call:
    cmp qword [rsp+40],1
    je .fail
    cmp qword [r15+24],6
    jne .non_sret_call
    cmp qword [rsp+96],1
    jne .fail
    jmp .select_target
.non_sret_call:
    cmp qword [rsp+96],0
    jne .fail
.select_target:
    cmp dword [r15],SI_CALL_EXTERNAL
    je .save_callers
    cmp dword [r15],SI_CALL_EXTERNAL_TYPED
    je .save_callers
    SELECT_LOAD 9,8
.save_callers:
    ; Save caller-saved allocated registers regardless of current liveness.
%assign abi_reg 12
%rep 4
    mov rdi,r13
    mov esi,abi_reg
    mov edx,31
    mov ecx,512+(abi_reg-12)*8
    mov r8d,0xf9000000
    call a64_emit_mem
    SELECT_CHECK
%assign abi_reg abi_reg+1
%endrep
%assign abi_arg 0
%rep 8
    cmp qword [rsp+40],3
    jne .gp_count_%+abi_arg
    bt qword [rsp+80],abi_arg
    jc .gp_load_%+abi_arg
    jmp .unused_arg_%+abi_arg
.gp_count_%+abi_arg:
    cmp qword [rsp+48],abi_arg
    jbe .unused_arg_%+abi_arg
.gp_load_%+abi_arg:
    mov rdi,r13
    mov esi,abi_arg
    mov edx,31
    mov ecx,448+abi_arg*8
    mov r8d,0xf9400000
    call a64_emit_mem
    SELECT_CHECK
.unused_arg_%+abi_arg:
%assign abi_arg abi_arg+1
%endrep
    ; Load F64 argument registers from independent staging slots.
%assign fp_arg 0
%rep 8
    cmp qword [rsp+40],3
    jne .fp_count_%+fp_arg
    bt qword [rsp+88],fp_arg
    jc .fp_load_%+fp_arg
    jmp .unused_fp_%+fp_arg
.fp_count_%+fp_arg:
    cmp qword [rsp+56],fp_arg
    jbe .unused_fp_%+fp_arg
.fp_load_%+fp_arg:
    bt qword [rsp+256],fp_arg
    jc .q_load_%+fp_arg
    SELECT_WORD (0xfd4003e0 | (((560+fp_arg*16)/8)<<10) | fp_arg)
    jmp .unused_fp_%+fp_arg
.q_load_%+fp_arg:
    SELECT_WORD (0x3dc003e0 | (((560+fp_arg*16)/16)<<10) | fp_arg)
.unused_fp_%+fp_arg:
%assign fp_arg fp_arg+1
%endrep
    cmp qword [rsp+96],0
    je .call_instruction
    mov rdi,r13
    mov esi,8
    mov edx,31
    mov ecx,688
    mov r8d,0xf9400000
    call a64_emit_mem
    SELECT_CHECK
.call_instruction:
    cmp dword [r15],SI_CALL_EXTERNAL
    je .direct_call
    cmp dword [r15],SI_CALL_EXTERNAL_TYPED
    je .direct_call
    SELECT_WORD 0xd63f0120 ; blr x9
    jmp .restore_callers
.direct_call:
    mov rdi,r13
    mov rsi,[r15+8]
    call a64_emit_external_call
    SELECT_CHECK
.restore_callers:
%assign abi_reg 12
%rep 4
    mov rdi,r13
    mov esi,abi_reg
    mov edx,31
    mov ecx,512+(abi_reg-12)*8
    mov r8d,0xf9400000
    call a64_emit_mem
    SELECT_CHECK
%assign abi_reg abi_reg+1
%endrep
    cmp dword [r15],SI_CALL_TYPED
    je .typed_result
    cmp dword [r15],SI_CALL_EXTERNAL_TYPED
    jne .gp_result
.typed_result:
    mov rcx,[r15+24]
    cmp rcx,6
    je .sret_result
    cmp rcx,3
    jb .single_result
    mov [rsp+104],rcx
    mov qword [rsp+112],1
    cmp rcx,3
    je .gp_result
    cmp rcx,4
    je .fp64_result
    cmp rcx,7
    je .fp64_result
    cmp rcx,8
    je .fp64_result
    cmp rcx,11
    jae .fp64_result
    jmp .fp32_result
.sret_result:
    SELECT_WORD 0xaa1f03eb ; x11=0, no direct value result
    jmp .reset_args
.single_result:
    cmp qword [r15+24],2
    je .fp32_result
    cmp qword [r15+24],1
    jne .gp_result
.fp64_result:
    SELECT_WORD 0x9e66000b ; fmov x11,d0
    jmp .reset_args
.fp32_result:
    SELECT_WORD 0x1e26000b ; fmov w11,s0
    jmp .reset_args
.gp_result:
    SELECT_WORD 0xaa0003eb ; mov x11,x0
.reset_args:
    mov qword [rsp+24],0
    mov qword [rsp+40],0
    mov qword [rsp+48],0
    mov qword [rsp+56],0
.reset_lane_state:
    mov qword [rsp+64],0
    mov qword [rsp+80],0
    mov qword [rsp+88],0
    mov qword [rsp+96],0
    mov qword [rsp+176],0
    mov qword [rsp+256],0
    mov qword [rsp+264],0
    jmp .store
.result_hva_memory:
    cmp qword [rsp+112],1
    jne .fail
    mov rcx,[rsp+104]
    cmp rcx,11
    jb .fail
    cmp rcx,14
    ja .fail
    sub rcx,10
    cmp rcx,[r15+16]
    jne .fail
    SELECT_LOAD 9,8
%assign hva_lane 0
%rep 4
    cmp qword [r15+16],hva_lane
    jbe .hva_store_done_%+hva_lane
    SELECT_WORD (0x3d800120 | (hva_lane<<10) | hva_lane) ; str qN,[x9,#16*N]
.hva_store_done_%+hva_lane:
%assign hva_lane hva_lane+1
%endrep
    mov qword [rsp+104],0
    inc rbx
    jmp .next
.result_lane:
    mov rcx,[rsp+104]
    test rcx,rcx
    jz .fail
    mov rax,[rsp+112]
    cmp rax,[r15+8]
    jne .fail
    mov edx,2 ; number of lanes
    cmp rcx,3
    je .result_bank_gp
    cmp rcx,4
    je .result_bank64
    cmp rcx,5
    je .result_bank32
    cmp rcx,7
    je .result_hfa3_64
    cmp rcx,8
    je .result_hfa4_64
    cmp rcx,9
    je .result_hfa3_32
    cmp rcx,10
    je .result_hfa4_32
    cmp rcx,11
    jne .fail
    mov ecx,3
    jmp .validate_result
.result_hfa4_32:
    mov edx,4
    jmp .result_bank32
.result_hfa3_64:
    mov edx,3
    jmp .result_bank64
.result_hfa4_64:
    mov edx,4
    jmp .result_bank64
.result_hfa3_32:
    mov edx,3
    jmp .result_bank32
.result_bank_gp:
    xor ecx,ecx
    jmp .validate_result
.result_bank64:
    mov ecx,1
    jmp .validate_result
.result_bank32:
    mov ecx,2
.validate_result:
    cmp rcx,[r15+16]
    jne .fail
    cmp rax,rdx
    jae .fail
    inc qword [rsp+112]
    cmp qword [rsp+112],rdx
    jb .capture
    mov qword [rsp+104],0
.capture:
    cmp ecx,0
    je .result_gp
    cmp ecx,3
    je .result_vec_hi
    shl eax,5
    cmp ecx,1
    je .result_f64
    or eax,0x1e26000b
    jmp .result_emit
.result_f64:
    or eax,0x9e66000b
.result_emit:
    mov rdi,r13
    mov esi,eax
    call a64_emit_word
    SELECT_CHECK
    jmp .store
.result_vec_hi:
    SELECT_WORD 0x4e183c0b ; umov x11,v0.d[1]
    jmp .store
.result_gp:
    SELECT_WORD 0xaa0103eb ; mov x11,x1
    jmp .store
.return_lane:
    cmp qword [rsp+8],0
    jne .fail
    cmp qword [rsp+24],0
    jne .fail
    cmp qword [rsp+96],0
    jne .fail
    mov rcx,[rsp+120]
    cmp rcx,[r15+24]
    jne .fail
    test rcx,rcx
    jnz .return_lane_bank
    mov rax,[r15+16]
    mov [rsp+128],rax
.return_lane_bank:
    mov rax,[rsp+128]
    cmp rax,[r15+16]
    jne .fail
    SELECT_LOAD 9,8
    mov eax,[r15+24]
    cmp qword [r15+16],1
    jne .return_lane32
    or eax,0x9e670120 ; fmov dN,x9
    jmp .return_lane_emit
.return_lane32:
    or eax,0x1e270120 ; fmov sN,w9
.return_lane_emit:
    mov rdi,r13
    mov esi,eax
    call a64_emit_word
    SELECT_CHECK
    inc qword [rsp+120]
    inc rbx
    jmp .next
.return_hfa:
    cmp qword [rsp+8],0
    jne .fail
    mov rcx,[rsp+120]
    cmp rcx,[r15+8]
    jne .fail
    mov rcx,[rsp+128]
    cmp rcx,[r15+16]
    jne .fail
    mov qword [rsp+120],0
    jmp .return_rest
.va_start:
    cmp qword [rsp],0
    jne .fail
    cmp qword [rsp+240],0
    jne .fail
    cmp qword [rsp+272],0
    jne .fail
    cmp qword [rsp+288],0
    jne .fail
    mov qword [rsp+288],1
    ; Cursor fields: stack, GP cursor/end, FP cursor/end, active marker.
    ; Named stack area ends at the target's next 8-byte vararg boundary.
    mov ecx,[rsp+216]
    add ecx,7
    and ecx,-8
    add ecx,ebp
    mov rdi,r13
    mov esi,11
    mov edx,31
    mov r8d,0x91000000
    call a64_emit_addsub_imm
    SELECT_CHECK
    mov rdi,r13
    mov esi,11
    mov edx,31
    mov ecx,2944
    mov r8d,0xf9000000
    call a64_emit_mem
    SELECT_CHECK
%if !VOID_A64_DARWIN_ABI
    mov ecx,[rsp+200]
    lea ecx,[rcx*8+2752]
    mov rdi,r13
    mov esi,11
    mov edx,31
    mov r8d,0x91000000
    call a64_emit_addsub_imm
    SELECT_CHECK
    mov rdi,r13
    mov esi,11
    mov edx,31
    mov ecx,2952
    mov r8d,0xf9000000
    call a64_emit_mem
    SELECT_CHECK
    mov rdi,r13
    mov esi,11
    mov edx,31
    mov ecx,2816
    mov r8d,0x91000000
    call a64_emit_addsub_imm
    SELECT_CHECK
    mov rdi,r13
    mov esi,11
    mov edx,31
    mov ecx,2960
    mov r8d,0xf9000000
    call a64_emit_mem
    SELECT_CHECK
    mov ecx,[rsp+208]
    shl ecx,4
    add ecx,2816
    mov rdi,r13
    mov esi,11
    mov edx,31
    mov r8d,0x91000000
    call a64_emit_addsub_imm
    SELECT_CHECK
    mov rdi,r13
    mov esi,11
    mov edx,31
    mov ecx,2968
    mov r8d,0xf9000000
    call a64_emit_mem
    SELECT_CHECK
    mov rdi,r13
    mov esi,11
    mov edx,31
    mov ecx,2944
    mov r8d,0x91000000
    call a64_emit_addsub_imm
    SELECT_CHECK
    mov rdi,r13
    mov esi,11
    mov edx,31
    mov ecx,2976
    mov r8d,0xf9000000
    call a64_emit_mem
    SELECT_CHECK
%else
    ; Stack-only ABI doesn't consult register cursors; initialize them.
%assign va_off 2952
%rep 4
    mov rdi,r13
    mov esi,31
    mov edx,31
    mov ecx,va_off
    mov r8d,0xf9000000
    call a64_emit_mem
    SELECT_CHECK
%assign va_off va_off+8
%endrep
%endif
    SELECT_WORD 0xd280002b ; mov x11,#1
    mov rdi,r13
    mov esi,11
    mov edx,31
    mov ecx,2984
    mov r8d,0xf9000000
    call a64_emit_mem
    SELECT_CHECK
    mov rdi,r13
    mov esi,11
    mov edx,31
    mov ecx,2944
    mov r8d,0x91000000
    call a64_emit_addsub_imm
    SELECT_CHECK
    jmp .store
.va_arg:
    cmp qword [rsp+288],1
    jne .fail
    SELECT_LOAD 9,8
    ; Inactive cursor is a caller contract violation, trap rather than
    ; reading undefined memory. Then select saved-register or stack path.
    SELECT_WORD 0xf9401528 ; ldr x8,[x9,#40]
    SELECT_WORD 0xb5000048 ; cbnz x8,+8
    SELECT_WORD 0xd4200000 ; brk #0
%if !VOID_A64_DARWIN_ABI
    cmp qword [r15+16],0
    je .va_arg_gp
    ; F64 saved in low half of 16-byte Q slot.
    SELECT_WORD 0xf9400d2a ; ldr x10,[x9,#24]
    SELECT_WORD 0xf9401128 ; ldr x8,[x9,#32]
    SELECT_WORD 0xeb08015f ; cmp x10,x8
    SELECT_WORD 0x540000a2 ; b.hs +20 -> stack
    SELECT_WORD 0xf940014b ; ldr x11,[x10]
    SELECT_WORD 0x9100414a ; add x10,x10,#16
    SELECT_WORD 0xf9000d2a ; str x10,[x9,#24]
    SELECT_WORD 0x14000005 ; b +20 -> result
    jmp .va_arg_stack
.va_arg_gp:
    SELECT_WORD 0xf940052a ; ldr x10,[x9,#8]
    SELECT_WORD 0xf9400928 ; ldr x8,[x9,#16]
    SELECT_WORD 0xeb08015f ; cmp x10,x8
    SELECT_WORD 0x540000a2 ; b.hs +20 -> stack
    SELECT_WORD 0xf940014b ; ldr x11,[x10]
    SELECT_WORD 0x9100214a ; add x10,x10,#8
    SELECT_WORD 0xf900052a ; str x10,[x9,#8]
    SELECT_WORD 0x14000005 ; b +20 -> result
%endif
.va_arg_stack:
    SELECT_WORD 0xf940012a ; ldr x10,[x9]
    SELECT_WORD 0xf940014b ; ldr x11,[x10]
    SELECT_WORD 0x9100214a ; add x10,x10,#8
    SELECT_WORD 0xf900012a ; str x10,[x9]
    jmp .store
.va_end:
    cmp qword [rsp+288],1
    jne .fail
    SELECT_LOAD 9,8
    SELECT_WORD 0xf900153f ; str xzr,[x9,#40]
    inc rbx
    jmp .next
.load64:
    SELECT_LOAD 9,8
    mov rdi,r13
    mov esi,11
    mov edx,9
    mov rcx,[r15+24]
    mov r8d,0xf9400000
    call a64_emit_mem
    SELECT_CHECK
    jmp .store
.store64:
    SELECT_LOAD 9,8
    SELECT_LOAD 10,16
    mov rdi,r13
    mov esi,10
    mov edx,9
    mov rcx,[r15+24]
    mov r8d,0xf9000000
    call a64_emit_mem
    SELECT_CHECK
    inc rbx
    jmp .next
.binary:
    SELECT_LOAD 9,8
    SELECT_LOAD 10,16
    mov rdi,r13
    mov esi,11
    mov edx,9
    mov ecx,10
    mov r8d,0x8b000000
    mov eax,[r15]
    cmp eax,SI_ADD
    je .alu
    mov r8d,0xcb000000
    cmp eax,SI_SUB
    je .alu
    mov r8d,0x9b007c00 ; mul alias: madd Xd,Xn,Xm,XZR
    cmp eax,SI_MUL
    je .alu
    mov r8d,0x8a000000
    cmp eax,SI_AND
    je .alu
    mov r8d,0xaa000000
    cmp eax,SI_OR
    je .alu
    mov r8d,0xca000000
    cmp eax,SI_XOR
    je .alu
    cmp eax,SI_EQ
    je .eq
    cmp eax,SI_ULT
    jne .fail
    SELECT_WORD 0xeb0a013f ; cmp x9,x10
    SELECT_WORD 0x9a9f27eb ; cset x11,lo (unsigned)
    jmp .store
.eq:
    SELECT_WORD 0xeb0a013f ; cmp x9,x10
    SELECT_WORD 0x9a9f17eb ; cset x11,eq
    jmp .store
.truncate32:
    SELECT_LOAD 9,8
    SELECT_WORD 0x2a0903eb ; mov w11,w9 (zero-extend)
    jmp .store
.alu:
    call a64_emit_rrr
    SELECT_CHECK
    jmp .store
.constant:
    mov rdi,r13
    mov esi,11
    mov rdx,[r15+8]
    call a64_emit_imm64
    SELECT_CHECK
.store:
    mov ecx,[r15+4]
    cmp rcx,[r12+SI_REGS]
    jae .fail
    mov byte [r14+rcx],1
    cmp qword [rsp],0
    jne .store_slot
    mov rax,[r12+SI_REGS]
    add rax,rcx
    mov byte [r14+rax],1
.store_slot:
    movzx esi,byte [r14+128+rcx]
    cmp esi,255
    je .spill_store
    mov rdi,r13
    mov edx,31
    mov ecx,11
    mov r8d,0xaa000000
    call a64_emit_rrr
    SELECT_CHECK
    jmp .stored
.spill_store:
    movzx ecx,word [r14+192+rcx*2]
    mov rdi,r13
    mov esi,11
    mov edx,31
    mov r8d,0xf9000000
    call a64_emit_mem
    SELECT_CHECK
.stored:
    inc rbx
    jmp .next
.block:
    cmp qword [rsp+8],1
    jne .fail
    mov rsi,[r15+8]
    test rsi,rsi
    jz .fail ; entry cannot be re-entered
    mov rdi,r13
    call a64_bind_label
    SELECT_CHECK
    mov qword [rsp],1
    mov qword [rsp+8],0
    mov rcx,[r12+SI_REGS]
    lea rsi,[r14+rcx]
    mov rdi,r14
    rep movsb
    inc rbx
    jmp .next
.jump:
    mov rsi,[r15+8]
    test rsi,rsi
    jz .fail
    mov rdi,r13
    xor edx,edx
    xor ecx,ecx
    call a64_emit_branch
    SELECT_CHECK
    jmp .terminate
.branch:
    SELECT_LOAD 9,8
    SELECT_WORD 0xf100013f ; cmp x9,#0
    mov rsi,[r15+16]
    test rsi,rsi
    jz .fail
    mov rdi,r13
    mov edx,AE_COND
    mov ecx,1 ; NE
    call a64_emit_branch
    SELECT_CHECK
    mov rsi,[r15+24]
    test rsi,rsi
    jz .fail
    mov rdi,r13
    xor edx,edx
    xor ecx,ecx
    call a64_emit_branch
    SELECT_CHECK
    jmp .terminate
.return_hva_memory:
    SELECT_LOAD 9,8
%assign hva_lane 0
%rep 4
    cmp qword [r15+16],hva_lane
    jbe .hva_load_done_%+hva_lane
    SELECT_WORD (0x3dc00120 | (hva_lane<<10) | hva_lane) ; ldr qN,[x9,#16*N]
.hva_load_done_%+hva_lane:
%assign hva_lane hva_lane+1
%endrep
    jmp .return_rest
.return_vector:
    SELECT_LOAD 9,8
    SELECT_WORD 0x3dc00120 ; ldr q0,[x9]
    jmp .return_rest
.return_vector_reg:
    SELECT_LOAD 0,8
    SELECT_LOAD 1,16
    SELECT_WORD 0x9e670000 ; fmov d0,x0
    SELECT_WORD 0x4e181c20 ; ins v0.d[1],x1
    jmp .return_rest
.return_pair:
    SELECT_LOAD 0,8
    SELECT_LOAD 1,16
    cmp qword [r15+24],0
    je .return_rest
    cmp qword [r15+24],2
    je .return_pair32
    SELECT_WORD 0x9e670000 ; fmov d0,x0
    SELECT_WORD 0x9e670021 ; fmov d1,x1
    jmp .return_rest
.return_pair32:
    SELECT_WORD 0x1e270000 ; fmov s0,w0
    SELECT_WORD 0x1e270021 ; fmov s1,w1
    jmp .return_rest
.return:
    SELECT_LOAD 0,8
    cmp dword [r15],SI_RETURN_F32
    je .return32
    cmp dword [r15],SI_RETURN_F64
    jne .return_rest
    SELECT_WORD 0x9e670000 ; fmov d0,x0
    jmp .return_rest
.return32:
    SELECT_WORD 0x1e270000 ; fmov s0,w0
.return_rest:
    cmp qword [rsp+16],0
    je .leaf_return
    mov rdi,r13
    mov esi,30
    mov edx,31
    mov ecx,552
    mov r8d,0xf9400000
    call a64_emit_mem
    SELECT_CHECK
    mov rdi,r13
    mov esi,29
    mov edx,31
    mov ecx,544
    mov r8d,0xf9400000
    call a64_emit_mem
    SELECT_CHECK
.leaf_return:
    mov rdi,r13
    mov esi,31
    mov edx,31
    mov ecx,ebp
    mov r8d,0x91000000
    call a64_emit_addsub_imm
    SELECT_CHECK
    SELECT_WORD 0xd65f03c0
.terminate:
    mov qword [rsp+8],1
    inc rbx
    jmp .next
.finish:
    cmp qword [rsp+120],0
    jne .fail
    cmp qword [rsp+24],0
    jne .fail
    cmp qword [rsp+96],0
    jne .fail
    cmp qword [rsp+8],1
    jne .fail
    mov rcx,[r13+AE_LCOUNT]
    mov rdx,[r13+AE_LABELS]
.check_labels:
    test rcx,rcx
    jz .resolve
    dec rcx
    cmp qword [rdx+rcx*8],-1
    je .fail
    jmp .check_labels
.resolve:
    mov rdi,r13
    call a64_resolve_branches
    SELECT_CHECK
    xor eax,eax
    jmp .exit
.fail:
    mov qword [r13+AE_LEN],0
    mov qword [r13+AE_LCOUNT],0
    mov qword [r13+AE_FCOUNT],0
.reject:
    mov eax,-1
.exit:
    add rsp,296
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret
; Emit exact-byte copy from generated runtime X9+source offset to SP+
; destination offset. Uses X10 scratch; chooses largest aligned load/store.
; Host SysV rdi emitter, rsi source, rdx destination, rcx byte count.
a64_abi_copy_bytes:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov r12,rdi
    mov r13,rsi
    mov r14,rdx
    mov r15,rcx
.copy:
    test r15,r15
    jz .done
    mov eax,r13d
    or eax,r14d
    mov ebx,8
.width:
    cmp r15,rbx
    jb .smaller
    lea ecx,[rbx-1]
    test eax,ecx
    jz .width_ok
.smaller:
    shr ebx,1
    jmp .width
.width_ok:
    mov rdi,r12
    mov esi,10
    mov edx,9
    mov rcx,r13
    bsf eax,ebx
    shl eax,30
    or eax,0x39400000
    mov r8d,eax
    call a64_emit_mem
    test eax,eax
    jnz .exit
    mov rdi,r12
    mov esi,10
    mov edx,31
    mov rcx,r14
    bsf eax,ebx
    shl eax,30
    or eax,0x39000000
    mov r8d,eax
    call a64_emit_mem
    test eax,eax
    jnz .exit
    add r13,rbx
    add r14,rbx
    sub r15,rbx
    jmp .copy
.done:
    xor eax,eax
.exit:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

%unmacro SELECT_CHECK 0
%unmacro SELECT_WORD 1
%unmacro SELECT_LOAD 2
%endif
