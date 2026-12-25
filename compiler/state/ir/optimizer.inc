%ifndef VOID_STATE_IR_OPTIMIZER_INC
%define VOID_STATE_IR_OPTIMIZER_INC
; SysV x86-64 compiler host, in-place optimizer.
; rdi=IR context, rsi=workspace, rdx=workspace bytes.
; Requires separate max(64,blocks)*48-byte liveness workspace (3072
; legacy minimum, 12288 maximum), valid non-overlapping context/records. Returns 0 or -1; malformed input is unchanged.
; Passes: local constant folding for wrapping scalar integer operations,
; constant conditional branches, and dead constant definitions (including
; folded scalar ops). Unknown operand reads are retained for validation.
; Unknown values are never assumed across control-flow edges.
; ABI/argument/return/store/call instructions are never reordered, folded,
; or removed. Their explicit register reads/definitions participate in DCE.
; Virtual registers are values, not memory: calls do not invalidate known
; constants of unrelated virtual registers, only their explicit destination.
%include "compiler/state/ir/builder.inc"
%include "compiler/state/ir/liveness.inc"
%define SI_OPT_WORKSPACE (64*SL_STRIDE)
%define SI_OPT_MAX_WORKSPACE (SI_MAX_BLOCKS*SL_STRIDE)
%define SO_DEF 1
%define SO_A 2
%define SO_B 4
%define SI_OPT_LAST SI_RESULT_HVA_MEMORY
si_optimize:
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp,512
    mov r12,rdi
    mov r13,rsi
    test rdi,rdi
    jz .bad
    test rsi,rsi
    jz .bad
    mov rax,[r12+SI_BLOCKS]
    test rax,rax
    jz .bad
    cmp rax,SI_MAX_BLOCKS
    ja .bad
    mov ecx,64
    cmp rax,rcx
    cmovb rax,rcx
    imul rax,SL_STRIDE
    cmp rdx,rax
    jb .bad
    cmp qword [r12+SI_BUF],0
    je .bad
    ; Reject unknown future opcodes before mutation, even if liveness
    ; supports them: instructions not in our audited access table may have
    ; effects or operands unknown here.
    mov rcx,[r12+SI_COUNT]
    cmp rcx,[r12+SI_CAP]
    ja .bad
    test rcx,rcx
    jz .bad
    mov r8,[r12+SI_BUF]
.preflight:
    mov eax,[r8]
    cmp eax,SI_BLOCK
    jb .bad
    cmp eax,SI_OPT_LAST
    ja .bad
.allowed:
    add r8,SI_RECORD
    dec rcx
    jnz .preflight
    imul rdx,[r12+SI_BLOCKS],SL_STRIDE
    call si_liveness
    test eax,eax
    jnz .bad
    ; Match the selector's conservative dominance contract: entry defs
    ; feed other blocks; all other reads must follow a local definition.
    ; Reject entry backedges before folding could hide them.
    cmp qword [r13+SL_USE],0
    jne .bad
    mov rax,[r13+SL_DEF]
    not rax
    xor ecx,ecx
.validate_blocks:
    imul rdx,rcx,SL_STRIDE
    cmp qword [r12+SI_BLOCKS],64
    ja .check_pair
    test qword [r13+rdx+SL_SUCC],1
    jnz .bad
    jmp .check_block_use
.check_pair:
    cmp dword [r13+rdx+SL_SUCC],1
    je .bad
    cmp dword [r13+rdx+SL_SUCC+4],1
    je .bad
.check_block_use:
    test rcx,rcx
    jz .block_valid
    test [r13+rdx+SL_USE],rax
    jnz .bad
.block_valid:
    inc rcx
    cmp rcx,[r12+SI_BLOCKS]
    jb .validate_blocks
    ; Preserve validation of positional constraints even if dead constants
    ; would otherwise disappear (PARAM prefix, ARG/CALL adjacency,
    ; RESULT_LANE immediately after a matching aggregate-return call).
    mov r8,[r12+SI_BUF]
    mov r15,[r12+SI_COUNT]
    xor r9d,r9d ; bit 0: parameter prefix closed; bit 1: pending sret
    xor ebx,ebx ; pending ordinary arg count
    xor r14d,r14d ; pending HFA return lane count
    xor r11d,r11d ; HFA return lane bank
    add r8,SI_RECORD ; liveness checked entry BLOCK
    dec r15
.validate_order:
    mov eax,[r8]
    test r14d,r14d
    jz .order_dispatch
    cmp eax,SI_RETURN_LANE
    je .order_dispatch
    cmp eax,SI_RETURN_HFA
    jne .bad
