; G6/G12. Relocation-free scalar module. Calls inside the module retain the
; existing Void calling convention. Each public symbol has a System V entry.
extern function_name_storage, expr_count, function_external, external_count
global unix_target
section .bss
unix_target resq 1             ; 1 ELF object, 2 Mach-O object, 3 ELF executable, 4 Mach-O executable
ux_exports resq 128
ux_module resb 524288
ux_code_len resq 1
ux_nstr resq 1
ux_strtab resb 8500
ux_names resd 128
section .text
generate_unix_module:
%ifdef VOID_UNIX_HOST
    ; The freestanding writer lowers integer scalars only. Every typed
    ; parameter must therefore be TYPE_INT (or untyped, for 0.3 modules);
    ; float, string, array and aggregate signatures need the lowering
    ; backend and must not silently use the integer convention here.
    xor ecx,ecx
.abi:
    cmp rcx,[function_count]
    jae .checked
    cmp byte [function_external+rcx],0
    je .abi_advance
    cmp qword [function_return_type+rcx*8],1
    ja .error
    imul rax,rcx,12
    lea rdx,[foreign_types+rax]
    xor edi,edi
.abi_arg:
    cmp edi,12
    jae .abi_advance
    movzx eax,byte [rdx+rdi]
    test eax,eax
    jz .abi_arg_next
    cmp eax,1                    ; TYPE_INT
    jne .error
.abi_arg_next:
    inc edi
    jmp .abi_arg
.abi_advance:
    inc ecx
    jmp .abi
.checked:
%endif
    mov rdi,[current_program_ptr]
    cmp qword [rdi+PROG_TOP_STATEMENT],-1
    jne .error
    cmp qword [current_function_count],0
    je .error
    ; Object modules can also pass local addresses and literal C strings.
    xor ecx,ecx
.types:
    cmp rcx,[expr_count]
    jae .functions
    mov rax,rcx
    shl rax,5
    add rax,[current_expr_array_ptr]
    cmp qword [unix_target],2
    ja .integer
    cmp qword [rax],EXPR_STRING
    je .accepted
    cmp qword [rax],EXPR_ADDR_OF
    je .accepted
    mov rdx,[current_expr_type_ptr]
    cmp qword [rdx+rcx*8],2
    jne .integer
    cmp qword [rax],EXPR_VARIABLE
    je .accepted
    cmp qword [rax],EXPR_CALL
    je .accepted
    jmp .error
.integer:
    mov rdx,[current_expr_type_ptr]
    cmp qword [rdx+rcx*8],1
    ja .error
    cmp qword [rax],EXPR_NUMBER
    jb .error
    cmp qword [rax],EXPR_CALL
    ja .error
    cmp qword [rax],EXPR_STRING
    je .error
.accepted:
    inc ecx
    jmp .types
.functions:
    xor ecx,ecx
.defined:
    cmp rcx,[current_function_count]
    je .emit
    mov rax,[current_function_bodies_ptr]
    cmp qword [rax+rcx*8],-1
    jne .defined_next
    cmp byte [function_external+rcx],0
    je .error
.defined_next:
    inc ecx
    jmp .defined
.emit:
    cmp qword [current_global_data_size],0
    jne .error
    call init_codegen
    call prepare_builtin_rodata
    call compute_frame_size
    call emit_all_functions
    ; No absolute global addresses or foreign runtime calls in this subset.
    cmp qword [import_patch_count],0
    jne .error
    xor r13d,r13d
    xor ecx,ecx
.calls:
    cmp rcx,[call_site_count]
    jae .patch
    mov rax,[call_site_func+rcx*8]
    cmp rax,RT_MARKER
    jb .next_call
    mov r13d,1
    sub rax,RT_MARKER
    cmp rax,RT_PRINT_INT
    je .next_call
    cmp rax,RT_WRITE
    jne .error
.next_call:
    inc ecx
    jmp .calls
.patch:
    test r13d,r13d
    jnz .emit_output
    cmp qword [data_patch_count],0
    je .link_calls
    jmp .rodata
.emit_output:
    call get_current_offset
    mov r12,rax
    mov [runtime_offsets+RT_WRITE*8],rax
    add rax,ux_print_int-ux_write
    mov [runtime_offsets+RT_PRINT_INT*8],rax
    lea rdi,[ux_write]
    mov esi,ux_output_end-ux_write
    call write_template
    test byte [unix_target],1
    jnz .rodata
    lea rdi,[r12+ux_write_number-ux_write]
    mov esi,0x2000004
    call patch_dword_at_offset
.rodata:
    ; Replace each 10-byte absolute MOV with RIP-relative LEA plus three NOPs.
    ; The existing disp64 patch slot starts two bytes into the MOV.
    call get_current_offset
    mov r12,rax
    mov [ux_rodata_offset],rax
    xor ebx,ebx
.data_ref:
    cmp rbx,[data_patch_count]
    jae .append_data
    mov rcx,[data_patch_pos+rbx*8]
    lea rdx,[code_buffer]
    add rdx,rcx
    mov al,[rdx-1]
    sub al,0xb8
    cmp al,2
    ja .error
    shl al,3
    or al,5
    mov byte [rdx-1],0x8d
    mov [rdx],al
    mov rax,[data_patch_off+rbx*8]
    add rax,r12
    sub rax,rcx
    sub eax,5
    mov [rdx+1],eax
    mov word [rdx+5],0x9090
    mov byte [rdx+7],0x90
    inc ebx
    jmp .data_ref
.append_data:
    call append_rodata_to_code
.link_calls:
    call ux_emit_imports
    call patch_call_sites
    xor ebx,ebx
.wrapper:
    cmp byte [function_external+rbx],0
    jne .advance
    cmp qword [unix_target],3
    jae .ordinary_export
    cmp byte [aff_fast+rbx],0
    jne .advance                   ; aff_entry emitted a fall-through adapter
.ordinary_export:
    call get_current_offset
    mov [ux_exports+rbx*8],rax
    cmp rbx,[table_function]
    jne .normal_export
    ; The local rodata offset is resolved before writing the object.
    ; Misses fall through to the ordinary register shuffle and tail call.
    push rax
    lea rdi,[ux_table]
    mov esi,ux_table_end-ux_table
    call write_template
    pop rdi
    add rdi,ux_table_disp-ux_table
    mov rsi,[table_data]
    add rsi,[ux_rodata_offset]
    call patch_rel32_at_offset
.normal_export:
    mov rax,[current_param_counts_ptr]
    mov r12,[rax+rbx*8]
    cmp r12,4
    ja .frame
    ; Tail-enter scalar functions. They use negative rbp offsets exclusively.
    ; Shuffle in reverse order to preserve overlapping input registers.
    lea rdi,[ux_regs_end]
    imul rax,r12,3
    sub rdi,rax
    mov rsi,rax
    call write_template
    mov al,0xe9
    call write_byte
    call get_current_offset
    mov rdi,[function_offsets+rbx*8]
    sub rdi,rax
    sub edi,4
    call write_dword
    jmp .advance
.frame:
    call emit_push_rbp
    call emit_mov_rbp_rsp
    mov rdi,96                  ; home space plus arguments 5..12
    call emit_sub_rsp_imm32
    lea rdi,[ux_stack5]
    mov esi,ux_stack6-ux_stack5
    call write_template
    cmp r12,5
    je .registers
    lea rdi,[ux_stack6]
    mov esi,ux_regs-ux_stack6
    call write_template
    mov r13d,6
.stack:
    cmp r13,r12
    jae .registers
    lea rdi,[r13*8-32]
    call emit_mov_rax_from_rbp_disp32
    lea rdi,[r13*8]
    call emit_mov_rsp_disp32_from_rax
    inc r13
    jmp .stack