.order_dispatch:
    cmp eax,SI_PARAM
    je .ordered_param
    cmp eax,SI_PARAM_F64
    je .ordered_param
    cmp eax,SI_PARAM_STACK
    je .ordered_param
    cmp eax,SI_PARAM_F32
    je .ordered_param
    cmp eax,SI_PARAM_STACK32
    je .ordered_param
    cmp eax,SI_PARAM_SRET
    je .ordered_param
    cmp eax,SI_PARAM_MEMORY
    je .ordered_param
    cmp eax,SI_PARAM_AUTO
    je .ordered_param
    cmp eax,SI_PARAM_VAR
    je .ordered_param
    or r9d,1
    cmp eax,SI_ARG
    je .ordered_arg
    cmp eax,SI_ARG_TYPED
    je .ordered_arg
    cmp eax,SI_ARG_LANE
    je .ordered_arg
    cmp eax,SI_ARG_MEMORY
    je .ordered_arg
    cmp eax,SI_ARG_VAR
    je .ordered_vararg
    cmp eax,SI_ARG_SRET
    je .ordered_sret
    cmp eax,SI_CALL
    je .ordered_call
    cmp eax,SI_CALL_EXTERNAL
    je .ordered_call
    cmp eax,SI_CALL_TYPED
    je .ordered_call
    cmp eax,SI_CALL_EXTERNAL_TYPED
    je .ordered_call
    test ebx,ebx
    jnz .bad
    test r9d,2
    jnz .bad
    cmp eax,SI_BLOCK
    jne .maybe_va
    or r9d,256 ; non-entry block now, VA_START cannot be introduced here
    jmp .order_next
.maybe_va:
    cmp eax,SI_VA_START
    je .ordered_va_start
    cmp eax,SI_VA_ARG
    je .ordered_va_use
    cmp eax,SI_VA_END
    je .ordered_va_use
    cmp eax,SI_RETURN_LANE
    je .ordered_return_lane
    cmp eax,SI_RETURN_HFA
    je .ordered_return_hfa
    cmp eax,SI_RESULT_HVA_MEMORY
    je .ordered_hva_memory
    cmp eax,SI_RESULT_LANE
    jne .order_next
    ; Consecutive RESULT_LANE records refer to an immediately preceding
    ; typed call. Their explicit lane number is also its backward distance.
    mov rcx,[r8+8]
    test rcx,rcx
    jz .bad
    cmp rcx,3
    ja .bad
    cmp rcx,1
    je .result_call
    cmp dword [r8-SI_RECORD],SI_RESULT_LANE
    jne .bad
    lea rax,[rcx-1]
    cmp rax,[r8-SI_RECORD+8]
    jne .bad
.result_call:
    mov rdx,rcx
    shl rdx,5
    mov rax,r8
    sub rax,rdx
    jc .bad
    cmp rax,[r12+SI_BUF]
    jb .bad
    mov edx,[rax]
    cmp edx,SI_CALL_TYPED
    je .ordered_result
    cmp edx,SI_CALL_EXTERNAL_TYPED
    jne .bad
.ordered_result:
    mov rax,[rax+24]
    cmp rax,3
    jb .bad
    cmp rax,5
    ja .hfa_result
    sub rax,3 ; GP/F64/F32 pair bank 0/1/2
    cmp rcx,1
    jne .bad
    jmp .check_result_bank
.hfa_result:
    cmp rax,11
    jne .hfa_mode
    cmp rcx,1
    jne .bad
    mov eax,3 ; vector high64 lane
    jmp .check_result_bank
.hfa_mode:
    cmp rax,7
    jb .bad
    cmp rax,10
    ja .bad
    ; HFA modes 7/9 have three lanes (max result index 2),
    ; modes 8/10 four lanes (max 3).
    cmp rcx,3
    jne .result_hfa_bank
    test al,1
    jnz .bad
.result_hfa_bank:
    cmp rax,8
    mov eax,1
    jbe .check_result_bank
    mov eax,2
.check_result_bank:
    cmp rax,[r8+16]
    jne .bad
    jmp .order_next
.ordered_hva_memory:
    ; Aggregate vector results are captured only immediately after the
    ; matching typed call. Never remove or defer this memory write, even
    ; when the call's ordinary low64 destination appears dead.
    mov eax,[r8-SI_RECORD]
    cmp eax,SI_CALL_TYPED
    je .hva_memory_shape
    cmp eax,SI_CALL_EXTERNAL_TYPED
    jne .bad