.registers:
    lea rdi,[ux_regs]
    mov esi,ux_regs_end-ux_regs
    call write_template
    mov al,0xe8
    call write_byte
    call get_current_offset
    mov rdi,[function_offsets+rbx*8]
    sub rdi,rax
    sub edi,4
    call write_dword
    call emit_leave_ret
.advance:
    inc ebx
    cmp rbx,[current_function_count]
    jb .wrapper
    call get_current_offset
    mov [ux_code_len],rax
    cmp qword [unix_target],3
    jae ux_executable
    call ux_strings
    cmp qword [unix_target],1
    je ux_elf_object
    jmp ux_mach_object
.error:
    xor eax,eax
    xor edx,edx
    ret
; A call from a Void expression may have intermediate values on its stack.
; Realign before entering C and restore that exact stack on return.
ux_emit_imports:
    xor ebx,ebx
.loop:
    cmp rbx,[current_function_count]
    jae .done
    cmp byte [function_external+rbx],0
    je .next
    call get_current_offset
    mov [function_offsets+rbx*8],rax
    lea rdi,[ux_import_entry]
    mov esi,ux_import_stack5-ux_import_entry
    call write_template
    mov rax,[current_param_counts_ptr]
    mov r12,[rax+rbx*8]
    cmp r12,5
    jb .call
    lea rdi,[ux_import_stack5]
    mov esi,ux_import_stack6-ux_import_stack5
    call write_template
    cmp r12,6
    jb .call
    lea rdi,[ux_import_stack6]
    mov esi,ux_import_stack_end-ux_import_stack6
    call write_template
    cmp r12,6
    je .call
    lea rdi,[r12*8-48+8]
    and rdi,-16
    call emit_sub_rsp_imm32
    mov r13d,6
.copy:
    lea rdi,[r13*8+16]
    call emit_mov_rax_from_rbp_disp32
    lea rdi,[r13*8-48]
    call emit_mov_rsp_disp32_from_rax
    inc r13
    cmp r13,r12
    jb .copy
.call:
    mov al,0xe8
    call write_byte
    call get_current_offset
    mov [ux_exports+rbx*8],rax       ; relocation field for an undefined symbol
    xor edi,edi
    call write_dword
    call emit_leave_ret
.next:
    inc ebx
    jmp .loop
.done: ret
ux_import_entry:
    push rbp
    mov rbp,rsp
    and rsp,-16
    mov rdi,rcx
    mov rsi,rdx
    mov rdx,r8
    mov rcx,r9
ux_import_stack5: mov r8,[rbp+48]
ux_import_stack6: mov r9,[rbp+56]
ux_import_stack_end:
ux_stack5: mov [rsp+32],r8
ux_stack6: mov [rsp+40],r9
ux_regs:
    mov r9,rcx
    mov r8,rdx
    mov rdx,rsi
    mov rcx,rdi
ux_regs_end:
%include "compiler/unix/output.inc"

ux_strings:
    lea rdi,[ux_strtab]
    xor eax,eax
    stosb
    xor ebx,ebx
.next:
    lea rax,[ux_strtab]
    mov rdx,rdi
    sub rdx,rax
    mov [ux_names+rbx*4],edx
    cmp qword [unix_target],2
    jne .name
    mov al,'_'
    stosb
.name:
    mov rsi,rbx
    shl rsi,6
    lea rax,[function_name_storage]
    add rsi,rax
.copy:
    lodsb
    stosb
    test al,al
    jnz .copy
    inc ebx
    cmp rbx,[current_function_count]
    jb .next
    lea rax,[ux_strtab]
    sub rdi,rax
    mov [ux_nstr],rdi
    ret

; Every generated offset below is relative to the beginning of ux_module.
%macro ux_offset 1
    mov %1,rdi
    sub %1,rbx
%endmacro
%macro ux_copy 2
    lea rsi,[%1]
    mov rcx,%2
    rep movsb
%endmacro
ux_result:
    mov rdx,rdi
    sub rdx,rbx
    mov rax,rbx
    ret