.hva_memory_shape:
    mov rax,[r8+16]
    cmp rax,1
    jb .bad
    cmp rax,4
    ja .bad
    add rax,10
    cmp rax,[r8-SI_RECORD+24]
    jne .bad
    jmp .order_next
.ordered_va_start:
    ; Exactly one entry cursor after classified named parameters. Legacy
    ; explicit parameters and static PARAM_VAR suffix are incompatible.
    test r9d,8|32|128|256
    jnz .bad
    or r9d,128
    jmp .order_next
.ordered_va_use:
    ; Stateful cursor can be aliased or carried by CFG; its runtime
    ; active marker and identity are validated by codegen, not folded.
    test r9d,128
    jz .bad
    jmp .order_next
.ordered_return_lane:
    cmp [r8+24],r14
    jne .bad
    cmp r14d,4
    jae .bad
    test r14d,r14d
    jnz .verify_return_bank
    mov r11,[r8+16]
.verify_return_bank:
    cmp r11,[r8+16]
    jne .bad
    inc r14d
    jmp .order_next
.ordered_return_hfa:
    cmp r14,[r8+8]
    jne .bad
    cmp r14d,3
    jb .bad
    cmp r11,[r8+16]
    jne .bad
    xor r14d,r14d
    xor r11d,r11d
    jmp .order_next
.ordered_param:
    test r9d,1
    jnz .bad
    cmp eax,SI_PARAM_VAR
    je .variadic_param
    test r9d,32 ; after incoming variadic suffix no named parameters
    jnz .bad
    ; Automatically classified parameters share an incoming cursor and
    ; must not mix with explicit register/stack index forms. Hidden sret
    ; is independent of both parameter banks and does not consume a slot.
    cmp eax,SI_PARAM_SRET
    je .order_next
    cmp eax,SI_PARAM_MEMORY
    je .auto_param
    cmp eax,SI_PARAM_AUTO
    je .auto_param
    test r9d,4
    jnz .bad
    or r9d,8
    jmp .order_next
.variadic_param:
    or r9d,32
.auto_param:
    test r9d,8
    jnz .bad
    or r9d,4
    jmp .order_next
.ordered_arg:
    test r9d,16 ; named argument cannot follow outgoing variadic suffix
    jnz .bad
    cmp eax,SI_ARG
    je .incompatible_named
    cmp eax,SI_ARG_LANE
    jne .count_arg
.incompatible_named:
    or r9d,64 ; legacy/explicit-lane args prohibit variadic suffix
    jmp .count_arg
.ordered_vararg:
    test r9d,64
    jnz .bad
    or r9d,16
.count_arg:
    cmp [r8+4],ebx
    jne .bad
    inc ebx
    jmp .order_next
.ordered_sret:
    test r9d,18 ; sret duplicate or placed after variadic suffix
    jnz .bad
    or r9d,2
    jmp .order_next
.ordered_call:
    cmp rbx,[r8+16]
    jne .bad
    cmp eax,SI_CALL_TYPED
    je .ordered_typed
    cmp eax,SI_CALL_EXTERNAL_TYPED
    je .ordered_typed
    test r9d,16 ; variadic calls use only typed ABI
    jnz .bad
    jmp .no_sret
.ordered_typed:
    cmp qword [r8+24],6
    jne .no_sret
    test r9d,2
    jz .bad
    jmp .clear_args
.no_sret:
    test r9d,2
    jnz .bad
.clear_args:
    xor ebx,ebx
    and r9d,~(2|16|64) ; clear only outgoing staging flags
.order_next:
    add r8,SI_RECORD
    dec r15
    jnz .validate_order
    test ebx,ebx
    jnz .bad
    test r9d,2
    jnz .bad
    test r14d,r14d
    jnz .bad
    mov r14,[r12+SI_BUF]
    mov r15,[r12+SI_COUNT]
    xor r10d,r10d ; known constant bitset
.fold:
    mov eax,[r14]
    cmp eax,SI_BLOCK
    je .block
    cmp eax,SI_CONST
    je .constant
    cmp eax,SI_ADD
    je .binary
    cmp eax,SI_SUB
    je .binary
    cmp eax,SI_U32
    je .unary
    cmp eax,SI_MUL
    jb .maybe_branch
    cmp eax,SI_ULT
    jbe .binary
.maybe_branch:
    cmp eax,SI_BRANCH
    je .branch
    ; Non-foldable defs (parameters, call/results, loads) invalidate only
    ; their destination. Effect records remain in their original order.
    lea rdx,[rel si_opt_access]
    test byte [rdx+rax],SO_DEF
    jnz .unknown
    jmp .next