section .data
ux_elf_header:
    db 0x7f,'ELF',2,1,1,0
    times 8 db 0
    dw 1,62
    dd 1
    dq 0,0,0
    dd 0
    dw 64,0,0,64,7,4
ux_sec_names:
    db 0
ux_text_str: db '.text',0
ux_sym_str: db '.symtab',0
ux_str_str: db '.strtab',0
ux_shstr_str: db '.shstrtab',0
ux_stack_str: db '.note.GNU-stack',0
ux_rela_str: db '.rela.text',0
ux_sec_names_end:
ux_sections:
    times 64 db 0
%macro ux_section 6
    dd %1-ux_sec_names,%2
    dq %3,0,0,0
    dd %4,%5
    dq %6,0
%endmacro
    ux_section ux_text_str,1,6,0,0,16
    ux_section ux_sym_str,2,0,3,1,8
    ux_section ux_str_str,3,0,0,0,1
    ux_section ux_shstr_str,3,0,0,0,1
    ux_section ux_stack_str,1,0,0,0,1
    ux_section ux_rela_str,4,0,2,1,8

section .text
ux_elf_object:
    lea rbx,[ux_module]
    mov rdi,rbx
    ux_copy ux_elf_header,64
    ux_copy code_buffer,[ux_code_len]
    add rdi,7
    and rdi,-8
    ux_offset r12                ; symbol table
    xor eax,eax
    mov ecx,3
    rep stosq
    xor esi,esi
.sym:
    mov eax,[ux_names+rsi*4]
    stosd
    cmp byte [function_external+rsi],0
    jne .undefined
    mov eax,0x00010012           ; global function, section 1
    stosd
    mov rax,[ux_exports+rsi*8]
    jmp .value
.undefined:
    mov eax,0x12
    stosd
    xor eax,eax
.value:
    stosq
    xor eax,eax
    stosq
    inc esi
    cmp rsi,[current_function_count]
    jb .sym
    ux_offset r13                ; string table
    ux_copy ux_strtab,[ux_nstr]
    ux_offset r8                 ; section-name table
    ux_copy ux_sec_names,ux_sec_names_end-ux_sec_names
    add rdi,7
    and rdi,-8
    ux_offset r10
    xor esi,esi
.reloc:
    cmp rsi,[current_function_count]
    jae .sections
    cmp byte [function_external+rsi],0
    je .next_reloc
    mov rax,[ux_exports+rsi*8]
    stosq
    mov eax,4                    ; R_X86_64_PLT32
    stosd
    lea eax,[rsi+1]              ; symbol 0 is the null entry
    stosd
    mov rax,-4
    stosq
.next_reloc:
    inc esi
    jmp .reloc
.sections:
    ux_offset rax
    mov [rbx+40],rax
    mov r9,rdi
    ux_copy ux_sections,7*64
    mov [r9+384+24],r10
    mov rax,[external_count]
    imul rax,24
    mov [r9+384+32],rax
    mov qword [r9+384+56],24
    mov qword [r9+64+24],64
    mov rax,[ux_code_len]
    mov [r9+64+32],rax
    mov [r9+128+24],r12
    mov rax,r13
    sub rax,r12
    mov [r9+128+32],rax
    mov qword [r9+128+56],24
    mov [r9+192+24],r13
    mov rax,[ux_nstr]
    mov [r9+192+32],rax
    mov [r9+256+24],r8
    mov qword [r9+256+32],ux_sec_names_end-ux_sec_names
    jmp ux_result

section .data
ux_mach_header:
    dd 0xfeedfacf,0x01000007,3,1,3,200,0,0
    dd 0x19,152
    times 16 db 0
    dq 0,0,232,0
    dd 7,5,1,0
    db '__text'
    times 10 db 0
    db '__TEXT'
    times 10 db 0
    dq 0,0
    dd 232,3,0,0,0x80000400,0,0,0
    dd 0x32,24,1,0x000b0000,0x000b0000,0
    dd 2,24,0,0,0,0