.block:
    xor r10d,r10d
    jmp .next
.constant:
    mov ecx,[r14+4]
    mov rax,[r14+8]
    mov [rsp+rcx*8],rax
    bts r10,rcx
    jmp .next
.binary:
    mov rcx,[r14+8]
    bt r10,rcx
    jnc .unknown
    mov rax,[rsp+rcx*8]
    mov rcx,[r14+16]
    bt r10,rcx
    jnc .unknown
    mov edx,[r14]
    cmp edx,SI_ADD
    je .add
    cmp edx,SI_SUB
    je .subtract
    cmp edx,SI_MUL
    je .mul
    cmp edx,SI_AND
    je .and
    cmp edx,SI_OR
    je .or
    cmp edx,SI_XOR
    je .xor
    cmp edx,SI_EQ
    je .eq
    cmp edx,SI_ULT ; exhaustive preflight
    jne .bad
    cmp rax,[rsp+rcx*8]
    setb al
    movzx eax,al
    jmp .replace
.eq:
    cmp rax,[rsp+rcx*8]
    sete al
    movzx eax,al
    jmp .replace
.add:
    add rax,[rsp+rcx*8]
    jmp .replace
.subtract:
    sub rax,[rsp+rcx*8]
    jmp .replace
.mul:
    imul rax,[rsp+rcx*8]
    jmp .replace
.and:
    and rax,[rsp+rcx*8]
    jmp .replace
.or:
    or rax,[rsp+rcx*8]
    jmp .replace
.xor:
    xor rax,[rsp+rcx*8]
    jmp .replace
.unary:
    mov rcx,[r14+8]
    bt r10,rcx
    jnc .unknown
    mov eax,[rsp+rcx*8] ; zero extend low u32
.replace:
    mov dword [r14],SI_CONST
    mov [r14+8],rax
    mov qword [r14+16],0
    mov qword [r14+24],0
    jmp .constant
.unknown:
    mov ecx,[r14+4]
    btr r10,rcx
    jmp .next
.branch:
    mov rcx,[r14+8]
    bt r10,rcx
    jnc .next
    mov rax,[r14+16] ; nonzero branch
    cmp qword [rsp+rcx*8],0
    jne .jump
    mov rax,[r14+24]
.jump:
    mov qword [r14],SI_JUMP
    mov [r14+8],rax
    mov qword [r14+16],0
    mov qword [r14+24],0
.next:
    add r14,SI_RECORD
    dec r15
    jnz .fold
    ; Branch simplification changes successors. Recompute live-out.
    mov rdi,r12
    mov rsi,r13
    imul rdx,[r12+SI_BLOCKS],SL_STRIDE
    call si_liveness
    test eax,eax
    jnz .bad ; structurally impossible for valid input
    ; Walk each block backwards using its live-out set. First find block
    ; boundaries in forward order, then process its records backwards.
    ; The current selector checks even unreachable blocks, and permits
    ; entry definitions to be read in them. Preserve any entry value
    ; referenced syntactically in a non-entry block.
    mov r8,[r12+SI_BUF]
    mov rcx,[r12+SI_COUNT]
    xor r11d,r11d
    xor r9d,r9d
.collect:
    mov eax,[r8]
    cmp eax,SI_BLOCK
    jne .collect_op
    mov r9,[r8+8]
    jmp .collect_next
.collect_op:
    test r9,r9
    jz .collect_next
    lea rdx,[rel si_opt_access]
    movzx edx,byte [rdx+rax]
    test dl,SO_B
    jz .collect_a
    mov rax,[r8+16]
    bts r11,rax
.collect_a:
    test dl,SO_A
    jz .collect_next
    mov rax,[r8+8]
    bts r11,rax
.collect_next:
    add r8,SI_RECORD
    dec rcx
    jnz .collect
    mov r14,[r12+SI_BUF]
    mov r15,[r12+SI_COUNT]
    shl r15,5
    add r15,r14
.dce_block:
    mov rax,[r14+8] ; block number
    imul rax,SL_STRIDE
    mov r10,[r13+rax+SL_OUT]
    test rax,rax
    jnz .not_entry
    or r10,r11
.not_entry:
    lea rbx,[r14+SI_RECORD]
.find_end:
    cmp rbx,r15
    jae .reverse
    cmp dword [rbx],SI_BLOCK
    je .reverse
    add rbx,SI_RECORD
    jmp .find_end
.reverse:
    mov r8,rbx