section .text
ux_mach_object:
    lea rbx,[ux_module]
    mov rdi,rbx
    ux_copy ux_mach_header,232
    mov rax,[ux_code_len]
    mov [rbx+64],rax
    mov [rbx+80],rax
    mov [rbx+144],rax
    ux_copy code_buffer,[ux_code_len]
    add rdi,7
    and rdi,-8
    ux_offset rax
    mov rcx,[external_count]
    test rcx,rcx
    jz .symbols
    mov [rbx+160],eax
    mov [rbx+164],ecx
    mov rsi,[current_function_count]
.reloc:
    dec rsi
    js .symbols
    cmp byte [function_external+rsi],0
    je .reloc
    mov eax,[ux_exports+rsi*8]
    stosd
    mov eax,esi
    or eax,0x2d000000            ; external PC-relative X86_64_RELOC_BRANCH, long
    stosd
    jmp .reloc
.symbols:
    ux_offset rax
    mov [rbx+216],eax
    mov rcx,[current_function_count]
    mov [rbx+220],ecx
    xor esi,esi
.sym:
    mov eax,[ux_names+rsi*4]
    stosd
    cmp byte [function_external+rsi],0
    jne .undefined
    mov eax,0x010f               ; external N_SECT, section 1
    stosd
    mov rax,[ux_exports+rsi*8]
    jmp .value
.undefined:
    mov eax,1                    ; N_EXT | N_UNDF
    stosd
    xor eax,eax
.value:
    stosq
    inc esi
    cmp rsi,[current_function_count]
    jb .sym
    ux_offset rax
    mov [rbx+224],eax
    mov rax,[ux_nstr]
    mov [rbx+228],eax
    ux_copy ux_strtab,[ux_nstr]
    jmp ux_result

section .data
ux_exec_elf:
    db 0x7f,'ELF',2,1,1,0
    times 8 db 0
    dw 2,62
    dd 1
    dq 0x401000,64,0
    dd 0
    dw 64,56,3,0,0,0
    dd 1,5
    dq 0,0x400000,0x400000,0,0,4096
    dd 0x6474e551,6
    dq 0,0,0,0,0,16
ux_elf_data: dd 1,6
    dq 0,0,0,0,0,4096
ux_exec_elf_end:
ux_exec_mach:
    dd 0xfeedfacf,0x01000007,3,2,9,ux_commands_end-ux_commands,0x85,0
ux_commands:
    dd 0x19,72
    db '__PAGEZERO',0,0,0,0,0,0
    dq 0,0x100000000,0,0
    dd 0,0,0,0
    dd 0x19,152
    db '__TEXT',0,0,0,0,0,0,0,0,0,0
    dq 0x100000000
ux_mach_text_size: dq 0,0,0
    dd 5,5,1,0
    db '__text',0,0,0,0,0,0,0,0,0,0
    db '__TEXT',0,0,0,0,0,0,0,0,0,0
    dq 0x100001000
ux_mach_sec_size: dq 0
    dd 4096,4,0,0,0x80000400,0,0,0
    dd 0x19,72
    db '__DATA',0,0,0,0,0,0,0,0,0,0
ux_mach_data: dq 0,0,0,0
    dd 3,3,0,0
    dd 0x19,72
    db '__LINKEDIT',0,0,0,0,0,0
ux_mach_link: dq 0,4096,0,16
    dd 1,1,0,0
    dd 0xe,32,12
    db '/usr/lib/dyld',0
    times 6 db 0
    dd 0xc,56,24,0,0x10000,0x10000
    db '/usr/lib/libSystem.B.dylib',0
    times 5 db 0
    dd 0x80000028,24
    dq 4096,0
    dd 0x32,24,1,0xb0000,0xb0000,0
    dd 0x80000022,48
    times 10 dd 0
ux_commands_end:
section .text
ux_executable:
    mov rax,[current_main_function]
    cmp rax,-1
    je ux_bad_exec
    mov rcx,[current_param_counts_ptr]
    cmp qword [rcx+rax*8],0
    jne ux_bad_exec
    mov r12,[ux_exports+rax*8]
    mov qword [generated_zero_tail],0
ux_pack_executable:
    lea rbx,[ux_module]
    mov rdi,rbx
    xor eax,eax
    mov ecx,512
    rep stosq
    mov rdi,rbx
    cmp qword [unix_target],3
    jne .mac
    ux_copy ux_exec_elf,ux_exec_elf_end-ux_exec_elf
    jmp .entry
.mac:
    ux_copy ux_exec_mach,ux_commands_end-ux_exec_mach
.entry:
    lea rdi,[rbx+4096]
    mov al,0xe8
    stosb
    lea eax,[r12+9]              ; nine-byte syscall exit sequence after call
    stosd
    mov ax,0xc789                ; mov edi,eax
    stosw
    mov al,0xb8
    stosb
    mov eax,60
    cmp qword [unix_target],3
    je .exit_number
    mov eax,0x2000001
.exit_number:
    stosd
    mov ax,0x050f
    stosw
    ux_copy code_buffer,[ux_code_len]
    ux_offset rax
    cmp qword [unix_target],3
    jne .mac_size
    mov [rbx+96],rax
    mov [rbx+104],rax
    add rax,4095
    and rax,-4096
    mov [rbx+ux_elf_data-ux_exec_elf+8],rax
    add rax,0x400000
    mov [rbx+ux_elf_data-ux_exec_elf+16],rax
    mov [rbx+ux_elf_data-ux_exec_elf+24],rax
    mov rax,[generated_zero_tail]
    mov [rbx+ux_elf_data-ux_exec_elf+40],rax
    jmp ux_result
.mac_size:
    lea rdx,[rax-4096]
    mov [rbx+ux_mach_sec_size-ux_exec_mach],rdx
    add rax,4095
    and rax,-4096
    mov [rbx+ux_mach_text_size-ux_exec_mach],rax
    mov [rbx+ux_mach_text_size-ux_exec_mach+16],rax
    mov [rbx+ux_mach_link-ux_exec_mach+16],rax
    mov rdx,0x100000000
    add rdx,rax
    mov [rbx+ux_mach_data-ux_exec_mach],rdx
    mov [rbx+ux_mach_data-ux_exec_mach+16],rax
    mov rsi,[generated_zero_tail]
    mov [rbx+ux_mach_data-ux_exec_mach+8],rsi
    add rdx,rsi
    mov [rbx+ux_mach_link-ux_exec_mach],rdx
    lea rcx,[rbx+rax+16]
    sub rcx,rdi
    xor eax,eax
    rep stosb
    jmp ux_result
ux_bad_exec:
    xor eax,eax
    xor edx,edx
    ret

; Position-independent state envelope, using only the target's write and exit.
ux_state:
    lea r15,[rel $+7]
ux_state_main:
%ifndef VOID_DISABLE_TUNE
    mov byte [r15+JT_OS],3
ux_tune_os equ $-1
%endif
    lea r13,[rel ux_line]
    lea r12,[rel ux_state_fail]
    xor ebp,ebp
    mov dword [r15+NS_EXIT_STATUS],0
ux_body_call:
    call $+5
    call ux_flush
%ifdef VOID_TUNE_TRACE
    ; Debug build only. Emit counters and costs, never code addresses.
    mov edi,2
    lea rsi,[r15+JT_BASE]
    mov edx,48
    mov eax,1
ux_trace_number equ $-4
    syscall
%ifdef VOID_SHAPE_TRACE
    ; Only the diagnostic shape build repurposes the final cost slot.
    mov rax,[r15+JT_ALT+16]
    mov [r15+JT_COST+24],rax
%endif
    lea rsi,[r15+JT_COST]
    mov edx,JT_SIZE-(JT_COST-JT_BASE)
    mov eax,1
ux_cost_number equ $-4
    syscall