.prev:
    sub r8,SI_RECORD
    cmp r8,r14
    je .block_done
    mov eax,[r8]
    cmp eax,SI_CONST
    je .kill_const
    ; Explicit register effects, with all nonconstant instructions kept.
    lea rdx,[rel si_opt_access]
    movzx eax,byte [rdx+rax]
    test al,SO_DEF
    jz .use_b
    mov ecx,[r8+4]
    btr r10,rcx
.use_b:
    test al,SO_B
    jz .use_a
    mov rcx,[r8+16]
    bts r10,rcx
.use_a:
    test al,SO_A
    jz .prev
    mov rcx,[r8+8]
    bts r10,rcx
    jmp .prev
.kill_const:
    mov ecx,[r8+4]
    btr r10,rcx
    jc .prev
    mov dword [r8],0 ; only dead constant writes are removed
    jmp .prev
.block_done:
    mov r14,rbx
    cmp r14,r15
    jb .dce_block
    ; Compact dead constants without changing virtual register/block IDs.
    mov rsi,[r12+SI_BUF]
    mov rdi,rsi
    xor ecx,ecx
.compact:
    cmp rsi,r15
    jae .success
    cmp dword [rsi],0
    je .skip
    cmp rdi,rsi
    je .kept
    mov rax,[rsi]
    mov [rdi],rax
    mov rax,[rsi+8]
    mov [rdi+8],rax
    mov rax,[rsi+16]
    mov [rdi+16],rax
    mov rax,[rsi+24]
    mov [rdi+24],rax
.kept:
    add rdi,SI_RECORD
    inc rcx
.skip:
    add rsi,SI_RECORD
    jmp .compact
.success:
    mov [r12+SI_COUNT],rcx
    xor eax,eax
    jmp .done
.bad:
    mov eax,-1
.done:
    add rsp,512
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; Opcode-indexed access flags: explicitly audit every accepted record.
; Numerical argument indices, symbol IDs, offsets and lanes are not
; virtual register IDs. Store/return/ARG uses have no destination.
si_opt_access:
    db 0                      ; invalid
    db 0                      ; BLOCK
    db SO_DEF                 ; CONST
    db SO_DEF|SO_A|SO_B       ; ADD
    db SO_DEF|SO_A|SO_B       ; SUB
    db 0                      ; JUMP
    db SO_A                   ; BRANCH
    db SO_A                   ; RETURN
    db SO_DEF                 ; PARAM
    db SO_A                   ; ARG
    db SO_DEF|SO_A            ; CALL indirect
    db SO_DEF                 ; CALL_EXTERNAL
    db SO_DEF                 ; PARAM_F64
    db SO_DEF                 ; PARAM_STACK
    db SO_A                   ; ARG_TYPED
    db SO_DEF|SO_A            ; CALL_TYPED indirect
    db SO_DEF                 ; CALL_EXTERNAL_TYPED
    db SO_A                   ; RETURN_F64
    times 6 db SO_DEF|SO_A|SO_B ; MUL, AND, OR, XOR, EQ, ULT
    db SO_DEF|SO_A            ; U32
    db SO_DEF                 ; PARAM_F32
    db SO_DEF                 ; PARAM_STACK32
    db SO_A                   ; RETURN_F32
    db SO_A                   ; ARG_LANE
    db SO_DEF                 ; RESULT_LANE
    db SO_A|SO_B              ; RETURN_PAIR
    db SO_DEF                 ; PARAM_SRET
    db SO_A                   ; ARG_SRET
    db 0                      ; RETURN_VOID
    db SO_A|SO_B              ; STORE64
    db SO_DEF|SO_A            ; LOAD64 (may trap, retained)
    db SO_A                   ; RETURN_LANE
    db 0                      ; RETURN_HFA terminator
    db SO_A                   ; ARG_MEMORY (may trap, retained)
    db SO_DEF                 ; PARAM_MEMORY (incoming aggregate address)
    db SO_DEF                 ; PARAM_AUTO (classified incoming scalar)
    db SO_A                   ; RETURN_VECTOR (reads 16 bytes, retained)
    db SO_A|SO_B              ; RETURN_VECTOR_REG
    db SO_A                   ; ARG_VAR promoted variadic argument
    db SO_DEF                 ; PARAM_VAR variadic incoming scalar
    db SO_DEF                 ; VA_START cursor definition/effect
    db SO_DEF|SO_A            ; VA_ARG stateful read/advance/definition
    db SO_A                   ; VA_END cursor invalidation effect
    db SO_A                   ; RETURN_HVA_MEMORY (reads vector memory)
    db SO_A                   ; RESULT_HVA_MEMORY (writes through pointer)

%endif