%endif
    mov eax,[r15+NS_EXIT_STATUS]
    ret
ux_state_fail:
    mov edi,1
    mov eax,60
ux_exit_number equ $-4
    syscall
ux_line:
    ns_decimal ux_triplets,ux_flush
ux_flush:
    mov edx,ebp
    lea rsi,[r15+NS_BYTES+8]
ux_flush_fd:
    mov edi,1
.loop:
    test edx,edx
    jz .done
    mov eax,1
ux_flush_number equ $-4
    push rdx
    syscall
    pop rdx
    jc ux_state_fail
    test rax,rax
    jle ux_state_fail
    add rsi,rax
    sub edx,eax
    jmp .loop
.done:
    xor ebp,ebp
    ret
    ns_decimal_tables ux_triplets
ux_state_end:
%include "compiler/unix/state_object.inc"
generate_unix_state:
    push rbx
    push r12
    call init_codegen
    lea rdi,[ux_state]
    mov esi,ux_state_end-ux_state
    cmp qword [unix_target],3
    jb .object
%ifndef VOID_DISABLE_PREFIX_TABLE
    cmp byte [ns_has_long],0
    jne .copy
    sub esi,NS_PREFIX_BYTES
%endif
    jmp .copy
.object:
    mov esi,ux_state_object_end-ux_state
.copy:
    call write_template
%ifndef VOID_DISABLE_PREFIX_TABLE
    cmp byte [ns_has_long],0
    je .ready
    lea rsi,[code_buffer+ux_triplets-ux_state]
    call ns_build_prefix
.ready:
%endif
    cmp qword [unix_target],3
    jae .platform
    call ux_bind_state_object
.platform:
    test byte [unix_target],1
    jnz .payload
%ifndef VOID_DISABLE_TUNE
    mov byte [code_buffer+ux_tune_os-ux_state],4
%endif
%ifdef VOID_TUNE_TRACE
    mov dword [code_buffer+ux_trace_number-ux_state],0x2000004
    mov dword [code_buffer+ux_cost_number-ux_state],0x2000004
%endif
    mov edi,ux_exit_number-ux_state
    mov esi,0x2000001
    call patch_dword_at_offset
    mov edi,ux_flush_number-ux_state
    mov esi,0x2000004
    call patch_dword_at_offset
.payload:
    lea rdi,[ns_meta]
    mov esi,NS_RATES+4*NS_FIELDS
    call write_template
    call get_current_offset
    add rax,[ns_body]
    mov rsi,rax
    mov edi,ux_body_call+1-ux_state
    call patch_rel32_at_offset
    lea rdi,[ns_blob]
    mov rsi,[ns_length]
    call write_template
    call get_current_offset
    mov [ux_code_len],rax
    cmp qword [unix_target],3
    jb ux_export_state_object
    lea rsi,[rax+14+4095]      ; file prefix includes the call/exit entry
    and rsi,-4096
    sub rsi,14
    mov edi,3
    call patch_rel32_at_offset
    mov rax,[ns_group_bytes]
    add rax,NS_BYTES+8+65536+4095
    and rax,-4096
    mov [generated_zero_tail],rax
    xor r12d,r12d
    call ux_pack_executable
    pop r12
    pop rbx
    ret

section .bss
ux_rodata_offset resq 1
section .text
ux_table:
    mov rax,rdi
    or rax,rsi
    shr rax,32
    jnz ux_table_end
    test esi,esi
    jz ux_table_end
    mov eax,edi
    xor edx,edx
    div esi
    cmp eax,4096
    jae ux_table_end
    lea rcx,[rel $]
ux_table_disp equ $-4
    mov rdi,[rcx+rax*8]
    mov rax,[rcx+rax*8+8]
    sub rax,rdi
    imul rsi,rdi
    imul rax,rdx
    add rax,rsi
    ret
ux_table_end:

%ifdef VOID_UNIX_HOST
%include "compiler/unix/checked_ir.inc"
%endif
