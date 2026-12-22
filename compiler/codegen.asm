; Void Language Code Generator (x64 Assembly)
; Emits real machine code from the checked AST program representation.

%include "compiler/common/strings.asm"

BITS 64
DEFAULT REL

global generated_entry_offset
global generated_import_offset
global generated_import_size
global generate_code

extern statement_count

%define EXPR_NUMBER   1
%define EXPR_STRING   2
%define EXPR_VARIABLE 3
%define EXPR_BINARY   4
%define EXPR_CALL     5
%define EXPR_ARRAY    6
%define EXPR_INDEX    7
%define EXPR_LEN      8
%define EXPR_READ_FILE 9
%define EXPR_ARGC     10
%define EXPR_ARGV     11
%define EXPR_TO_FLOAT 12
%define EXPR_TO_INT   13
%define EXPR_SQRT     14
%define EXPR_ABS      15
%define EXPR_OK       16
%define EXPR_ERR      17
%define EXPR_IS_OK    18
%define EXPR_ERR_CODE 19
%define EXPR_TRY      20
%define EXPR_MAP_NEW  21
%define EXPR_MAP_HAS  22
%define EXPR_READ_LINE 23
%define EXPR_TUPLE    24
%define EXPR_VEC_NEW  25
%define EXPR_VEC_PUSH 26
%define EXPR_VEC_POP  27
%define EXPR_SLICE    28
%define EXPR_CHAR_AT  29
%define EXPR_INT_TO_STR 30
%define EXPR_STR_FIND 31
%define EXPR_FN_REF   32
%define EXPR_CLOSURE  33
%define EXPR_INDIRECT_CALL 34
%define EXPR_SMAP_NEW 35
%define EXPR_MEM_READ 36
%define EXPR_ADDR_OF  37
%define EXPR_DEREF    38
%define EXPR_TERNARY  39
%define EXPR_DLL_LOAD 40
%define EXPR_DLL_CALL 41
%define EXPR_FREE     42
%define EXPR_ARGS     43
%define EXPR_COPY     44
%define RT_INT_SLAB_FREE 17
%define EXPR_READ_LINE 23
%define EXPR_TUPLE    24

%define STMT_ASSIGN 1
%define STMT_PRINT  2
%define STMT_WHILE  3
%define STMT_IF     4
%define STMT_CALL   5
%define STMT_RETURN 6
%define STMT_FOR    7
%define STMT_BREAK  8
%define STMT_CONTINUE 9
%define STMT_INDEX_ASSIGN 10
%define STMT_WRITE_FILE 11
%define STMT_EXPR 12
%define STMT_LOAD_ENV 13
%define STMT_MEM_WRITE 14
%define STMT_DEREF_ASSIGN 15
%define STMT_WRITE_BYTES 16

; Program header layout (byte offsets, see compiler/parser.asm).
%define PROG_TOP_STATEMENT   32
%define PROG_STATEMENTS      40
%define PROG_EXPRS           48
%define PROG_PRINT_ITEMS     56
%define PROG_SYMBOL_COUNT    72
%define PROG_FUNCTION_COUNT  80
%define PROG_FUNCTION_BODIES 88
%define PROG_PARAM_STARTS    96
%define PROG_PARAM_COUNTS    104
%define PROG_PARAM_SLOTS     112
%define PROG_CALL_ARGS       120
%define PROG_CALL_ARG_COUNT  128
%define PROG_MAIN_FUNCTION   136
%define PROG_SYMBOL_SCOPE    144
%define PROG_SYMBOL_DATA     152
%define PROG_GLOBAL_DATA     160
%define PROG_LOOP_INFO       168
%define PROG_LOOP_INFO_COUNT 176
%define PROG_SYMBOL_OWNER    184
%define PROG_SYMBOL_TYPE     192
%define PROG_EXPR_TYPE       200
%define PROG_ARRAY_POOL      208

%define MAX_CALL_ARGS 12         ; 4 register slots + 8 stack slots

%define OP_ADD 1
%define OP_SUB 2
%define OP_MUL 3
%define OP_DIV 4
%define OP_EQ  5
%define OP_NE  6
%define OP_LT  7
%define OP_LE  8
%define OP_GT  9
%define OP_GE  10
%define OP_MOD 11
%define OP_BIT_AND 12
%define OP_BIT_OR 13
%define OP_BIT_XOR 14
%define OP_SHL 15
%define OP_SHR 16
%define OP_LOGAND 17
%define OP_LOGOR 18
%define OP_USHR 19

; The emitted program borrows no runtime: the only imports are the Windows
; kernel entry points needed to write to stdout and to terminate.
%define IMPORT_GETSTDHANDLE 1
%define IMPORT_WRITEFILE    2
%define IMPORT_EXITPROCESS  3
%define IMPORT_CREATEFILEA  4
%define IMPORT_READFILE     5
%define IMPORT_GETFILESIZE  6
%define IMPORT_CLOSEHANDLE  7
%define IMPORT_GETCMDLINE   8
%define IMPORT_LOADLIBRARYA 9
%define IMPORT_GETPROCADDRESS 10

%define IMPORT_COUNT 10

; Internal runtime routines emitted into every image (see emit_runtime_support).
%define RT_WRITE     0
%define RT_PRINT_INT 1
%define RT_PRINT_UINT 25
%define RT_EXIT      2
%define RT_PRINT_STR 3
%define RT_STRCMP    4
%define RT_ALLOC     5
%define RT_STRCAT    6
%define RT_READ_FILE  7
%define RT_WRITE_FILE 8
%define RT_ARGC       9
%define RT_ARG        10
%define RT_MAP_NEW    12
%define RT_MAP_SET    13
%define RT_MAP_GET    14
%define RT_READ_LINE  15
%define RT_PRINT_FLOAT 11

; 64 KiB of process-lifetime heap, reserved inside the writable data area.
%define HEAP_SIZE 65536
%define RT_STRCMP    4
%define RT_ALLOC     5
%define RT_STRCAT    6
%define RT_READ_FILE  7
%define RT_WRITE_FILE 8
%define RT_ARGC       9
%define RT_ARG        10
%define RT_MAP_NEW    12
%define RT_MAP_SET    13
%define RT_MAP_GET    14
%define RT_READ_LINE  15
%define RT_PRINT_FLOAT 11

; 64 KiB of process-lifetime heap, reserved inside the writable data area.
%define HEAP_SIZE 65536
%define RT_MARKER    0x1000

section .data
    image_base dq 0x0000000140000000

    kernel32_dll_name db "kernel32.dll", 0, 0
    import_name_getstdhandle db "GetStdHandle", 0
    import_name_writefile db "WriteFile", 0
    import_name_exitprocess db "ExitProcess", 0
    import_name_createfilea db "CreateFileA", 0
    import_name_readfile db "ReadFile", 0
    import_name_getfilesize db "GetFileSize", 0
    import_name_closehandle db "CloseHandle", 0
    import_name_getcmdline db "GetCommandLineA", 0
    import_name_loadlibrarya db "LoadLibraryA", 0
    import_name_getprocaddress db "GetProcAddress", 0

    ; Table-driven import list: the block builder below walks these two arrays.
    sse_opcodes db 0x58, 0x5C, 0x59, 0x5E
    setcc_opcodes db 0x92, 0x96, 0x97, 0x93, 0x94, 0x95
    import_name_ptrs dq import_name_getstdhandle, import_name_writefile, import_name_exitprocess, import_name_createfilea, import_name_readfile, import_name_getfilesize, import_name_closehandle, import_name_getcmdline, import_name_loadlibrarya, import_name_getprocaddress
    import_name_lens dq 12, 9, 11, 11, 8, 11, 11, 15, 12, 14


    fmt_newline_source db 10, 0

section .bss
    code_buffer resb 524288 + 4097*8 + 262144 + 8*63*24
    rodata_buffer resb 524288

    code_buffer_ptr resq 1
    rodata_buffer_ptr resq 1
    tern_else_patch resq 1
    tern_end_patch resq 1

    generated_entry_offset resq 1
    generated_import_offset resq 1
    generated_import_size resq 1
    frame_size_bytes resq 1
    code_end_offset resq 1

    current_program_ptr resq 1
    current_stmt_array_ptr resq 1
    current_expr_array_ptr resq 1
    current_print_items_ptr resq 1
    current_symbol_count resq 1

    ; Function / call plumbing.
    current_function_count resq 1
    current_function_bodies_ptr resq 1
    current_param_starts_ptr resq 1
    current_param_counts_ptr resq 1
    current_param_slots_ptr resq 1
    current_call_args_ptr resq 1
    current_main_function resq 1
    current_symbol_scope_ptr resq 1
    current_symbol_data_ptr resq 1
    current_global_data_size resq 1
    global_area_off resq 1
    heap_ptr_off resq 1
    heap_area_off resq 1
    current_loop_info_ptr resq 1
    current_symbol_owner_ptr resq 1
    current_symbol_type_ptr resq 1
    current_expr_type_ptr resq 1
    current_array_pool_ptr resq 1

    ; Loop context stack: break/continue sites are patched once the loop's exit and
    ; increment offsets are known.
    loop_depth resq 1
    loop_break_start resq 32
    loop_continue_start resq 32
    break_patch_count resq 1
    break_patch_pos resq 256
    break_patch_depth resq 256
    continue_patch_count resq 1
    continue_patch_pos resq 256
    continue_patch_depth resq 256
    current_codegen_function resq 1
    function_offsets resq 512
    call_site_count resq 1
    call_site_pos resq 16384
    call_site_func resq 16384

    data_patch_count resq 1
    data_patch_pos resq 16384
    data_patch_off resq 16384

    import_patch_count resq 1
    import_patch_pos resq 16384
    import_patch_kind resq 16384

    fmt_newline_off resq 1
    runtime_offsets resq 32
    import_entry_rvas resq 16
    import_ilt_off resq 1
    import_iat_off resq 1
    rt_patch_a resq 1
    rt_patch_b resq 1
    rt_patch_c resq 1
    rt_patch_d resq 1
    rt_patch_e resq 1
    rt_j9 resq 1
    rt_patch_b2 resq 1
    rt_j1 resq 1
    rt_j2 resq 1
    rt_j3 resq 1
    rt_j4 resq 1
    rt_j5 resq 1
    rt_j6 resq 1
    rt_j7 resq 1
    rt_j8 resq 1
    rt_loop_top resq 1

section .data
    ; depth -> hardware register id (rax rcx rdx r8 r9 r10 r11)
    register_stack db 0, 1, 2, 8, 9, 10, 11, 0

section .text

init_codegen:
    lea rax, [code_buffer]
    mov [code_buffer_ptr], rax
    lea rax, [rodata_buffer]
    mov [rodata_buffer_ptr], rax
    mov qword [generated_entry_offset], 0
    mov qword [generated_import_offset], 0
    mov qword [generated_import_size], 0
    mov qword [frame_size_bytes], 0
    mov qword [code_end_offset], 0
    mov qword [data_patch_count], 0
    mov qword [import_patch_count], 0
    mov qword [call_site_count], 0
    mov qword [current_codegen_function], -1
    mov qword [memo_entry_offset], -1
    mov qword [memo_cache_target],-1
    lea rdi,[memo_pure]
    xor eax,eax
    mov ecx,64
    rep stosq
    mov qword [fold_context],-1
    mov qword [fold_budget],1000000
    mov byte [fold_table_used],0
    mov qword [table_function],-1
    lea rdi,[aff_patch]
    mov ecx,512
    rep stosq
    lea rdi,[aff_pool]
    mov [aff_next],rdi
    mov dword [aff_count],0
    lea rdi,[aff_fast]
    mov ecx,64
    rep stosq
    lea rdi,[prefix_root]
    mov ecx,512
    rep stosq
    mov qword [rec_shared_unit], -1
    mov qword [loop_depth], 0
    mov qword [break_patch_count], 0
    mov qword [continue_patch_count], 0

    ; A call site must never be resolved against a stale offset.
    lea rdi, [function_offsets]
    xor rax, rax
    mov rcx, 512
    rep stosq
    ret

get_current_offset:
    lea rax, [code_buffer]
    mov rdx, [code_buffer_ptr]
    sub rdx, rax
    mov rax, rdx
    ret

get_rodata_offset:
    lea rax, [rodata_buffer]
    mov rdx, [rodata_buffer_ptr]
    sub rdx, rax
    mov rax, rdx
    ret

write_byte:
    mov rdx, [code_buffer_ptr]
    mov [rdx], al
    inc qword [code_buffer_ptr]
    ret

write_word:
    mov rdx, [code_buffer_ptr]
    mov [rdx], di
    add qword [code_buffer_ptr], 2
    ret

write_dword:
    mov rdx, [code_buffer_ptr]
    mov [rdx], edi
    add qword [code_buffer_ptr], 4
    ret

write_qword:
    mov rdx, [code_buffer_ptr]
    mov [rdx], rdi
    add qword [code_buffer_ptr], 8
    ret

write_template:
    push rdi
    push rsi
    push rcx

    mov rcx, rsi
    mov rsi, rdi
    mov rdi, [code_buffer_ptr]

.copy:
    test rcx, rcx
    jz .done
    mov al, [rsi]
    mov [rdi], al
    inc rsi
    inc rdi
    dec rcx
    jmp .copy

.done:
    mov [code_buffer_ptr], rdi
    pop rcx
    pop rsi
    pop rdi
    ret

patch_dword_at_offset:
    lea rax, [code_buffer]
    add rax, rdi
    mov [rax], esi
    ret

patch_qword_at_offset:
    lea rax, [code_buffer]
    add rax, rdi
    mov [rax], rsi
    ret

patch_rel32_at_offset:
    mov rax, rsi
    sub rax, rdi
    sub rax, 4
    mov esi, eax
    call patch_dword_at_offset
    ret

store_data_patch:
    push rbx
    mov rbx, [data_patch_count]
    mov [data_patch_pos + rbx*8], rdi
    mov [data_patch_off + rbx*8], rsi
    inc qword [data_patch_count]
    pop rbx
    ret

store_import_patch:
    push rbx
    mov rbx, [import_patch_count]
    mov [import_patch_pos + rbx*8], rdi
    mov [import_patch_kind + rbx*8], rsi
    inc qword [import_patch_count]
    pop rbx
    ret

append_rodata_string:
    push rbx
    push r12

    mov r12, rdi
    call get_rodata_offset
    mov rbx, rax

    mov rdi, [rodata_buffer_ptr]
    mov rsi, r12
    call strcpy

    mov rdi, r12
    call strlen
    inc rax
    add [rodata_buffer_ptr], rax

    mov rax, rbx
    pop r12
    pop rbx
    ret

prepare_builtin_rodata:
    lea rdi, [fmt_newline_source]
    call append_rodata_string
    mov [fmt_newline_off], rax

    ; The newline used by the runtime is reserved as a patchable rodata reference.
    ret

get_stmt_ptr_codegen:
    mov rax, rdi
    lea rax, [rax + rax*4]
    shl rax, 3
    add rax, [current_stmt_array_ptr]
    ret

get_expr_ptr_codegen:
    mov rax, rdi
    shl rax, 5
    add rax, [current_expr_array_ptr]
    ret

get_symbol_slot_disp32:
    mov rax, rdi
    inc rax
    shl rax, 3
    neg rax
    ret

compute_frame_size:
    mov rax, [current_symbol_count]
    shl rax, 3
    add rax, 32
    add rax, 15
    and rax, -16
    mov [frame_size_bytes], rax
    call t23_adjust_frame_size
    ret

emit_push_rbp:
    mov al, 0x55
    call write_byte
    ret

emit_mov_rbp_rsp:
    mov al, 0x48
    call write_byte
    mov al, 0x89
    call write_byte
    mov al, 0xE5
    call write_byte
    ret

emit_sub_rsp_imm32:
    mov al, 0x48
    call write_byte
    mov al, 0x81
    call write_byte
    mov al, 0xEC
    call write_byte
    call write_dword
    ret

emit_push_rax:
    mov al, 0x50
    call write_byte
    ret

emit_pop_rcx:
    mov al, 0x59
    call write_byte
    ret

emit_mov_rax_imm64:
    mov al, 0x48
    call write_byte
    mov al, 0xB8
    call write_byte
    call write_qword
    ret

emit_mov_rax_imm64_patch:
    mov al, 0x48
    call write_byte
    mov al, 0xB8
    call write_byte
    call get_current_offset
    mov rsi, rdi
    mov rdi, rax
    call store_data_patch
    xor rdi, rdi
    call write_qword
    ret

emit_mov_rcx_imm64_patch:
    mov al, 0x48
    call write_byte
    mov al, 0xB9
    call write_byte
    call get_current_offset
    mov rsi, rdi
    mov rdi, rax
    call store_data_patch
    xor rdi, rdi
    call write_qword
    ret

emit_mov_rdx_imm64_patch:
    mov al, 0x48
    call write_byte
    mov al, 0xBA
    call write_byte
    call get_current_offset
    mov rsi, rdi
    mov rdi, rax
    call store_data_patch
    xor rdi, rdi
    call write_qword
    ret

emit_mov_rax_imm64_import_patch:
    mov al, 0x48
    call write_byte
    mov al, 0xB8
    call write_byte
    call get_current_offset
    mov rsi, rdi
    mov rdi, rax
    call store_import_patch
    xor rdi, rdi
    call write_qword
    ret

emit_mov_rax_from_rbp_disp32:
    mov al, 0x48
    call write_byte
emit_mov_eax_from_rbp_disp32:
    mov al, 0x8B
    call write_byte
    mov al, 0x85
    call write_byte
    call write_dword
    ret

emit_mov_rbp_disp32_from_rax:
    mov al, 0x48
    call write_byte
    mov al, 0x89
    call write_byte
    mov al, 0x85
    call write_byte
    call write_dword
    ret

emit_mov_rbp_disp32_imm32_zero:
    mov al, 0x48
    call write_byte
    mov al, 0xC7
    call write_byte
    mov al, 0x85
    call write_byte
    call write_dword
    xor rdi, rdi
    call write_dword
    ret

emit_mov_rdx_rax:
    mov al, 0x48
    call write_byte
    mov al, 0x89
    call write_byte
    mov al, 0xC2
    call write_byte
    ret

emit_mov_rdx_rcx:
    mov al, 0x48
    call write_byte
    mov al, 0x89
    call write_byte
    mov al, 0xCA
    call write_byte
    ret

emit_mov_rax_rdx:
    mov al, 0x48
    call write_byte
    mov al, 0x89
    call write_byte
    mov al, 0xD0
    call write_byte
    ret

emit_mov_r8_rax:
    mov al, 0x49
    call write_byte
    mov al, 0x89
    call write_byte
    mov al, 0xC0
    call write_byte
    ret

emit_mov_rax_rcx:
    mov al, 0x48
    call write_byte
    mov al, 0x89
    call write_byte
    mov al, 0xC8
    call write_byte
    ret

emit_add_rax_rcx:
    mov al, 0x48
    call write_byte
    mov al, 0x01
    call write_byte
    mov al, 0xC8
    call write_byte
    ret

emit_sub_rdx_rax:
    mov al, 0x48
    call write_byte
    mov al, 0x29
    call write_byte
    mov al, 0xC2
    call write_byte
    ret

emit_imul_rax_rcx:
    mov al, 0x48
    call write_byte
    mov al, 0x0F
    call write_byte
    mov al, 0xAF
    call write_byte
    mov al, 0xC1
    call write_byte
    ret

emit_cqo:
    mov al, 0x48
    call write_byte
    mov al, 0x99
    call write_byte
    ret

emit_idiv_r8:
    mov al, 0x49
    call write_byte
    mov al, 0xF7
    call write_byte
    mov al, 0xF8
    call write_byte
    ret

emit_cmp_rcx_rax:
    mov al, 0x48
    call write_byte
    mov al, 0x39
    call write_byte
    mov al, 0xC1
    call write_byte
    ret

emit_setcc_al:
    mov al, 0x0F
    call write_byte
    mov al, dil
    call write_byte
    mov al, 0xC0
    call write_byte
    ret

emit_movzx_rax_al:
    mov al, 0x48
    call write_byte
    mov al, 0x0F
    call write_byte
    mov al, 0xB6
    call write_byte
    mov al, 0xC0
    call write_byte
    ret

emit_test_rax_rax:
    mov al, 0x48
    call write_byte
    mov al, 0x85
    call write_byte
    mov al, 0xC0
    call write_byte
    ret

emit_jz_placeholder:
    mov al, 0x0F
    call write_byte
    mov al, 0x84
    call write_byte
    call get_current_offset
    push rax
    xor rdi, rdi
    call write_dword
    pop rax
    ret

emit_jge_placeholder:
    mov al, 0x0F
    call write_byte
    mov al, 0x8D
    call write_byte
    call get_current_offset
    push rax
    xor rdi, rdi
    call write_dword
    pop rax
    ret

emit_jmp_placeholder:
    mov al, 0xE9
    call write_byte
    call get_current_offset
    push rax
    xor rdi, rdi
    call write_dword
    pop rax
    ret

emit_call_qword_ptr_rax:
    mov al, 0xFF
    call write_byte
    mov al, 0x10
    call write_byte
    ret

emit_xor_ecx_ecx:
    mov al, 0x31
    call write_byte
    mov al, 0xC9
    call write_byte
    ret

emit_xor_rax_rax:
    mov al, 0x48
    call write_byte
    mov al, 0x31
    call write_byte
    mov al, 0xC0
    call write_byte
    ret

emit_leave_ret:
    mov al, 0xC9
    call write_byte
    mov al, 0xC3
    call write_byte
    ret

; Store a parameter register into its stack slot. rdi = rbp displacement.
emit_mov_rbp_disp32_from_rcx:
    mov al, 0x48
    call write_byte
    mov al, 0x89
    call write_byte
    mov al, 0x8D
    call write_byte
    call write_dword
    ret

emit_mov_rbp_disp32_from_rdx:
    mov al, 0x48
    call write_byte
    mov al, 0x89
    call write_byte
    mov al, 0x95
    call write_byte
    call write_dword
    ret

emit_mov_rbp_disp32_from_r8:
    mov al, 0x4C
    call write_byte
    mov al, 0x89
    call write_byte
    mov al, 0x85
    call write_byte
    call write_dword
    ret

emit_mov_rbp_disp32_from_r9:
    mov al, 0x4C
    call write_byte
    mov al, 0x89
    call write_byte
    mov al, 0x8D
    call write_byte
    call write_dword
    ret

emit_mov_rsp_disp32_from_rax:
    mov al, 0x48
    call write_byte
    mov al, 0x89
    call write_byte
    mov al, 0x84
    call write_byte
    mov al, 0x24
    call write_byte
    call write_dword
    ret

emit_mov_rcx_imm64:
    mov al, 0x48
    call write_byte
    mov al, 0xB9
    call write_byte
    call write_qword
    ret

emit_mov_rdx_imm64:
    mov al, 0x48
    call write_byte
    mov al, 0xBA
    call write_byte
    call write_qword
    ret

; lea r9, [rbp + disp8]   (rdi = disp8)
emit_lea_r9_rbp_disp8:
    mov al, 0x4C
    call write_byte
    mov al, 0x8D
    call write_byte
    mov al, 0x4D
    call write_byte
    mov al, dil
    call write_byte
    ret

emit_mov_r11_imm64:
    mov al, 0x49
    call write_byte
    mov al, 0xBB
    call write_byte
    call write_qword
    ret

emit_imul_rax_r11:
    mov al, 0x49
    call write_byte
    mov al, 0x0F
    call write_byte
    mov al, 0xAF
    call write_byte
    mov al, 0xC3
    call write_byte
    ret

emit_and_rax_imm8:
    mov al, 0x48
    call write_byte
    mov al, 0x83
    call write_byte
    mov al, 0xE0
    call write_byte
    mov al, dil
    call write_byte
    ret

emit_add_r11_r9:
    mov al, 0x4D
    call write_byte
    mov al, 0x01
    call write_byte
    mov al, 0xCB
    call write_byte
    ret

emit_and_r11_imm8:
    mov al, 0x49
    call write_byte
    mov al, 0x83
    call write_byte
    mov al, 0xE3
    call write_byte
    mov al, dil
    call write_byte
    ret

emit_cmp_rax_imm32:
    mov al, 0x48
    call write_byte
    mov al, 0x3D
    call write_byte
    call write_dword
    ret

emit_mov_r11_from_rbp_disp32:
    mov al, 0x4C
    call write_byte
    mov al, 0x8B
    call write_byte
    mov al, 0x9D
    call write_byte
    call write_dword
    ret

emit_cmp_dword_rbp_imm8:
    ; cmp dword [rbp + disp8], imm8   (rdi = disp8, sil = imm8)
    mov al, 0x83
    call write_byte
    mov al, 0x7D
    call write_byte
    mov al, dil
    call write_byte
    mov al, sil
    call write_byte
    ret

emit_mov_al_ptr_rax_rcx:
    mov al, 0x8A
    call write_byte
    mov al, 0x04
    call write_byte
    mov al, 0x08
    call write_byte
    ret

emit_cmp_al_imm8:
    mov al, 0x3C
    call write_byte
    mov al, dil
    call write_byte
    ret

emit_xor_r8_r8:
    mov al, 0x4D
    call write_byte
    mov al, 0x31
    call write_byte
    mov al, 0xC0
    call write_byte
    ret

emit_xor_r9_r9:
    mov al, 0x4D
    call write_byte
    mov al, 0x31
    call write_byte
    mov al, 0xC9
    call write_byte
    ret

emit_xor_edx_edx:
    mov al, 0x31
    call write_byte
    mov al, 0xD2
    call write_byte
    ret

; lea rdi, [rbp + disp8]  (disp8 is emitted from dil)
emit_lea_rdi_rbp_disp8:
    mov al, 0x48
    call write_byte
    mov al, 0x8D
    call write_byte
    mov al, 0x7D
    call write_byte
    mov al, dil
    call write_byte
    ret

; lea r9, [rbp - 24]
emit_lea_r9_rbp_minus24:
    mov al, 0x4C
    call write_byte
    mov al, 0x8D
    call write_byte
    mov al, 0x4D
    call write_byte
    mov al, 0xE8
    call write_byte
    ret

; mov dword [rsp+32], 0   (fifth argument slot / lpOverlapped)
emit_zero_rsp_32:
    ; mov qword [rsp + 32], 0  ->  48 C7 84 24 20 00 00 00 00 00 00 00
    mov al, 0x48
    call write_byte
    mov al, 0xC7
    call write_byte
    mov al, 0x84              ; mod=10 (disp32)
    call write_byte
    mov al, 0x24              ; SIB: base=rsp, no index
    call write_byte
    mov rdi, 32
    call write_dword          ; disp32 = 32
    xor rdi, rdi
    call write_dword          ; imm32 = 0
    ret

emit_mov_r10d_10:
    mov al, 0x41
    call write_byte
    mov al, 0xBA
    call write_byte
    mov al, 10
    call write_byte
    mov al, 0
    call write_byte
    mov al, 0
    call write_byte
    mov al, 0
    call write_byte
    ret

emit_mov_r9d_1:
    mov al, 0x41
    call write_byte
    mov al, 0xB9
    call write_byte
    mov al, 1
    call write_byte
    mov al, 0
    call write_byte
    mov al, 0
    call write_byte
    mov al, 0
    call write_byte
    ret

emit_add_dl_30:
    mov al, 0x80
    call write_byte
    mov al, 0xC2
    call write_byte
    mov al, 0x30
    call write_byte
    ret

emit_dec_rdi:
    mov al, 0x48
    call write_byte
    mov al, 0xFF
    call write_byte
    mov al, 0xCF
    call write_byte
    ret

emit_inc_r8:
    mov al, 0x49
    call write_byte
    mov al, 0xFF
    call write_byte
    mov al, 0xC0
    call write_byte
    ret

emit_mov_ptr_rdi_dl:
    mov al, 0x88
    call write_byte
    mov al, 0x17
    call write_byte
    ret

emit_mov_byte_ptr_rdi_minus:
    mov al, 0xC6
    call write_byte
    mov al, 0x07
    call write_byte
    mov al, 0x2D
    call write_byte
    ret

; add/sub qword [rax], imm32
emit_add_qword_ptr_rax_imm32:
    mov al, 0x48
    call write_byte
    mov al, 0x81
    call write_byte
    mov al, 0x00
    call write_byte
    call write_dword
    ret

emit_sub_qword_ptr_rax_imm32:
    mov al, 0x48
    call write_byte
    mov al, 0x81
    call write_byte
    mov al, 0x28
    call write_byte
    call write_dword
    ret

; add/sub qword [rbp+disp32], imm32  (rdi = disp, rsi = immediate)
emit_add_qword_rbp_imm32:
    mov al, 0x48
    call write_byte
    mov al, 0x81
    call write_byte
    mov al, 0x85
    call write_byte
    call write_dword
    mov rdi, rsi
    call write_dword
    ret

emit_sub_qword_rbp_imm32:
    mov al, 0x48
    call write_byte
    mov al, 0x81
    call write_byte
    mov al, 0xAD
    call write_byte
    call write_dword
    mov rdi, rsi
    call write_dword
    ret

; --- strength reduction helpers -------------------------------------------
emit_mov_rcx_rax:
    mov al, 0x48
    call write_byte
    mov al, 0x89
    call write_byte
    mov al, 0xC1
    call write_byte
    ret

emit_mov_rax_rcx_reg:
    mov al, 0x48
    call write_byte
    mov al, 0x89
    call write_byte
    mov al, 0xC8
    call write_byte
    ret

div_product:
    imul rdx
div_correct:
    add rdx,rcx
div_shift:
    sar rdx,17
div_truncate:
    mov rax,rcx
    shr rax,63
    add rax,rdx
div_bias:
    sar rax,63
    shr rax,17
div_power:
    add rax,rcx
    sar rax,17
div_end:

emit_imul_rax_rdx:
    mov al, 0x48
    call write_byte
    mov al, 0x0F
    call write_byte
    mov al, 0xAF
    call write_byte
    mov al, 0xC2
    call write_byte
    ret

emit_sub_rcx_rax:
    mov al, 0x48
    call write_byte
    mov al, 0x29
    call write_byte
    mov al, 0xC1
    call write_byte
    ret

emit_mov_al_ptr_rcx:
    mov al, 0x8A
    call write_byte
    mov al, 0x01
    call write_byte
    ret

emit_cmp_al_ptr_rdx:
    mov al, 0x3A
    call write_byte
    mov al, 0x02
    call write_byte
    ret

emit_test_al_al:
    mov al, 0x84
    call write_byte
    mov al, 0xC0
    call write_byte
    ret

emit_inc_rcx:
    mov al, 0x48
    call write_byte
    mov al, 0xFF
    call write_byte
    mov al, 0xC1
    call write_byte
    ret

emit_inc_rdx:
    mov al, 0x48
    call write_byte
    mov al, 0xFF
    call write_byte
    mov al, 0xC2
    call write_byte
    ret

emit_xor_rax_imm1:
    mov al, 0x48
    call write_byte
    mov al, 0x83
    call write_byte
    mov al, 0xF0
    call write_byte
    mov al, 0x01
    call write_byte
    ret

emit_inc_rax:
    mov al, 0x48
    call write_byte
    mov al, 0xFF
    call write_byte
    mov al, 0xC0
    call write_byte
    ret

emit_xor_r10_r10:
    mov al, 0x4D
    call write_byte
    mov al, 0x31
    call write_byte
    mov al, 0xD2
    call write_byte
    ret

emit_xor_r11_r11:
    mov al, 0x4D
    call write_byte
    mov al, 0x31
    call write_byte
    mov al, 0xDB
    call write_byte
    ret

emit_inc_r10:
    mov al, 0x49
    call write_byte
    mov al, 0xFF
    call write_byte
    mov al, 0xC2
    call write_byte
    ret

emit_inc_r11:
    mov al, 0x49
    call write_byte
    mov al, 0xFF
    call write_byte
    mov al, 0xC3
    call write_byte
    ret

    mov al, 0x49
    call write_byte
    mov al, 0x89
    call write_byte
    mov al, 0xC3
    call write_byte
    ret

emit_mov_rax_r11:
    mov al, 0x4C
    call write_byte
    mov al, 0x89
    call write_byte
    mov al, 0xD8
    call write_byte
    ret

emit_add_rax_r11:
    mov al, 0x4C
    call write_byte
    mov al, 0x01
    call write_byte
    mov al, 0xD8
    call write_byte
    ret

emit_mov_ptr_rax_rcx:
    mov al, 0x48
    call write_byte
    mov al, 0x89
    call write_byte
    mov al, 0x08
    call write_byte
    ret

emit_mov_rcx_ptr_rax:
    mov al, 0x48
    call write_byte
    mov al, 0x8B
    call write_byte
    mov al, 0x08
    call write_byte
    ret

emit_mov_r11_rcx:
    mov al, 0x49
    call write_byte
    mov al, 0x89
    call write_byte
    mov al, 0xCB
    call write_byte
    ret

emit_mov_rbp_disp32_from_r10:
    mov al, 0x4C
    call write_byte
    mov al, 0x89
    call write_byte
    mov al, 0x95
    call write_byte
    call write_dword
    ret

emit_add_rax_rdx:
    mov al, 0x48
    call write_byte
    mov al, 0x01
    call write_byte
    mov al, 0xD0
    call write_byte
    ret

emit_mov_rcx_rsp_ptr:
    mov al, 0x48
    call write_byte
    mov al, 0x8B
    call write_byte
    mov al, 0x0C
    call write_byte
    mov al, 0x24
    call write_byte
    ret

emit_mov_ptr_rax_imm32:
    mov al, 0x48
    call write_byte
    mov al, 0xC7
    call write_byte
    mov al, 0x00
    call write_byte
    call write_dword
    ret

; mov [rcx + disp32], rax
emit_mov_ptr_rcx_rax_disp32:
    mov al, 0x48
    call write_byte
    mov al, 0x89
    call write_byte
    mov al, 0x81
    call write_byte
    call write_dword
    ret

emit_add_rdx_imm8:
    mov al, 0x48
    call write_byte
    mov al, 0x83
    call write_byte
    mov al, 0xC2
    call write_byte
    mov al, dil
    call write_byte
    ret

; mov rax, [rdx + rcx*8]
emit_load_indexed_rax:
    mov al, 0x48
    call write_byte
    mov al, 0x8B
    call write_byte
    mov al, 0x04
    call write_byte
    mov al, 0xCA
    call write_byte
    ret

; mov [rdx + rcx*8], rax
emit_store_indexed_rax:
    mov al, 0x48
    call write_byte
    mov al, 0x89
    call write_byte
    mov al, 0x04
    call write_byte
    mov al, 0xCA
    call write_byte
    ret

; cmp rcx, [rdx]
emit_and_rax_rcx:
    mov al, 0x48
    call write_byte
    mov al, 0x21
    call write_byte
    mov al, 0xC8
    call write_byte
    ret

emit_or_rax_rcx:
    mov al, 0x48
    call write_byte
    mov al, 0x09
    call write_byte
    mov al, 0xC8
    call write_byte
    ret

emit_xor_rax_rcx:
    mov al, 0x48
    call write_byte
    mov al, 0x31
    call write_byte
    mov al, 0xC8
    call write_byte
    ret

emit_cmp_rcx_ptr_rdx:
    mov al, 0x48
    call write_byte
    mov al, 0x3B
    call write_byte
    mov al, 0x0A
    call write_byte
    ret

emit_ja_placeholder:
    mov al, 0x0F
    call write_byte
    mov al, 0x87
    call write_byte
    call get_current_offset
    push rax
    xor rdi, rdi
    call write_dword
    pop rax
    ret

emit_jl_placeholder:
    mov al, 0x0F
    call write_byte
    mov al, 0x8C
    call write_byte
    call get_current_offset
    push rax
    xor rdi, rdi
    call write_dword
    pop rax
    ret

; bounds violation -> exit(1)
emit_bounds_fail:
    mov rdi, 1
    call emit_mov_rcx_imm64
    mov rdi, RT_EXIT
    call emit_call_runtime
    ret

; mov dword [rsp + disp32], imm32   (rdi = disp, rsi = value)
emit_mov_r8_imm32:
    mov al, 0x49
    call write_byte
    mov al, 0xC7
    call write_byte
    mov al, 0xC0
    call write_byte
    call write_dword
    ret

emit_mov_r9_imm32:
    mov al, 0x49
    call write_byte
    mov al, 0xC7
    call write_byte
    mov al, 0xC1
    call write_byte
    call write_dword
    ret

; mov qword [rsp + disp32], imm32   (rdi = disp, rsi = value)
emit_mov_rsp_disp32_imm32:
    mov al, 0x48
    call write_byte
    mov al, 0xC7
    call write_byte
    mov al, 0x84              ; mod=10 -> disp32
    call write_byte
    mov al, 0x24              ; SIB base=rsp
    call write_byte
    call write_dword          ; writes edi (disp)
    mov rdi, rsi
    call write_dword          ; writes edi (imm32)
    ret

; cmp byte [rax], imm8   (rdi = imm8)
emit_cmp_byte_ptr_rax_imm:
    mov al, 0x80
    call write_byte
    mov al, 0x38
    call write_byte
    mov al, dil
    call write_byte
    ret

emit_cmp_r10_ptr_rbp:
    mov al, 0x4C
    call write_byte
    mov al, 0x3B
    call write_byte
    mov al, 0x95
    call write_byte
    call write_dword
    ret

; ---------- xmm helpers (float values travel in GP registers as raw bits) ----------
emit_movq_xmm0_rax:
    mov al, 0x66
    call write_byte
    mov al, 0x48
    call write_byte
    mov al, 0x0F
    call write_byte
    mov al, 0x6E
    call write_byte
    mov al, 0xC0
    call write_byte
    ret

emit_movq_xmm1_rax:
    mov al, 0x66
    call write_byte
    mov al, 0x48
    call write_byte
    mov al, 0x0F
    call write_byte
    mov al, 0x6E
    call write_byte
    mov al, 0xC8
    call write_byte
    ret

emit_movq_xmm0_rcx:
    mov al, 0x66
    call write_byte
    mov al, 0x48
    call write_byte
    mov al, 0x0F
    call write_byte
    mov al, 0x6E
    call write_byte
    mov al, 0xC1
    call write_byte
    ret

emit_movq_rax_xmm0:
    mov al, 0x66
    call write_byte
    mov al, 0x48
    call write_byte
    mov al, 0x0F
    call write_byte
    mov al, 0x7E
    call write_byte
    mov al, 0xC0
    call write_byte
    ret

emit_cvtsi2sd_xmm0_rax:
    mov al, 0xF2
    call write_byte
    mov al, 0x48
    call write_byte
    mov al, 0x0F
    call write_byte
    mov al, 0x2A
    call write_byte
    mov al, 0xC0
    call write_byte
    ret

emit_cvtsi2sd_xmm1_rax:
    mov al, 0xF2
    call write_byte
    mov al, 0x48
    call write_byte
    mov al, 0x0F
    call write_byte
    mov al, 0x2A
    call write_byte
    mov al, 0xC8
    call write_byte
    ret

emit_cvtsi2sd_xmm2_rax:
    mov al, 0xF2
    call write_byte
    mov al, 0x48
    call write_byte
    mov al, 0x0F
    call write_byte
    mov al, 0x2A
    call write_byte
    mov al, 0xD0
    call write_byte
    ret

emit_cvttsd2si_rax_xmm0:
    mov al, 0xF2
    call write_byte
    mov al, 0x48
    call write_byte
    mov al, 0x0F
    call write_byte
    mov al, 0x2C
    call write_byte
    mov al, 0xC0
    call write_byte
    ret

; rdi selects the operation: 0 = add, 1 = sub, 2 = mul, 3 = div
emit_sse_op:
    mov al, 0xF2
    call write_byte
    mov al, 0x0F
    call write_byte
    lea rax, [sse_opcodes]
    mov al, [rax + rdi]
    call write_byte
    mov al, 0xC1                        ; xmm0 op xmm1
    call write_byte
    ret

; mov rdx, imm32 (sign-extended zero)
emit_mov_rdx_imm32:
    mov al, 0x48
    call write_byte
    mov al, 0xC7
    call write_byte
    mov al, 0xC2
    call write_byte
    call write_dword
    ret

emit_jns_placeholder:
    mov al, 0x0F
    call write_byte
    mov al, 0x89
    call write_byte
    call get_current_offset
    push rax
    xor rdi, rdi
    call write_dword
    pop rax
    ret

; cmp rax, rcx
emit_shl_rax_cl:
    mov al, 0x48
    call write_byte
    mov al, 0xD3
    call write_byte
    mov al, 0xE0
    call write_byte
    ret

emit_shr_rax_cl:
    mov al, 0x48
    call write_byte
    mov al, 0xD3
    call write_byte
    mov al, 0xE8
    call write_byte
    ret

emit_sar_rax_cl:
    mov al, 0x48
    call write_byte
    mov al, 0xD3
    call write_byte
    mov al, 0xF8
    call write_byte
    ret

emit_cmp_rax_rcx:
    mov al, 0x48
    call write_byte
    mov al, 0x39
    call write_byte
    mov al, 0xC8
    call write_byte
    ret

; div rcx  (rax = quotient, rdx = remainder)
emit_div_rcx:
    mov al, 0x48
    call write_byte
    mov al, 0xF7
    call write_byte
    mov al, 0xF1
    call write_byte
    ret

; lea rcx, [rbp + disp8]  (rdi = signed disp8)
emit_lea_rcx_rbp_disp8:
    mov al, 0x48
    call write_byte
    mov al, 0x8D
    call write_byte
    mov al, 0x4D
    call write_byte
    mov al, dil
    call write_byte
    ret

; mov byte [rbp + disp8], imm8   (rdi = disp8, rsi = imm8)
emit_mov_byte_rbp_disp8_imm8:
    mov al, 0xC6
    call write_byte
    mov al, 0x45
    call write_byte
    mov al, dil
    call write_byte
    mov al, sil
    call write_byte
    ret

; ucomisd xmm0, xmm1
emit_ucomisd_xmm0_xmm1:
    mov al, 0x66
    call write_byte
    mov al, 0x0F
    call write_byte
    mov al, 0x2E
    call write_byte
    mov al, 0xC1
    call write_byte
    ret

; setcc al where rdi selects: 0 setb, 1 setbe, 2 seta, 3 setae, 4 sete, 5 setne
emit_setcc_al_by_code:
    mov al, 0x0F
    call write_byte
    lea rax, [setcc_opcodes]
    mov al, [rax + rdi]
    call write_byte
    mov al, 0xC0
    call write_byte
    mov al, 0x0F                       ; movzx eax, al
    call write_byte
    mov al, 0xB6
    call write_byte
    mov al, 0xC0
    call write_byte
    ret

; sqrtsd xmm0, xmm1
emit_sqrtsd_xmm0_xmm1:
    mov al, 0xF2
    call write_byte
    mov al, 0x0F
    call write_byte
    mov al, 0x51
    call write_byte
    mov al, 0xC1
    call write_byte
    ret

emit_neg_rax:
    mov al, 0x48
    call write_byte
    mov al, 0xF7
    call write_byte
    mov al, 0xD8
    call write_byte
    ret

; mov r10, [rbp + disp32]   (rdi = disp)
emit_mov_r10_from_rbp_disp32:
    mov al, 0x4C
    call write_byte
    mov al, 0x8B
    call write_byte
    mov al, 0x95
    call write_byte
    call write_dword
    ret

; mov r8, [rbp + disp32]   (rdi = disp)
emit_mov_r8_from_rbp_disp32:
    mov al, 0x4C
    call write_byte
    mov al, 0x8B
    call write_byte
    mov al, 0x85
    call write_byte
    call write_dword
    ret

emit_mov_ptr_rax_off8_imm32:
    mov al, 0x48
    call write_byte
    mov al, 0xC7
    call write_byte
    mov al, 0x40
    call write_byte
    mov al, 0x08
    call write_byte
    call write_dword
    ret

emit_cmp_r9_imm32:
    mov al, 0x49
    call write_byte
    mov al, 0x81
    call write_byte
    mov al, 0xF9
    call write_byte
    call write_dword
    ret

emit_cmp_rcx_minus1:
    mov al, 0x48
    call write_byte
    mov al, 0x83
    call write_byte
    mov al, 0xF9
    call write_byte
    mov al, 0xFF
    call write_byte
    ret

emit_cmp_r10_rcx:
    mov al, 0x49
    call write_byte
    mov al, 0x39
    call write_byte
    mov al, 0xCA
    call write_byte
    ret

emit_mov_r8_1:
    mov al, 0x49
    call write_byte
    mov al, 0xC7
    call write_byte
    mov al, 0xC0
    call write_byte
    mov al, 0x01
    call write_byte
    mov al, 0x00
    call write_byte
    mov al, 0x00
    call write_byte
    mov al, 0x00
    call write_byte
    ret

emit_mov_rax_r8:
    mov al, 0x4C
    call write_byte
    mov al, 0x89
    call write_byte
    mov al, 0xC0
    call write_byte
    ret

emit_mov_r9_1:
    mov al, 0x49
    call write_byte
    mov al, 0xC7
    call write_byte
    mov al, 0xC1
    call write_byte
    mov al, 0x01
    call write_byte
    mov al, 0x00
    call write_byte
    mov al, 0x00
    call write_byte
    mov al, 0x00
    call write_byte
    ret

emit_mov_r9_zero:
    mov al, 0x4D
    call write_byte
    mov al, 0x31
    call write_byte
    mov al, 0xC9
    call write_byte
    ret

emit_inc_r9:
    mov al, 0x49
    call write_byte
    mov al, 0xFF
    call write_byte
    mov al, 0xC1
    call write_byte
    ret

emit_mov_r10_ptr_rax:
    mov al, 0x4C
    call write_byte
    mov al, 0x8B
    call write_byte
    mov al, 0x10
    call write_byte
    ret

emit_mov_r11_r9:
    mov al, 0x4D
    call write_byte
    mov al, 0x89
    call write_byte
    mov al, 0xCB
    call write_byte
    ret

emit_shl_r11_4:
    mov al, 0x49
    call write_byte
    mov al, 0xC1
    call write_byte
    mov al, 0xE3
    call write_byte
    mov al, 0x04
    call write_byte
    ret

emit_add_r11_16:
    mov al, 0x49
    call write_byte
    mov al, 0x83
    call write_byte
    mov al, 0xC3
    call write_byte
    mov al, 0x10
    call write_byte
    ret

emit_mov_ptr_rax_r10:
    mov al, 0x4C
    call write_byte
    mov al, 0x89
    call write_byte
    mov al, 0x10
    call write_byte
    ret

emit_mov_ptr_rax_off8_r10:
    mov al, 0x4C
    call write_byte
    mov al, 0x89
    call write_byte
    mov al, 0x50
    call write_byte
    mov al, 0x08
    call write_byte
    ret

emit_mov_rax_ptr_rax:
    mov al, 0x48
    call write_byte
    mov al, 0x8B
    call write_byte
    mov al, 0x00
    call write_byte
    ret

emit_mov_rax_ptr_rax_off8:
    mov al, 0x48
    call write_byte
    mov al, 0x8B
    call write_byte
    mov al, 0x40
    call write_byte
    mov al, 0x08
    call write_byte
    ret

emit_cmp_r10_minus1:
    mov al, 0x49
    call write_byte
    mov al, 0x83
    call write_byte
    mov al, 0xFA
    call write_byte
    mov al, 0xFF
    call write_byte
    ret

emit_mov_r10_minus1:
    mov al, 0x49
    call write_byte
    mov al, 0xC7
    call write_byte
    mov al, 0xC2
    call write_byte
    mov al, 0xFF
    call write_byte
    mov al, 0xFF
    call write_byte
    mov al, 0xFF
    call write_byte
    mov al, 0xFF
    call write_byte
    ret

emit_cmp_r10_r11:
    mov al, 0x4D
    call write_byte
    mov al, 0x39
    call write_byte
    mov al, 0xDA
    call write_byte
    ret

emit_add_qword_rax_off8_1:
    mov al, 0x48
    call write_byte
    mov al, 0x83
    call write_byte
    mov al, 0x40
    call write_byte
    mov al, 0x08
    call write_byte
    mov al, 0x01
    call write_byte
    ret

emit_cmp_byte_ptr_rax_zero:
    mov al, 0x80
    call write_byte
    mov al, 0x38
    call write_byte
    mov al, 0x00
    call write_byte
    ret

emit_mov_rax_r10:
    mov al, 0x4C
    call write_byte
    mov al, 0x89
    call write_byte
    mov al, 0xD0
    call write_byte
    ret

emit_cmp_rax_minus1:
    mov al, 0x48
    call write_byte
    mov al, 0x83
    call write_byte
    mov al, 0xF8
    call write_byte
    mov al, 0xFF
    call write_byte
    ret

; mov byte [rax + rcx], 0
emit_terminate_indexed:
    mov al, 0xC6
    call write_byte
    mov al, 0x04
    call write_byte
    mov al, 0x08
    call write_byte
    mov al, 0x00
    call write_byte
    ret

emit_mov_rcx_from_rbp_disp32:
    mov al, 0x48
    call write_byte
emit_mov_ecx_from_rbp_disp32:
    mov al, 0x8B
    call write_byte
    mov al, 0x8D
    call write_byte
    call write_dword
    ret

emit_lea_r9_rbp_minus32:
    ; lea r9, [rbp - 32]  ->  4C 8D 4D E0
    mov al, 0x4C
    call write_byte
    mov al, 0x8D
    call write_byte
    mov al, 0x4D
    call write_byte
    mov al, 0xE0
    call write_byte
    ret

emit_lea_r9_rbp_minus40:
    mov al, 0x4C
    call write_byte
    mov al, 0x8D
    call write_byte
    mov al, 0x4D
    call write_byte
    mov al, 0xD8
    call write_byte
    ret

emit_test_rcx_rcx:
    mov al, 0x48
    call write_byte
    mov al, 0x85
    call write_byte
    mov al, 0xC9
    call write_byte
    ret

emit_dec_rcx:
    mov al, 0x48
    call write_byte
    mov al, 0xFF
    call write_byte
    mov al, 0xC9
    call write_byte
    ret

emit_mov_r10b_ptr_rdx:
    mov al, 0x44
    call write_byte
    mov al, 0x8A
    call write_byte
    mov al, 0x12
    call write_byte
    ret

emit_mov_ptr_rax_r10b:
    mov al, 0x44
    call write_byte
    mov al, 0x88
    call write_byte
    mov al, 0x10
    call write_byte
    ret

emit_mov_byte_ptr_rax_zero:
    mov al, 0xC6
    call write_byte
    mov al, 0x00
    call write_byte
    mov al, 0x00
    call write_byte
    ret

emit_add_rax_imm1:
    mov al, 0x48
    call write_byte
    mov al, 0x83
    call write_byte
    mov al, 0xC0
    call write_byte
    mov al, 0x01
    call write_byte
    ret

emit_pop_rax:
    mov al, 0x58
    call write_byte
    ret

emit_push_rdi:
    mov al, 0x57
    call write_byte
    ret

emit_push_r8:
    mov al, 0x41
    call write_byte
    mov al, 0x50
    call write_byte
    ret

emit_test_r9_r9:
    mov al, 0x4D
    call write_byte
    mov al, 0x85
    call write_byte
    mov al, 0xC9
    call write_byte
    ret

emit_div_r10:
    mov al, 0x49
    call write_byte
    mov al, 0xF7
    call write_byte
    mov al, 0xF2
    call write_byte
    ret

emit_jnz_placeholder:
    mov al, 0x0F
    call write_byte
    mov al, 0x85
    call write_byte
    call get_current_offset
    push rax
    xor rdi, rdi
    call write_dword
    pop rax
    ret

emit_add_rsp_imm32:
    mov al, 0x48
    call write_byte
    mov al, 0x81
    call write_byte
    mov al, 0xC4
    call write_byte
    call write_dword
    ret

emit_mov_rax_ptr_from_rax:
    mov al, 0x48
    call write_byte
    mov al, 0x8B
    call write_byte
    mov al, 0x00
    call write_byte
    ret

emit_mov_ptr_rax_rdx:
    mov al, 0x48
    call write_byte
    mov al, 0x89
    call write_byte
    mov al, 0x10
    call write_byte
    ret

emit_pop_rdx:
    mov al, 0x5A
    call write_byte
    ret

emit_pop_r8:
    mov al, 0x41
    call write_byte
    mov al, 0x58
    call write_byte
    ret

emit_pop_r9:
    mov al, 0x41
    call write_byte
    mov al, 0x59
    call write_byte
    ret

emit_call_import:
    call emit_mov_rax_imm64_import_patch
    call emit_call_qword_ptr_rax
    ret

; rdi = rodata offset of a NUL-terminated string
emit_print_string_rodata:
    push rbx
    mov rbx, rdi
    call emit_mov_rcx_imm64_patch
    ; the runtime needs the length, which we know at compile time
    lea rdi, [rodata_buffer]
    add rdi, rbx
    call strlen
    mov rdi, rax
    call emit_mov_rdx_imm64
    mov rdi, RT_WRITE
    call emit_call_runtime
    pop rbx
    ret

emit_print_newline:
    mov rdi, [fmt_newline_off]
    call emit_mov_rcx_imm64_patch
    mov rdi, 1
    call emit_mov_rdx_imm64
    mov rdi, RT_WRITE
    call emit_call_runtime
    ret

; rax = value to print
emit_print_int_rax:
    mov rdi, RT_PRINT_INT
    call emit_call_runtime
    ret

; rdi = runtime routine index; emits a call whose displacement is resolved at the
; end of code generation (the runtime is emitted after user code).
emit_call_runtime:
    push rbx
    mov rbx, rdi
    mov al, 0xE8
    call write_byte
    call get_current_offset
    mov rcx, [call_site_count]
    cmp rcx, 16384
    jge .done
    mov [call_site_pos + rcx*8], rax
    mov rax, rbx
    add rax, RT_MARKER
    mov [call_site_func + rcx*8], rax
    inc qword [call_site_count]
    xor rdi, rdi
    call write_dword
.done:
    pop rbx
    ret

; Zeroes the frame slots of the function being emitted. Globals live in the static
; data area (already zero) and other functions' locals are never touched, so the
; per-call cost is proportional to this function's own locals.
emit_zero_locals:
    push rbx
    push r12
    push r13
    mov r13, [current_codegen_function]
    cmp r13, -1
    je .done                       ; entry frame has no locals
    inc r13                        ; owner id of this function
    xor rbx, rbx
    mov r12, [current_symbol_count]
.loop:
    cmp rbx, r12
    jae .done
    mov rax, [current_symbol_owner_ptr]
    cmp [rax + rbx*8], r13
    jne .next
    mov rdi, rbx
    call get_symbol_slot_disp32
    mov rdi, rax
    call emit_mov_rbp_disp32_imm32_zero
.next:
    inc rbx
    jmp .loop
.done:
    pop r13
    pop r12
    pop rbx
    ret

; ==================== Functions and Calls ====================

; Emits a call to a function in this image. The relative displacement is filled
; in by patch_call_sites once all function offsets are known.
; rdi = function index
; Emits inline FNV-1a + linear-probing lookup on a 1024-slot string-keyed map.
; Generated-code inputs: rcx = map_ptr, rdx = key_str
; Generated-code outputs: rax = value (or 0), r8 = 1 if found else 0
emit_smap_lookup_inline:
    push rbx
    push r12
    push r13
    push r14
    push r15

    ; Save callee-saved regs in generated code: push rbx, rsi, r12, r13, r14
    mov al, 0x53
    call write_byte
    mov al, 0x56
    call write_byte
    mov al, 0x41
    call write_byte
    mov al, 0x54
    call write_byte
    mov al, 0x41
    call write_byte
    mov al, 0x55
    call write_byte
    mov al, 0x41
    call write_byte
    mov al, 0x56
    call write_byte

    ; mov r12, rcx (49 89 CC); mov r13, rdx (49 89 D5)
    mov al, 0x49
    call write_byte
    mov al, 0x89
    call write_byte
    mov al, 0xCC
    call write_byte
    mov al, 0x49
    call write_byte
    mov al, 0x89
    call write_byte
    mov al, 0xD5
    call write_byte

    ; mov eax, 2166136261 (B8 C5 9D 1C 81); mov rsi, r13 (4C 89 EE)
    mov al, 0xB8
    call write_byte
    mov edi, 2166136261
    call write_dword
    mov al, 0x4C
    call write_byte
    mov al, 0x89
    call write_byte
    mov al, 0xEE
    call write_byte

    call get_current_offset
    mov rbx, rax                         ; hloop_off
    ; movzx edx, byte [rsi] (0F B6 16); test dl, dl (84 D2)
    mov al, 0x0F
    call write_byte
    mov al, 0xB6
    call write_byte
    mov al, 0x16
    call write_byte
    mov al, 0x84
    call write_byte
    mov al, 0xD2
    call write_byte
    call emit_jz_placeholder
    mov r12, rax                         ; hdone_patch
    ; xor eax, edx (31 D0); imul eax, eax, 16777619 (69 C0 93 01 00 01); inc rsi (48 FF C6)
    mov al, 0x31
    call write_byte
    mov al, 0xD0
    call write_byte
    mov al, 0x69
    call write_byte
    mov al, 0xC0
    call write_byte
    mov edi, 16777619
    call write_dword
    mov al, 0x48
    call write_byte
    mov al, 0xFF
    call write_byte
    mov al, 0xC6
    call write_byte
    call emit_jmp_placeholder
    mov rdi, rax
    mov rsi, rbx
    call patch_rel32_at_offset

    call get_current_offset
    mov rsi, rax
    mov rdi, r12
    call patch_rel32_at_offset

    ; and eax, 1023 (25 FF 03 00 00); mov r14, rax (49 89 C6); xor ebx, ebx (31 DB)
    mov al, 0x25
    call write_byte
    mov edi, 1023
    call write_dword
    mov al, 0x49
    call write_byte
    mov al, 0x89
    call write_byte
    mov al, 0xC6
    call write_byte
    mov al, 0x31
    call write_byte
    mov al, 0xDB
    call write_byte

    call get_current_offset
    mov rbx, rax                         ; ploop_off
    ; cmp ebx, 1024 (81 FB 00 04 00 00)
    mov al, 0x81
    call write_byte
    mov al, 0xFB
    call write_byte
    mov edi, 1024
    call write_dword
    call emit_jge_placeholder
    mov r12, rax                         ; nf1_patch
    ; mov rax, r14 (4C 89 F0); add rax, rbx (48 01 D8); and eax, 1023; shl rax, 4 (48 C1 E0 04)
    mov al, 0x4C
    call write_byte
    mov al, 0x89
    call write_byte
    mov al, 0xF0
    call write_byte
    mov al, 0x48
    call write_byte
    mov al, 0x01
    call write_byte
    mov al, 0xD8
    call write_byte
    mov al, 0x25
    call write_byte
    mov edi, 1023
    call write_dword
    mov al, 0x48
    call write_byte
    mov al, 0xC1
    call write_byte
    mov al, 0xE0
    call write_byte
    mov al, 0x04
    call write_byte
    ; mov rcx, [r12 + rax + 8] (49 8B 4C 04 08); test rcx, rcx (48 85 C9)
    mov al, 0x49
    call write_byte
    mov al, 0x8B
    call write_byte
    mov al, 0x4C
    call write_byte
    mov al, 0x04
    call write_byte
    mov al, 0x08
    call write_byte
    mov al, 0x48
    call write_byte
    mov al, 0x85
    call write_byte
    mov al, 0xC9
    call write_byte
    call emit_jz_placeholder
    mov r13, rax                         ; nf2_patch
    ; mov rdx, r13 (4C 89 EA); push rax (50); call RT_STRCMP; pop rcx (59); test rax, rax (48 85 C0)
    mov al, 0x4C
    call write_byte
    mov al, 0x89
    call write_byte
    mov al, 0xEA
    call write_byte
    mov al, 0x50
    call write_byte
    mov rdi, RT_STRCMP
    call emit_call_runtime
    mov al, 0x59
    call write_byte
    mov al, 0x48
    call write_byte
    mov al, 0x85
    call write_byte
    mov al, 0xC0
    call write_byte
    ; jnz .found (0F 85 <rel32>) because RT_STRCMP returns 1 on equal
    mov al, 0x0F
    call write_byte
    mov al, 0x85
    call write_byte
    call get_current_offset
    mov r14, rax                         ; found_patch
    xor edi, edi
    call write_dword
    ; inc rbx (48 FF C3); jmp ploop
    mov al, 0x48
    call write_byte
    mov al, 0xFF
    call write_byte
    mov al, 0xC3
    call write_byte
    call emit_jmp_placeholder
    mov rdi, rax
    mov rsi, rbx
    call patch_rel32_at_offset

    ; .not_found:
    call get_current_offset
    push rax
    mov rsi, rax
    mov rdi, r12
    call patch_rel32_at_offset
    pop rsi
    mov rdi, r13
    call patch_rel32_at_offset
    ; xor eax, eax (31 C0); xor r8d, r8d (45 31 C0)
    mov al, 0x31
    call write_byte
    mov al, 0xC0
    call write_byte
    mov al, 0x45
    call write_byte
    mov al, 0x31
    call write_byte
    mov al, 0xC0
    call write_byte
    call emit_jmp_placeholder
    mov r15, rax                         ; done_patch

    ; .found:
    call get_current_offset
    mov rsi, rax
    mov rdi, r14
    call patch_rel32_at_offset
    ; mov rax, [r12 + rcx + 16] (49 8B 44 0C 10); mov r8d, 1 (41 B8 01 00 00 00)
    mov al, 0x49
    call write_byte
    mov al, 0x8B
    call write_byte
    mov al, 0x44
    call write_byte
    mov al, 0x0C
    call write_byte
    mov al, 0x10
    call write_byte
    mov al, 0x41
    call write_byte
    mov al, 0xB8
    call write_byte
    mov edi, 1
    call write_dword

    ; .done:
    call get_current_offset
    mov rsi, rax
    mov rdi, r15
    call patch_rel32_at_offset
    ; pop r14, r13, r12, rsi, rbx
    mov al, 0x41
    call write_byte
    mov al, 0x5E
    call write_byte
    mov al, 0x41
    call write_byte
    mov al, 0x5D
    call write_byte
    mov al, 0x41
    call write_byte
    mov al, 0x5C
    call write_byte
    mov al, 0x5E
    call write_byte
    mov al, 0x5B
    call write_byte

    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; Emits inline FNV-1a + linear-probing insert/update on a 1024-slot string-keyed map.
; Generated-code inputs: rcx = map_ptr, rdx = key_str, r8 = value
emit_smap_set_inline:
    push rbx
    push r12
    push r13
    push r14
    push r15

    ; Save callee-saved regs: push rbx, rsi, r12, r13, r14, r15
    mov al, 0x53
    call write_byte
    mov al, 0x56
    call write_byte
    mov al, 0x41
    call write_byte
    mov al, 0x54
    call write_byte
    mov al, 0x41
    call write_byte
    mov al, 0x55
    call write_byte
    mov al, 0x41
    call write_byte
    mov al, 0x56
    call write_byte
    mov al, 0x41
    call write_byte
    mov al, 0x57
    call write_byte

    ; mov r12, rcx; mov r13, rdx; mov r15, r8 (4D 89 C7)
    mov al, 0x49
    call write_byte
    mov al, 0x89
    call write_byte
    mov al, 0xCC
    call write_byte
    mov al, 0x49
    call write_byte
    mov al, 0x89
    call write_byte
    mov al, 0xD5
    call write_byte
    mov al, 0x4D
    call write_byte
    mov al, 0x89
    call write_byte
    mov al, 0xC7
    call write_byte

    ; FNV-1a hash
    mov al, 0xB8
    call write_byte
    mov edi, 2166136261
    call write_dword
    mov al, 0x4C
    call write_byte
    mov al, 0x89
    call write_byte
    mov al, 0xEE
    call write_byte

    call get_current_offset
    mov rbx, rax                         ; hloop_off
    mov al, 0x0F
    call write_byte
    mov al, 0xB6
    call write_byte
    mov al, 0x16
    call write_byte
    mov al, 0x84
    call write_byte
    mov al, 0xD2
    call write_byte
    call emit_jz_placeholder
    mov r12, rax
    mov al, 0x31
    call write_byte
    mov al, 0xD0
    call write_byte
    mov al, 0x69
    call write_byte
    mov al, 0xC0
    call write_byte
    mov edi, 16777619
    call write_dword
    mov al, 0x48
    call write_byte
    mov al, 0xFF
    call write_byte
    mov al, 0xC6
    call write_byte
    call emit_jmp_placeholder
    mov rdi, rax
    mov rsi, rbx
    call patch_rel32_at_offset

    call get_current_offset
    mov rsi, rax
    mov rdi, r12
    call patch_rel32_at_offset

    mov al, 0x25
    call write_byte
    mov edi, 1023
    call write_dword
    mov al, 0x49
    call write_byte
    mov al, 0x89
    call write_byte
    mov al, 0xC6
    call write_byte
    mov al, 0x31
    call write_byte
    mov al, 0xDB
    call write_byte

    call get_current_offset
    mov rbx, rax                         ; ploop_off
    mov al, 0x81
    call write_byte
    mov al, 0xFB
    call write_byte
    mov edi, 1024
    call write_dword
    call emit_jge_placeholder
    mov r12, rax                         ; full_patch -> done
    mov al, 0x4C
    call write_byte
    mov al, 0x89
    call write_byte
    mov al, 0xF0
    call write_byte
    mov al, 0x48
    call write_byte
    mov al, 0x01
    call write_byte
    mov al, 0xD8
    call write_byte
    mov al, 0x25
    call write_byte
    mov edi, 1023
    call write_dword
    mov al, 0x48
    call write_byte
    mov al, 0xC1
    call write_byte
    mov al, 0xE0
    call write_byte
    mov al, 0x04
    call write_byte
    mov al, 0x49
    call write_byte
    mov al, 0x8B
    call write_byte
    mov al, 0x4C
    call write_byte
    mov al, 0x04
    call write_byte
    mov al, 0x08
    call write_byte
    mov al, 0x48
    call write_byte
    mov al, 0x85
    call write_byte
    mov al, 0xC9
    call write_byte
    call emit_jz_placeholder
    mov r13, rax                         ; empty_patch
    mov al, 0x4C
    call write_byte
    mov al, 0x89
    call write_byte
    mov al, 0xEA
    call write_byte
    mov al, 0x50
    call write_byte
    mov rdi, RT_STRCMP
    call emit_call_runtime
    mov al, 0x59
    call write_byte
    mov al, 0x48
    call write_byte
    mov al, 0x85
    call write_byte
    mov al, 0xC0
    call write_byte
    ; jnz .update_existing (0F 85 <rel32>) because RT_STRCMP returns 1 on equal
    mov al, 0x0F
    call write_byte
    mov al, 0x85
    call write_byte
    call get_current_offset
    mov r14, rax                         ; update_patch
    xor edi, edi
    call write_dword
    mov al, 0x48
    call write_byte
    mov al, 0xFF
    call write_byte
    mov al, 0xC3
    call write_byte
    call emit_jmp_placeholder
    mov rdi, rax
    mov rsi, rbx
    call patch_rel32_at_offset

    ; .insert_empty:
    call get_current_offset
    mov rsi, rax
    mov rdi, r13
    call patch_rel32_at_offset
    ; mov [r12 + rax + 8], r13 (4D 89 6C 04 08); mov [r12 + rax + 16], r15 (4D 89 7C 04 10); inc qword [r12] (49 FF 04 24)
    mov al, 0x4D
    call write_byte
    mov al, 0x89
    call write_byte
    mov al, 0x6C
    call write_byte
    mov al, 0x04
    call write_byte
    mov al, 0x08
    call write_byte
    mov al, 0x4D
    call write_byte
    mov al, 0x89
    call write_byte
    mov al, 0x7C
    call write_byte
    mov al, 0x04
    call write_byte
    mov al, 0x10
    call write_byte
    mov al, 0x49
    call write_byte
    mov al, 0xFF
    call write_byte
    mov al, 0x04
    call write_byte
    mov al, 0x24
    call write_byte
    call emit_jmp_placeholder
    mov r15, rax                         ; done_patch

    ; .update_existing:
    call get_current_offset
    mov rsi, rax
    mov rdi, r14
    call patch_rel32_at_offset
    ; mov [r12 + rcx + 16], r15 (4D 89 7C 0C 10)
    mov al, 0x4D
    call write_byte
    mov al, 0x89
    call write_byte
    mov al, 0x7C
    call write_byte
    mov al, 0x0C
    call write_byte
    mov al, 0x10
    call write_byte

    ; .done:
    call get_current_offset
    push rax
    mov rsi, rax
    mov rdi, r12
    call patch_rel32_at_offset
    pop rsi
    mov rdi, r15
    call patch_rel32_at_offset
    ; pop r15, r14, r13, r12, rsi, rbx
    mov al, 0x41
    call write_byte
    mov al, 0x5F
    call write_byte
    mov al, 0x41
    call write_byte
    mov al, 0x5E
    call write_byte
    mov al, 0x41
    call write_byte
    mov al, 0x5D
    call write_byte
    mov al, 0x41
    call write_byte
    mov al, 0x5C
    call write_byte
    mov al, 0x5E
    call write_byte
    mov al, 0x5B
    call write_byte

    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

emit_call_function_patch:
    push rbx
    mov rbx, rdi
    mov al, 0xE8
    call write_byte
    call get_current_offset              ; offset of the disp32 field
    cmp rbx,[current_codegen_function]
    jne .normal
    mov rdi,[memo_entry_offset]
    cmp rdi,-1
    je .normal
    sub rdi,rax
    sub edi,4
    call write_dword
    jmp .done
.normal:
    mov rcx, [call_site_count]
    cmp rcx, 16384
    jge .done
    mov [call_site_pos + rcx*8], rax
    mov [call_site_func + rcx*8], rbx
    inc qword [call_site_count]
    xor rdi, rdi
    call write_dword
.done:
    pop rbx
    ret

; Emits `lea rax, [rel fn_target]` using the same call_site_pos/func patch table.
; rdi = function index
emit_lea_rax_function_patch:
    push rbx
    mov rbx, rdi
    mov al, 0x48
    call write_byte
    mov al, 0x8D
    call write_byte
    mov al, 0x05
    call write_byte
    call get_current_offset
    mov rcx, [call_site_count]
    cmp rcx, 16384
    jge .done
    mov [call_site_pos + rcx*8], rax
    mov [call_site_func + rcx*8], rbx
    inc qword [call_site_count]
    xor rdi, rdi
    call write_dword
.done:
    pop rbx
    ret

; Emits argument evaluation plus the call itself.
; rdi = node with [8] = function index, [16] = argument start, [24] = count.
;
; Up to four arguments travel in rcx/rdx/r8/r9. Arguments beyond that are placed on
; the stack by the caller, above 32 bytes of shadow space, exactly as the Microsoft
; x64 convention requires ([rsp+32] = arg4, [rsp+40] = arg5, ...). Every argument is
; evaluated into rax and pushed, so nested calls cannot clobber a placed argument.
emit_call_with_args:
    push rbx
    push r12
    push r13
    push r14
    push r15

    mov rbx, rdi
    mov r12, [rbx+16]
    mov r13, [rbx+24]
    cmp r13, MAX_CALL_ARGS
    jg .fail
    cmp r13, 4
    ja .stack_args

    ; ---- register arguments only ----
    xor r14, r14
.reg_eval:
    cmp r14, r13
    jae .reg_load
    mov rdi, rbx
    call emit_load_arg
    inc r14
    jmp .reg_eval

.reg_load:
    mov r14, r13
.reg_pop:
    test r14, r14
    jz .call
    dec r14
    cmp r14, 0
    je .pop_first
    cmp r14, 1
    je .pop_second
    cmp r14, 2
    je .pop_third
    call emit_pop_r9
    jmp .reg_pop
.pop_first:
    call emit_pop_rcx
    jmp .reg_pop
.pop_second:
    call emit_pop_rdx
    jmp .reg_pop
.pop_third:
    call emit_pop_r8
    jmp .reg_pop

    ; ---- four register arguments plus stack arguments ----
    ;
    ; Layout required by the Microsoft x64 convention at the call instruction:
    ;   [rsp .. rsp+31]  shadow space for the callee
    ;   [rsp+32+8k]      argument 4+k
    ; The shadow space sits below the stack arguments, so the frame is reserved in
    ; one step and the arguments are stored into their slots (pushing them would
    ; place them below the shadow area). A trailing dummy slot keeps rsp 16-byte
    ; aligned whenever the argument count is odd.
.stack_args:
    mov r15, r13
    sub r15, 4                   ; stack argument count
    mov rdi, r15
    shl rdi, 3
    add rdi, 32                  ; shadow space + stack arguments
    test r15, 1
    jz .aligned_total
    add rdi, 8                   ; dummy slot above the last stack argument
.aligned_total:
    call emit_sub_rsp_imm32

    mov r14, r13
.extra_loop:
    dec r14
    cmp r14, 3
    jbe .first_four
    mov rdi, rbx
    call emit_load_arg_value
    test rax, rax
    jz .fail
    mov rdi, r14
    sub rdi, 4
    shl rdi, 3
    add rdi, 32
    call emit_mov_rsp_disp32_from_rax
    jmp .extra_loop

.first_four:
    mov r14, 4
.first_loop:
    dec r14
    mov rdi, rbx
    call emit_load_arg
    test r14, r14
    jnz .first_loop

    call emit_pop_rcx
    call emit_pop_rdx
    call emit_pop_r8
    call emit_pop_r9

    mov rdi, [rbx+8]
    call emit_call_function_patch
    lea rdi,[r13*8+8]
    and rdi,-16
    call emit_add_rsp_imm32
    mov rax, 1
    jmp .done

.call:
    mov rdi, [rbx+8]
    call emit_loop_call
    mov rax, 1
    jmp .done
.fail:
    xor rax, rax
.done:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; Evaluates argument r14 into rax without touching the stack. rdi = call node.
emit_load_arg_value:
    mov rax, [current_call_args_ptr]
    mov rcx, r12
    add rcx, r14
    mov rdi, [rax + rcx*8]
    call emit_expr
    ret

; Evaluates argument r14 and pushes the result. rdi = call node.
emit_load_arg:
    mov rax, [current_call_args_ptr]
    mov rcx, r12
    add rcx, r14
    mov rdi, [rax + rcx*8]
    call emit_expr
    test rax, rax
    jz .arg_fail
    call emit_push_rax
    mov rax, 1
    ret
.arg_fail:
    xor rax, rax
    ret

; Copies the incoming arguments into their frame slots. Arguments 5+ arrive on the
; stack at [rbp+16], [rbp+24], ...
emit_store_params:
    push rbx
    push r12
    push r13
    push r14

    mov rbx, [current_codegen_function]
    mov rax, [current_param_starts_ptr]
    mov r12, [rax + rbx*8]
    mov rax, [current_param_counts_ptr]
    mov r13, [rax + rbx*8]
    xor r14, r14
.loop:
    cmp r14, r13
    jae .done
    cmp r14, MAX_CALL_ARGS
    jge .done
    cmp r14, 4
    jae .stack_param
    mov rax, [current_param_slots_ptr]
    mov rcx, r12
    add rcx, r14
    mov rdi, [rax + rcx*8]
    call get_symbol_slot_disp32
    mov rdi, rax
    cmp r14, 0
    je .from_rcx
    cmp r14, 1
    je .from_rdx
    cmp r14, 2
    je .from_r8
    call emit_mov_rbp_disp32_from_r9
    jmp .next
.from_rcx:
    call emit_mov_rbp_disp32_from_rcx
    jmp .next
.from_rdx:
    call emit_mov_rbp_disp32_from_rdx
    jmp .next
.from_r8:
    call emit_mov_rbp_disp32_from_r8
    jmp .next

.stack_param:
    mov rax, r14
    sub rax, 4
    shl rax, 3
    ; The caller reserves 32 bytes of shadow space at [rsp] and puts the first
    ; stack argument at [rsp+32]. After "push rbp" the frame base is rsp-16, so
    ; the first stack argument lands at [rbp+48] (verified against clang's
    ; x86_64-pc-windows-msvc codegen).
    add rax, 48
    mov rdi, rax
    call emit_mov_rax_from_rbp_disp32
    mov rax, [current_param_slots_ptr]
    mov rcx, r12
    add rcx, r14
    mov rdi, [rax + rcx*8]
    call get_symbol_slot_disp32
    mov rdi, rax
    call emit_mov_rbp_disp32_from_rax
.next:
    inc r14
    jmp .loop
.done:
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ==================== Runtime (hand-written, no CRT) ====================
;
; Emitted into every image by the compiler itself. The only external entry points
; are the three Windows kernel calls in the import table: there is no C runtime, no
; libc, and no borrowed formatting code.

; Emits: while (rcx) { *rax++ = *rdx++; rcx--; }
; clobbers rax/rdx/rcx/r10 at runtime.
emit_copy_loop:
    call get_current_offset
    mov r13, rax
    call emit_test_rcx_rcx
    call emit_jz_placeholder
    mov [rt_patch_b], rax
    call emit_mov_r10b_ptr_rdx
    call emit_mov_ptr_rax_r10b
    call emit_inc_rax
    call emit_inc_rdx
    call emit_dec_rcx
    call emit_jmp_placeholder
    mov rdi, rax
    mov rsi, r13
    call patch_rel32_at_offset
    call get_current_offset
    mov rsi, rax
    mov rdi, [rt_patch_b]
    call patch_rel32_at_offset
    ret

emit_runtime_support:
    ; Unsigned entry shares the digit loop without negating bit 63.
    call get_current_offset
    mov [runtime_offsets + RT_PRINT_UINT*8],rax
    call emit_push_rbp
    call emit_mov_rbp_rsp
    mov edi,0x40
    call emit_sub_rsp_imm32
    mov rdi,-8
    call emit_lea_rdi_rbp_disp8
    call emit_xor_r8_r8
    call emit_xor_r9_r9
    call emit_jmp_placeholder
    push rax

    ; ---------- RT_WRITE(rcx = ptr, rdx = len) ----------
    call get_current_offset
    mov [runtime_offsets + RT_WRITE*8], rax

    call emit_push_rbp
    call emit_mov_rbp_rsp
    mov rdi, 0x30
    call emit_sub_rsp_imm32
    mov rdi, -8
    call emit_mov_rbp_disp32_from_rcx
    mov rdi, -16
    call emit_mov_rbp_disp32_from_rdx

    mov rdi, -11                   ; STD_OUTPUT_HANDLE
    call emit_mov_rcx_imm64
    mov rdi, IMPORT_GETSTDHANDLE
    call emit_call_import
    call emit_push_rax
    call emit_pop_rcx              ; rcx = stdout handle

    mov rdi, -8
    call emit_mov_rax_from_rbp_disp32
    call emit_push_rax
    call emit_pop_rdx              ; rdx = buffer

    mov rdi, -16
    call emit_mov_rax_from_rbp_disp32
    call emit_push_rax
    call emit_pop_r8               ; r8 = length

    call emit_lea_r9_rbp_minus24   ; r9 = &written
    call emit_zero_rsp_32          ; lpOverlapped = NULL
    mov rdi, IMPORT_WRITEFILE
    call emit_call_import
    call emit_leave_ret

    ; ---------- RT_PRINT_INT(rax = value) ----------
    call get_current_offset
    mov [runtime_offsets + RT_PRINT_INT*8], rax

    call emit_push_rbp
    call emit_mov_rbp_rsp
    mov rdi, 0x40
    call emit_sub_rsp_imm32
    mov rdi, -8
    call emit_lea_rdi_rbp_disp8    ; rdi = one past the digit buffer
    call emit_xor_r8_r8            ; digit count
    call emit_xor_r9_r9            ; negative flag
    call emit_test_rax_rax
    call emit_jns_placeholder
    mov [rt_patch_a], rax
    call emit_neg_rax
    call emit_mov_r9d_1
    call get_current_offset
    mov rsi, rax
    mov rdi, [rt_patch_a]
    call patch_rel32_at_offset

    call get_current_offset
    mov [rt_loop_top], rax
    mov rsi,rax
    pop rdi
    call patch_rel32_at_offset
    call emit_mov_r10d_10

.digit_loop:
    call emit_xor_edx_edx
    call emit_div_r10
    call emit_add_dl_30
    call emit_dec_rdi
    call emit_mov_ptr_rdi_dl
    call emit_inc_r8
    call emit_test_rax_rax
    call emit_jnz_placeholder
    mov rdi, rax
    mov rsi, [rt_loop_top]
    call patch_rel32_at_offset

    call emit_test_r9_r9
    call emit_jz_placeholder
    mov [rt_patch_a], rax
    call emit_dec_rdi
    call emit_mov_byte_ptr_rdi_minus
    call emit_inc_r8
    call get_current_offset
    mov rsi, rax
    mov rdi, [rt_patch_a]
    call patch_rel32_at_offset

    call emit_push_rdi
    call emit_pop_rcx
    call emit_push_r8
    call emit_pop_rdx
    mov rdi, RT_WRITE
    call emit_call_runtime
    call emit_leave_ret

    ; ---------- RT_PRINT_STR(rcx = pointer) ----------
    call get_current_offset
    mov [runtime_offsets + RT_PRINT_STR*8], rax

    call emit_push_rbp
    call emit_mov_rbp_rsp
    mov rdi, 0x20
    call emit_sub_rsp_imm32
    mov rdi, -8
    call emit_mov_rbp_disp32_from_rcx     ; save the pointer

    mov rax, rcx                          ; scan for the terminator
    call emit_xor_edx_edx                 ; rdx = length
.scan:
    call get_current_offset
    mov r13, rax                          ; loop head
    mov al, 0x80                          ; cmp byte [rax], 0
    call write_byte
    mov al, 0x38
    call write_byte
    mov al, 0x00
    call write_byte
    call emit_jz_placeholder
    mov r12, rax                          ; exit patch
    mov al, 0x48                          ; inc rax
    call write_byte
    mov al, 0xFF
    call write_byte
    mov al, 0xC0
    call write_byte
    mov al, 0x48                          ; inc rdx
    call write_byte
    mov al, 0xFF
    call write_byte
    mov al, 0xC2
    call write_byte
    call emit_jmp_placeholder
    mov rdi, rax
    mov rsi, r13
    call patch_rel32_at_offset
    call get_current_offset
    mov rsi, rax
    mov rdi, r12
    call patch_rel32_at_offset

    mov rdi, -8
    call emit_mov_rax_from_rbp_disp32
    call emit_push_rax
    call emit_pop_rcx                     ; rcx = pointer, rdx = length
    mov rdi, RT_WRITE
    call emit_call_runtime
    call emit_leave_ret

    ; ---------- RT_EXIT(rcx = code) ----------
    call get_current_offset
    mov [runtime_offsets + RT_EXIT*8], rax
    call emit_push_rbp
    call emit_mov_rbp_rsp

    ; Align RSP to 16 bytes for the Win64 ABI.
    mov al, 0x48
    call write_byte
    mov al, 0x83
    call write_byte
    mov al, 0xE4
    call write_byte
    mov al, 0xF0
    call write_byte

    ; Reserve 32-byte shadow space for ExitProcess.
    mov rdi, 32
    call emit_sub_rsp_imm32

    mov rdi, IMPORT_EXITPROCESS
    call emit_call_import
    call emit_leave_ret

    ; ---------- RT_STRCMP(rcx = a, rdx = b) -> rax = 1 when equal ----------
    ; rcx/rdx stay live across the loop; each exit is patched separately.
    call get_current_offset
    mov [runtime_offsets + RT_STRCMP*8], rax
    call emit_push_rbp
    call emit_mov_rbp_rsp

.string_cmp_loop:
    call get_current_offset
    mov r13, rax                     ; loop head
    call emit_mov_al_ptr_rcx
    call emit_cmp_al_ptr_rdx
    call emit_jnz_placeholder
    mov [rt_patch_a], rax            ; mismatch exit
    call emit_test_al_al
    call emit_jz_placeholder
    mov [rt_patch_b], rax            ; equal exit
    call emit_inc_rcx
    call emit_inc_rdx
    call emit_jmp_placeholder
    mov rdi, rax
    mov rsi, r13
    call patch_rel32_at_offset

    call get_current_offset          ; mismatch block
    mov rsi, rax
    mov rdi, [rt_patch_a]
    call patch_rel32_at_offset
    call emit_xor_rax_rax
    call emit_leave_ret

    call get_current_offset          ; equal block
    mov rsi, rax
    mov rdi, [rt_patch_b]
    call patch_rel32_at_offset
    mov rdi, 1
    call emit_mov_rax_imm64
    call emit_leave_ret

    ; ---------- RT_ARGC() -> rax = argument count ----------
    call get_current_offset
    mov [runtime_offsets + RT_ARGC*8], rax
    call emit_push_rbp
    call emit_mov_rbp_rsp
    call emit_xor_r10_r10
    mov rdi, IMPORT_GETCMDLINE
    call emit_call_import
.argc_loop:
    call get_current_offset
    mov r13, rax
.argc_spaces:
    call get_current_offset
    mov r14, rax
    mov rdi, 0x20
    call emit_cmp_byte_ptr_rax_imm
    call emit_jnz_placeholder
    mov [rt_j1], rax
    call emit_inc_rax
    call emit_jmp_placeholder
    mov rdi, rax
    mov rsi, r14
    call patch_rel32_at_offset
    call get_current_offset
    mov rsi, rax
    mov rdi, [rt_j1]
    call patch_rel32_at_offset
    call emit_cmp_byte_ptr_rax_zero
    call emit_jz_placeholder
    mov [rt_j2], rax
    call emit_inc_r10
.argc_skip:
    call get_current_offset
    mov r15, rax
    call emit_cmp_byte_ptr_rax_zero
    call emit_jz_placeholder
    mov [rt_j3], rax
    mov rdi, 0x20
    call emit_cmp_byte_ptr_rax_imm
    call emit_jz_placeholder
    mov [rt_j4], rax
    call emit_inc_rax
    call emit_jmp_placeholder
    mov rdi, rax
    mov rsi, r15
    call patch_rel32_at_offset
    call get_current_offset
    mov rsi, rax
    mov rdi, [rt_j4]
    call patch_rel32_at_offset
    mov rdi, r13
    call emit_jmp_placeholder
    mov rdi, rax
    mov rsi, r13
    call patch_rel32_at_offset
    call get_current_offset
    mov rsi, rax
    mov rdi, [rt_j2]
    call patch_rel32_at_offset
    call get_current_offset
    mov rsi, rax
    mov rdi, [rt_j3]
    call patch_rel32_at_offset
    call emit_mov_rax_r10
    call emit_leave_ret

    ; ---------- RT_ARG(rcx = index) -> rax = argument ----------
    call get_current_offset
    mov [runtime_offsets + RT_ARG*8], rax
    call emit_push_rbp
    call emit_mov_rbp_rsp
    mov rdi, 0x50
    call emit_sub_rsp_imm32
    mov rdi, -8
    call emit_mov_rbp_disp32_from_rcx
    call emit_xor_r10_r10
    mov rdi, IMPORT_GETCMDLINE
    call emit_call_import
.arg_outer:
    call get_current_offset
    mov r13, rax
.arg_spaces:
    call get_current_offset
    mov r14, rax
    mov rdi, 0x20
    call emit_cmp_byte_ptr_rax_imm
    call emit_jnz_placeholder
    mov [rt_j1], rax
    call emit_inc_rax
    call emit_jmp_placeholder
    mov rdi, rax
    mov rsi, r14
    call patch_rel32_at_offset
    call get_current_offset
    mov rsi, rax
    mov rdi, [rt_j1]
    call patch_rel32_at_offset
    call emit_cmp_byte_ptr_rax_zero
    call emit_jz_placeholder
    mov [rt_j5], rax
    mov rdi, -8
    call emit_cmp_r10_ptr_rbp
    call emit_jz_placeholder
    mov [rt_j6], rax
    call emit_inc_r10
.arg_skip:
    call get_current_offset
    mov r15, rax
    call emit_cmp_byte_ptr_rax_zero
    call emit_jz_placeholder
    mov [rt_j7], rax
    mov rdi, 0x20
    call emit_cmp_byte_ptr_rax_imm
    call emit_jz_placeholder
    mov [rt_j8], rax
    call emit_inc_rax
    call emit_jmp_placeholder
    mov rdi, rax
    mov rsi, r15
    call patch_rel32_at_offset
    call get_current_offset
    mov rsi, rax
    mov rdi, [rt_j8]
    call patch_rel32_at_offset
    mov rdi, r13
    call emit_jmp_placeholder
    mov rdi, rax
    mov rsi, r13
    call patch_rel32_at_offset
    call get_current_offset
    mov rsi, rax
    mov rdi, [rt_j6]
    call patch_rel32_at_offset
    mov rdi, -16
    call emit_mov_rbp_disp32_from_rax
    call emit_xor_r10_r10
.arg_len:
    call get_current_offset
    mov r13, rax
    call emit_cmp_byte_ptr_rax_zero
    call emit_jz_placeholder
    mov [rt_j1], rax
    mov rdi, 0x20
    call emit_cmp_byte_ptr_rax_imm
    call emit_jz_placeholder
    mov [rt_j8], rax
    call emit_inc_rax
    call emit_inc_r10
    call emit_jmp_placeholder
    mov rdi, rax
    mov rsi, r13
    call patch_rel32_at_offset
    call get_current_offset
    mov rsi, rax
    mov rdi, [rt_j1]
    call patch_rel32_at_offset
    call get_current_offset
    mov rsi, rax
    mov rdi, [rt_j8]
    call patch_rel32_at_offset
    mov rdi, -24
    call emit_mov_rbp_disp32_from_r10
    call emit_mov_rax_r10
    call emit_add_rax_imm1
    call emit_push_rax
    call emit_pop_rcx
    mov rdi, RT_ALLOC
    call emit_call_runtime
    mov rdi, -32
    call emit_mov_rbp_disp32_from_rax
    mov rdi, -16
    call emit_mov_rax_from_rbp_disp32
    call emit_push_rax
    call emit_pop_rdx
    mov rdi, -24
    call emit_mov_rax_from_rbp_disp32
    call emit_push_rax
    call emit_pop_rcx
    mov rdi, -32
    call emit_mov_rax_from_rbp_disp32
    call emit_copy_loop
    call emit_mov_byte_ptr_rax_zero
    mov rdi, -32
    call emit_mov_rax_from_rbp_disp32
    call emit_jmp_placeholder
    mov [rt_j9], rax
    call get_current_offset
    mov rsi, rax
    mov rdi, [rt_j5]
    call patch_rel32_at_offset
    call get_current_offset
    mov rsi, rax
    mov rdi, [rt_j7]
    call patch_rel32_at_offset
    mov rdi, 1
    call emit_mov_rcx_imm64
    mov rdi, RT_ALLOC
    call emit_call_runtime
    call emit_mov_byte_ptr_rax_zero
    call get_current_offset
    mov rsi, rax
    mov rdi, [rt_j9]
    call patch_rel32_at_offset
    call emit_leave_ret

    ; ---------- RT_PRINT_FLOAT(rax = bits) ----------
    call get_current_offset
    mov [runtime_offsets + RT_PRINT_FLOAT*8], rax
    call emit_push_rbp
    call emit_mov_rbp_rsp
    mov rdi, 0x50
    call emit_sub_rsp_imm32
    mov rdi, -8
    call emit_mov_rbp_disp32_from_rax
    test rax, rax
    call emit_jns_placeholder
    mov [rt_j1], rax
    mov rdi, -16
    mov rsi, 0x2D
    call emit_mov_byte_rbp_disp8_imm8
    mov rdi, -16
    call emit_lea_rcx_rbp_disp8
    mov rdi, 1
    call emit_mov_rdx_imm32
    mov rdi, RT_WRITE
    call emit_call_runtime
    mov rdi, -8
    call emit_mov_rax_from_rbp_disp32
    mov rdi, 0x7FFFFFFFFFFFFFFF
    call emit_mov_rcx_imm64
    call emit_and_rax_rcx
    mov rdi, -8
    call emit_mov_rbp_disp32_from_rax
    call get_current_offset
    mov rsi, rax
    mov rdi, [rt_j1]
    call patch_rel32_at_offset
    mov rdi, -8
    call emit_mov_rax_from_rbp_disp32
    call emit_movq_xmm0_rax
    call emit_cvttsd2si_rax_xmm0
    mov rdi, -24
    call emit_mov_rbp_disp32_from_rax
    call emit_print_int_rax
    mov rdi, -8
    call emit_mov_rax_from_rbp_disp32
    call emit_movq_xmm0_rax
    mov rdi, -24
    call emit_mov_rax_from_rbp_disp32
    call emit_cvtsi2sd_xmm1_rax
    mov rdi, 1
    call emit_sse_op
    mov rdi, 1000000
    call emit_mov_rax_imm64
    call emit_cvtsi2sd_xmm1_rax
    mov rdi, 2
    call emit_sse_op
    call emit_cvttsd2si_rax_xmm0
    mov rdi, -32
    call emit_mov_rbp_disp32_from_rax
    mov rdi, -16
    mov rsi, 0x2E
    call emit_mov_byte_rbp_disp8_imm8
    mov rdi, -16
    call emit_lea_rcx_rbp_disp8
    mov rdi, 1
    call emit_mov_rdx_imm32
    mov rdi, RT_WRITE
    call emit_call_runtime
    mov rdi, 100000
    call emit_mov_rax_imm64
    mov rdi, -40
    call emit_mov_rbp_disp32_from_rax
.rt_float_pad:
    call get_current_offset
    mov r13, rax
    mov rdi, -40
    call emit_mov_rax_from_rbp_disp32
    mov rdi, 10
    call emit_mov_rcx_imm64
    call emit_cmp_rax_rcx
    call emit_jl_placeholder
    mov [rt_j3], rax
    mov rdi, -32
    call emit_mov_rax_from_rbp_disp32
    mov rdi, -40
    call emit_mov_rcx_from_rbp_disp32
    call emit_cmp_rax_rcx
    call emit_jge_placeholder
    mov [rt_j2], rax
    mov rdi, -16
    mov rsi, 0x30
    call emit_mov_byte_rbp_disp8_imm8
    mov rdi, -16
    call emit_lea_rcx_rbp_disp8
    mov rdi, 1
    call emit_mov_rdx_imm32
    mov rdi, RT_WRITE
    call emit_call_runtime
    mov rdi, -40
    call emit_mov_rax_from_rbp_disp32
    mov rdi, 10
    call emit_mov_rcx_imm64
    call emit_xor_edx_edx
    call emit_div_rcx
    mov rdi, -40
    call emit_mov_rbp_disp32_from_rax
    call emit_jmp_placeholder
    mov rdi, rax
    mov rsi, r13
    call patch_rel32_at_offset
    call get_current_offset
    mov rsi, rax
    mov rdi, [rt_j2]
    call patch_rel32_at_offset
    call get_current_offset
    mov rsi, rax
    mov rdi, [rt_j3]
    call patch_rel32_at_offset
    mov rdi, -32
    call emit_mov_rax_from_rbp_disp32
    call emit_print_int_rax
    call emit_leave_ret

    ; ---------- RT_STRCAT(rcx = a, rdx = b) -> rax = new NUL-terminated string ----------
    call get_current_offset
    mov [runtime_offsets + RT_STRCAT*8], rax
    call emit_push_rbp
    call emit_mov_rbp_rsp
    mov rdi, 0x50
    call emit_sub_rsp_imm32
    mov rdi, -8
    call emit_mov_rbp_disp32_from_rcx      ; a
    mov rdi, -16
    call emit_mov_rbp_disp32_from_rdx      ; b

    ; len(a)
    mov rdi, -8
    call emit_mov_rax_from_rbp_disp32
    call emit_xor_r10_r10
.concat_len_a:
    call get_current_offset
    mov r13, rax
    mov al, 0x80
    call write_byte
    mov al, 0x38
    call write_byte
    mov al, 0x00
    call write_byte
    call emit_jz_placeholder
    mov [rt_patch_a], rax
    call emit_inc_rax
    call emit_inc_r10
    call emit_jmp_placeholder
    mov rdi, rax
    mov rsi, r13
    call patch_rel32_at_offset
    call get_current_offset
    mov rsi, rax
    mov rdi, [rt_patch_a]
    call patch_rel32_at_offset
    mov rdi, -24
    call emit_mov_rbp_disp32_from_r10
    ; saved lenA = r10

    ; len(b)
    mov rdi, -16
    call emit_mov_rax_from_rbp_disp32
    call emit_xor_r10_r10
.concat_len_b:
    call get_current_offset
    mov r13, rax
    mov al, 0x80
    call write_byte
    mov al, 0x38
    call write_byte
    mov al, 0x00
    call write_byte
    call emit_jz_placeholder
    mov [rt_patch_a], rax
    call emit_inc_rax
    call emit_inc_r10
    call emit_jmp_placeholder
    mov rdi, rax
    mov rsi, r13
    call patch_rel32_at_offset
    call get_current_offset
    mov rsi, rax
    mov rdi, [rt_patch_a]
    call patch_rel32_at_offset
    mov rdi, -32
    call emit_mov_rbp_disp32_from_r10    ; saved lenB = r10

    ; size = lenA + lenB + 1, then allocate
    mov rdi, -24
    call emit_mov_rax_from_rbp_disp32
    call emit_push_rax
    call emit_pop_rcx                     ; rcx = lenA
    mov rdi, -32
    call emit_mov_rax_from_rbp_disp32
    call emit_push_rax
    call emit_pop_rdx                     ; rdx = lenB
    call emit_mov_rax_rcx                 ; rax = lenA  (emit_mov_rax_rcx = mov rax, rcx)
    call emit_add_rax_rdx                 ; rax = lenA + lenB
    call emit_add_rax_imm1                ; + NUL
    call emit_push_rax
    call emit_pop_rcx                     ; rcx = size
    mov rdi, RT_ALLOC
    call emit_call_runtime
    mov rdi, -40
    call emit_mov_rbp_disp32_from_rax     ; write cursor
    mov rdi, -48
    call emit_mov_rbp_disp32_from_rax     ; result start

    ; copy a: rdx = src, rcx = len, rax = write cursor
    mov rdi, -8
    call emit_mov_rax_from_rbp_disp32
    call emit_push_rax
    call emit_pop_rdx                     ; src = a
    mov rdi, -24
    call emit_mov_rax_from_rbp_disp32
    call emit_push_rax
    call emit_pop_rcx                     ; rcx = lenA
    mov rdi, -40
    call emit_mov_rax_from_rbp_disp32     ; rax = write cursor
    call emit_copy_loop                   ; advances rax
    mov rdi, -40
    call emit_mov_rbp_disp32_from_rax     ; remember the new cursor

    ; copy b
    mov rdi, -16
    call emit_mov_rax_from_rbp_disp32
    call emit_push_rax
    call emit_pop_rdx                     ; src = b
    mov rdi, -32
    call emit_mov_rax_from_rbp_disp32
    call emit_push_rax
    call emit_pop_rcx                     ; rcx = lenB
    mov rdi, -40
    call emit_mov_rax_from_rbp_disp32     ; rax = write cursor
    call emit_copy_loop                   ; advances rax
    call emit_mov_byte_ptr_rax_zero       ; terminate
    mov rdi, -48
    call emit_mov_rax_from_rbp_disp32     ; return the start of the result
    call emit_leave_ret

    ; ---------- RT_READ_FILE(rcx = path) -> rax = contents ----------
    call get_current_offset
    mov [runtime_offsets + RT_READ_FILE*8], rax
    call emit_push_rbp
    call emit_mov_rbp_rsp
    mov rdi, 0x60
    call emit_sub_rsp_imm32
    mov rdi, -8
    call emit_mov_rbp_disp32_from_rcx        ; path

    ; CreateFileA(path, GENERIC_READ, FILE_SHARE_READ, NULL,
    ;             OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, NULL)
    mov rdi, -8
    call emit_mov_rax_from_rbp_disp32
    call emit_push_rax
    call emit_pop_rcx
    mov rdi, 0x80000000
    call emit_mov_rdx_imm64
    mov rdi, 1
    call emit_mov_r8_imm32
    call emit_xor_r9_r9
    mov rdi, 32
    mov rsi, 3
    call emit_mov_rsp_disp32_imm32
    mov rdi, 40
    mov rsi, 0x80
    call emit_mov_rsp_disp32_imm32
    mov rdi, 48
    mov rsi, 0
    call emit_mov_rsp_disp32_imm32
    mov rdi, IMPORT_CREATEFILEA
    call emit_call_import
    call emit_cmp_rax_minus1
    call emit_jz_placeholder
    mov [rt_patch_a], rax                    ; open failed
    mov rdi, -16
    call emit_mov_rbp_disp32_from_rax        ; handle

    ; size = GetFileSize(handle, NULL)
    call emit_push_rax
    call emit_pop_rcx
    call emit_xor_edx_edx
    mov rdi, IMPORT_GETFILESIZE
    call emit_call_import
    mov rdi, -24
    call emit_mov_rbp_disp32_from_rax        ; size

    ; buffer = RT_ALLOC(size + 1)
    call emit_add_rax_imm1
    call emit_push_rax
    call emit_pop_rcx
    mov rdi, RT_ALLOC
    call emit_call_runtime
    mov rdi, -32
    call emit_mov_rbp_disp32_from_rax        ; buffer

    ; ReadFile(handle, buffer, size, &read, NULL)
    mov rdi, -16
    call emit_mov_rax_from_rbp_disp32
    call emit_push_rax
    call emit_pop_rcx
    mov rdi, -32
    call emit_mov_rax_from_rbp_disp32
    call emit_push_rax
    call emit_pop_rdx
    mov rdi, -24
    call emit_mov_rax_from_rbp_disp32
    call emit_push_rax
    call emit_pop_r8
    call emit_lea_r9_rbp_minus40
    mov rdi, 32
    mov rsi, 0
    call emit_mov_rsp_disp32_imm32
    mov rdi, IMPORT_READFILE
    call emit_call_import

    ; CloseHandle(handle)
    mov rdi, -16
    call emit_mov_rax_from_rbp_disp32
    call emit_push_rax
    call emit_pop_rcx
    mov rdi, IMPORT_CLOSEHANDLE
    call emit_call_import

    ; The Win32 byte count is a DWORD. Zero-extend, ignoring stale stack bytes.
    mov rdi, -32
    call emit_mov_rax_from_rbp_disp32
    mov rdi, -40
    call emit_mov_ecx_from_rbp_disp32
    call emit_terminate_indexed
    mov rdi, -32
    call emit_mov_rax_from_rbp_disp32
    call emit_jmp_placeholder
    mov [rt_patch_b], rax

    call get_current_offset                  ; open failed -> empty string
    mov rsi, rax
    mov rdi, [rt_patch_a]
    call patch_rel32_at_offset
    mov rdi, 1
    call emit_mov_rcx_imm64
    mov rdi, RT_ALLOC
    call emit_call_runtime
    call emit_mov_byte_ptr_rax_zero
    call get_current_offset
    mov rsi, rax
    mov rdi, [rt_patch_b]
    call patch_rel32_at_offset
    call emit_leave_ret

    ; ---------- RT_WRITE_FILE(rcx = path, rdx = string) -> rax = bytes ----------
    call get_current_offset
    mov [runtime_offsets + RT_WRITE_FILE*8], rax
    call emit_push_rbp
    call emit_mov_rbp_rsp
    mov rdi, 0x60
    call emit_sub_rsp_imm32
    mov rdi, -8
    call emit_mov_rbp_disp32_from_rcx        ; path
    mov rdi, -16
    call emit_mov_rbp_disp32_from_rdx        ; data

    ; CreateFileA(path, GENERIC_WRITE, 0, NULL, CREATE_ALWAYS, NORMAL, NULL)
    mov rdi, -8
    call emit_mov_rax_from_rbp_disp32
    call emit_push_rax
    call emit_pop_rcx
    mov rdi, 0x40000000
    call emit_mov_rdx_imm64
    xor r8, r8
    call emit_xor_r9_r9
    mov rdi, 32
    mov rsi, 2
    call emit_mov_rsp_disp32_imm32           ; CREATE_ALWAYS
    mov rdi, 40
    mov rsi, 0x80
    call emit_mov_rsp_disp32_imm32
    mov rdi, 48
    mov rsi, 0
    call emit_mov_rsp_disp32_imm32
    mov rdi, IMPORT_CREATEFILEA
    call emit_call_import
    call emit_cmp_rax_minus1
    call emit_jz_placeholder
    mov [rt_patch_a], rax                    ; open failed -> 0
    mov rdi, -24
    call emit_mov_rbp_disp32_from_rax        ; handle

    ; strlen(data)
    mov rdi, -16
    call emit_mov_rax_from_rbp_disp32
    call emit_xor_r10_r10
.write_file_len:
    call get_current_offset
    mov r13, rax
    call emit_cmp_byte_ptr_rax_zero
    call emit_jz_placeholder
    mov [rt_patch_b], rax
    call emit_inc_rax
    call emit_inc_r10
    call emit_jmp_placeholder
    mov rdi, rax
    mov rsi, r13
    call patch_rel32_at_offset
    call get_current_offset
    mov rsi, rax
    mov rdi, [rt_patch_b]
    call patch_rel32_at_offset

    ; WriteFile(handle, data, len, &written, NULL)
    mov rdi, -24
    call emit_mov_rax_from_rbp_disp32
    call emit_push_rax
    call emit_pop_rcx
    mov rdi, -16
    call emit_mov_rax_from_rbp_disp32
    call emit_push_rax
    call emit_pop_rdx
    call emit_mov_rax_r10
    call emit_push_rax
    call emit_pop_r8
    call emit_lea_r9_rbp_minus32
    mov rdi, 32
    mov rsi, 0
    call emit_mov_rsp_disp32_imm32
    mov rdi, IMPORT_WRITEFILE
    call emit_call_import

    ; CloseHandle(handle)
    mov rdi, -24
    call emit_mov_rax_from_rbp_disp32
    call emit_push_rax
    call emit_pop_rcx
    mov rdi, IMPORT_CLOSEHANDLE
    call emit_call_import

    mov rdi, -32
    call emit_mov_eax_from_rbp_disp32        ; DWORD bytes written
    call emit_jmp_placeholder
    mov [rt_patch_b], rax

    call get_current_offset                  ; open failed -> 0
    mov rsi, rax
    mov rdi, [rt_patch_a]
    call patch_rel32_at_offset
    call emit_xor_rax_rax
    call get_current_offset
    mov rsi, rax
    mov rdi, [rt_patch_b]
    call patch_rel32_at_offset
    call emit_leave_ret

    ; ---------- RT_ALLOC(rcx = size) -> rax = pointer ----------
    ; Bump allocator over the heap reserved inside the image's writable data area.
    call get_current_offset
    mov [runtime_offsets + RT_ALLOC*8], rax
    call emit_push_rbp
    call emit_mov_rbp_rsp
    mov rdi, 0x20
    call emit_sub_rsp_imm32
    mov rdi, -8
    call emit_mov_rbp_disp32_from_rcx      ; size

    mov rdi, [heap_ptr_off]
    call emit_mov_rax_imm64_patch          ; rax = &bump
    call emit_mov_rcx_ptr_rax              ; rcx = used
    call emit_mov_r11_rcx                  ; r11 = used

    mov rdi, -8
    call emit_mov_rax_from_rbp_disp32      ; rax = size
    call emit_push_rax
    call emit_pop_rcx                      ; rcx = size
    call emit_mov_rax_r11                  ; rax = used
    call emit_add_rax_rcx                  ; rax = used + size
    mov rdi, HEAP_SIZE
    call emit_cmp_rax_imm32
    call emit_ja_placeholder
    mov [rt_j1], rax                       ; over capacity -> exit(1)
    call emit_mov_rcx_rax                  ; rcx = new used
    mov rdi, [heap_ptr_off]
    call emit_mov_rax_imm64_patch
    call emit_mov_ptr_rax_rcx              ; *&bump = new used

    mov rdi, [heap_area_off]
    call emit_mov_rax_imm64_patch
    call emit_add_rax_r11                  ; rax = heap_area + used
    call emit_leave_ret

    call get_current_offset                ; heap exhausted: exit(1)
    mov rsi, rax
    mov rdi, [rt_j1]
    call patch_rel32_at_offset
    mov rdi, 1
    call emit_mov_rcx_imm64
    mov rdi, RT_EXIT
    call emit_call_runtime
    call emit_leave_ret
    ; ---------- RT_READ_LINE() -> rax = one line from stdin (no terminator) ----------
    ; Reads a byte at a time through ReadFile so no C runtime is involved.
    call get_current_offset
    mov [runtime_offsets + RT_READ_LINE*8], rax
    call emit_push_rbp
    call emit_mov_rbp_rsp
    mov rdi, 0x60
    call emit_sub_rsp_imm32

    mov rdi, 256
    call emit_mov_rcx_imm64
    mov rdi, RT_ALLOC
    call emit_call_runtime
    mov rdi, -8
    call emit_mov_rbp_disp32_from_rax        ; buffer
    call emit_xor_rax_rax
    mov rdi, -32
    call emit_mov_rbp_disp32_from_rax        ; length = 0

    ; GetStdHandle(STD_INPUT_HANDLE = -10)
    mov rdi, 0xFFFFFFFFFFFFFFF6
    call emit_mov_rcx_imm64
    mov rdi, IMPORT_GETSTDHANDLE
    call emit_call_import
    mov rdi, -16
    call emit_mov_rbp_disp32_from_rax        ; handle

.rt_read_line_loop:
    call get_current_offset
    mov r13, rax
    mov rdi, -16
    call emit_mov_rax_from_rbp_disp32
    call emit_push_rax
    call emit_pop_rcx                        ; rcx = handle
    mov rdi, -8
    call emit_mov_rax_from_rbp_disp32
    call emit_push_rax
    call emit_pop_rdx                        ; rdx = buffer
    mov rdi, -32
    call emit_mov_r11_from_rbp_disp32
    call emit_mov_rax_r11
    call emit_add_rax_rdx
    call emit_push_rax
    call emit_pop_rdx                        ; rdx = buffer + length
    mov rdi, 1
    call emit_mov_r8_imm32
    mov rdi, -24
    call emit_lea_r9_rbp_disp8
    mov rdi, 32
    mov rsi, 0
    call emit_mov_rsp_disp32_imm32
    mov rdi, IMPORT_READFILE
    call emit_call_import

    mov rdi, -24
    mov rsi, 1
    call emit_cmp_dword_rbp_imm8
    call emit_jnz_placeholder
    mov [rt_j1], rax                         ; EOF
    mov rdi, -8
    call emit_mov_rax_from_rbp_disp32
    mov rdi, -32
    call emit_mov_rcx_from_rbp_disp32
    call emit_mov_al_ptr_rax_rcx
    mov rdi, 10
    call emit_cmp_al_imm8
    call emit_jz_placeholder
    mov [rt_j2], rax                         ; end of line
    mov rdi, -32
    call emit_mov_rax_from_rbp_disp32
    call emit_inc_rax
    mov rdi, -32
    call emit_mov_rbp_disp32_from_rax
    mov rdi, -32
    call emit_mov_rax_from_rbp_disp32
    mov rdi, 250
    call emit_mov_rcx_imm64
    call emit_cmp_rax_rcx
    call emit_jl_placeholder
    mov rdi, rax
    mov rsi, r13
    call patch_rel32_at_offset
    call get_current_offset                   ; too long: stop here
    mov rsi, rax
    mov rdi, [rt_j2]
    call patch_rel32_at_offset
    call get_current_offset
    mov rsi, rax
    mov rdi, [rt_j1]
    call patch_rel32_at_offset

    mov rdi, -8
    call emit_mov_rax_from_rbp_disp32
    mov rdi, -32
    call emit_mov_rcx_from_rbp_disp32
    call emit_terminate_indexed               ; buffer[length] = 0
    mov rdi, -8
    call emit_mov_rax_from_rbp_disp32
    call emit_leave_ret


    ; ---------- RT_MAP_NEW() -> rax = empty map ----------
    ; Layout: [capacity][count] then 64 * (key, value); key -1 means free.
    call get_current_offset
    mov [runtime_offsets + RT_MAP_NEW*8], rax
    call emit_push_rbp
    call emit_mov_rbp_rsp
    mov rdi, 0x20
    call emit_sub_rsp_imm32
    mov rdi, 1040
    call emit_mov_rcx_imm64
    mov rdi, RT_ALLOC
    call emit_call_runtime
    mov rdi, -8
    call emit_mov_rbp_disp32_from_rax
    mov rdi, 64
    call emit_mov_ptr_rax_imm32
    mov rdi, 0
    call emit_mov_ptr_rax_off8_imm32
    call emit_xor_r9_r9

.map_new_fill:
    call get_current_offset
    mov r13, rax
    mov rdi, 64
    call emit_cmp_r9_imm32
    call emit_jge_placeholder
    mov [rt_j1], rax
    call emit_mov_r11_r9
    call emit_shl_r11_4
    call emit_add_r11_16
    mov rdi, -8
    call emit_mov_rax_from_rbp_disp32
    call emit_add_rax_r11
    call emit_mov_r10_minus1
    call emit_mov_ptr_rax_r10
    call emit_inc_r9
    call emit_jmp_placeholder
    mov rdi, rax
    mov rsi, r13
    call patch_rel32_at_offset
    call get_current_offset
    mov rsi, rax
    mov rdi, [rt_j1]
    call patch_rel32_at_offset
    mov rdi, -8
    call emit_mov_rax_from_rbp_disp32
    call emit_leave_ret


    ; ---------- RT_MAP_SET(rcx = map, rdx = key, r8 = value) ----------
    ; idx = (key * 2654435761) & 63, then linear probing.
    call get_current_offset
    mov [runtime_offsets + RT_MAP_SET*8], rax
    call emit_push_rbp
    call emit_mov_rbp_rsp
    mov rdi, 0x30
    call emit_sub_rsp_imm32
    mov rdi, -8
    call emit_mov_rbp_disp32_from_rcx        ; map
    mov rdi, -16
    call emit_mov_rbp_disp32_from_rdx        ; key
    mov rdi, -24
    call emit_mov_rbp_disp32_from_r8         ; value
    mov rdi, 2654435761
    call emit_mov_r11_imm64
    mov rdi, -16
    call emit_mov_rax_from_rbp_disp32
    call emit_imul_rax_r11
    mov rdi, 63
    call emit_and_rax_imm8
    mov rdi, -32
    call emit_mov_rbp_disp32_from_rax        ; start index
    call emit_xor_r9_r9

.map_set_probe:
    call get_current_offset
    mov r13, rax
    mov rdi, 64
    call emit_cmp_r9_imm32
    call emit_jge_placeholder
    mov [rt_j1], rax                         ; full -> drop
    mov rdi, -32
    call emit_mov_r11_from_rbp_disp32
    call emit_add_r11_r9
    mov rdi, 63
    call emit_and_r11_imm8
    call emit_shl_r11_4
    call emit_add_r11_16
    mov rdi, -8
    call emit_mov_rax_from_rbp_disp32
    call emit_add_rax_r11
    call emit_mov_r10_ptr_rax
    call emit_cmp_r10_minus1
    call emit_jz_placeholder
    mov [rt_j2], rax                         ; free slot -> store
    mov rdi, -16
    call emit_mov_rcx_from_rbp_disp32
    call emit_cmp_r10_rcx
    call emit_jz_placeholder
    mov [rt_j3], rax                         ; same key -> overwrite
    call emit_inc_r9
    call emit_jmp_placeholder
    mov rdi, rax
    mov rsi, r13
    call patch_rel32_at_offset

    call get_current_offset                  ; store
    mov rsi, rax
    mov rdi, [rt_j2]
    call patch_rel32_at_offset
    call get_current_offset
    mov rsi, rax
    mov rdi, [rt_j3]
    call patch_rel32_at_offset
    call emit_mov_rcx_ptr_rax                ; old key
    mov rdi, -16
    call emit_mov_r10_from_rbp_disp32
    call emit_mov_ptr_rax_r10
    mov rdi, -24
    call emit_mov_r10_from_rbp_disp32
    call emit_mov_ptr_rax_off8_r10
    call emit_cmp_rcx_minus1
    call emit_jnz_placeholder
    mov [rt_j2], rax
    mov rdi, -8
    call emit_mov_rax_from_rbp_disp32
    call emit_add_qword_rax_off8_1
    call get_current_offset
    mov rsi, rax
    mov rdi, [rt_j2]
    call patch_rel32_at_offset
    call get_current_offset                  ; done
    mov rsi, rax
    mov rdi, [rt_j1]
    call patch_rel32_at_offset
    call emit_leave_ret


    ; ---------- RT_MAP_GET(rcx = map, rdx = key) -> rax = value, r8 = 1 when found ----------
    ; idx = (key * 2654435761) & 63, then linear probing.
    call get_current_offset
    mov [runtime_offsets + RT_MAP_GET*8], rax
    call emit_push_rbp
    call emit_mov_rbp_rsp
    mov rdi, 0x30
    call emit_sub_rsp_imm32
    mov rdi, -8
    call emit_mov_rbp_disp32_from_rcx        ; map
    mov rdi, -16
    call emit_mov_rbp_disp32_from_rdx        ; key
    mov rdi, 2654435761
    call emit_mov_r11_imm64
    mov rdi, -16
    call emit_mov_rax_from_rbp_disp32
    call emit_imul_rax_r11
    mov rdi, 63
    call emit_and_rax_imm8
    mov rdi, -24
    call emit_mov_rbp_disp32_from_rax        ; start index
    call emit_xor_r9_r9                      ; probe offset

.map_get_probe:
    call get_current_offset
    mov r13, rax
    mov rdi, 64
    call emit_cmp_r9_imm32
    call emit_jge_placeholder
    mov [rt_j1], rax                         ; table full -> miss
    mov rdi, -24
    call emit_mov_r11_from_rbp_disp32
    call emit_add_r11_r9
    mov rdi, 63
    call emit_and_r11_imm8
    call emit_shl_r11_4
    call emit_add_r11_16
    mov rdi, -8
    call emit_mov_rax_from_rbp_disp32
    call emit_add_rax_r11
    call emit_mov_r10_ptr_rax
    call emit_cmp_r10_minus1
    call emit_jz_placeholder
    mov [rt_j2], rax                         ; free slot -> miss
    mov rdi, -16
    call emit_mov_rcx_from_rbp_disp32
    call emit_cmp_r10_rcx
    call emit_jz_placeholder
    mov [rt_j3], rax                         ; hit
    call emit_inc_r9
    call emit_jmp_placeholder
    mov rdi, rax
    mov rsi, r13
    call patch_rel32_at_offset

    call get_current_offset                  ; miss
    mov rsi, rax
    mov rdi, [rt_j1]
    call patch_rel32_at_offset
    call get_current_offset
    mov rsi, rax
    mov rdi, [rt_j2]
    call patch_rel32_at_offset
    call emit_xor_rax_rax
    call emit_xor_r8_r8
    call emit_jmp_placeholder
    mov [rt_j4], rax

    call get_current_offset                  ; hit
    mov rsi, rax
    mov rdi, [rt_j3]
    call patch_rel32_at_offset
    call emit_mov_rax_ptr_rax_off8
    call emit_mov_r8_1
    call get_current_offset
    mov rsi, rax
    mov rdi, [rt_j4]
    call patch_rel32_at_offset
    call emit_leave_ret

; rdi = expression index -> rax = resolved static type (0 when unknown)
expr_type_full:
    push rbx
    push r12
    mov rbx, rdi
    mov rcx, [current_expr_type_ptr]
    mov rax, [rcx + rbx*8]
    test rax, rax
    jnz .done
    mov rdi, rbx
    call get_expr_ptr_codegen
    cmp qword [rax], EXPR_VARIABLE
    jne .zero
    mov rcx, [current_symbol_type_ptr]
    mov rdx, [rax+8]
    mov rax, [rcx + rdx*8]
    jmp .done
.zero:
    xor rax, rax
.done:
    pop r12
    pop rbx
    ret

expr_type_or_symbol:
    push rbx
    push r12
    mov rbx, rdi
    mov rcx, [current_expr_type_ptr]
    mov rax, [rcx + rbx*8]
    cmp rax, 2
    je .done
    test rax, rax
    jnz .done
    mov rdi, rbx
    call get_expr_ptr_codegen
    cmp qword [rax], EXPR_VARIABLE
    jne .unknown
    mov rcx, [current_symbol_type_ptr]
    mov rdx, [rax+8]
    mov rax, [rcx + rdx*8]
    jmp .done
.unknown:
    xor rax, rax
.done:
    pop r12
    pop rbx
    ret


    ret

; Emits every function body. The entry point is emitted first so that the image
; entry offset stays at the start of the code buffer.
emit_all_functions:
    push rbx
    push r13

    xor rbx, rbx
.loop:
    cmp rbx, [current_function_count]
    jae .done
    cmp qword [unix_target],0
    jne .ordinary
    cmp byte [function_external+rbx],0
    je .ordinary
    call get_current_offset
    mov [function_offsets+rbx*8],rax
    call win_emit_external
    jmp .next
.ordinary:
    mov rax, [current_function_bodies_ptr]
    mov r13, [rax + rbx*8]
    cmp r13, -1
    je .next

    call get_current_offset
    mov [function_offsets + rbx*8], rax
    mov [current_codegen_function], rbx
    mov qword [table_loop],0
    call emit_memo_entry
    test eax,eax
    jnz .next

    call emit_push_rbp
    call emit_mov_rbp_rsp
    mov rdi,[frame_size_bytes]
    cmp qword [memo_cache_target],-1
    je .ordinary_frame
    add rdi,48
    call emit_sub_rsp_imm32
    mov rdi,[frame_size_bytes]
    neg rdi
    sub rdi,16
    call emit_mov_rbp_disp32_imm32_zero
    jmp .no_frame
.ordinary_frame:
    call emit_sub_rsp_imm32
.no_frame:
    call emit_zero_locals
    call emit_store_params
    call t23_emit_fn_prologue
    mov rdi, r13
    call emit_statement_chain
    ; Falling off the end of a body returns 0.
    call emit_xor_rax_rax
    call t23_emit_fn_return
    call emit_leave_ret
    call emit_table_entry
.next:
    inc rbx
    jmp .loop
.done:
    call aff_flush
    pop r13
    pop rbx
    ret

; Resolves every recorded call site once all function offsets are known.
patch_call_sites:
    push rbx
    xor rbx, rbx
.loop:
    cmp rbx, [call_site_count]
    jae .done
    mov rdi, [call_site_pos + rbx*8]      ; offset of the disp32 field
    mov rax, [call_site_func + rbx*8]
    cmp rax, RT_MARKER
    jb .user_function
    sub rax, RT_MARKER
    mov rcx, [runtime_offsets + rax*8]
    jmp .have_target
.user_function:
    mov rcx, [function_offsets + rax*8]   ; target function offset
.have_target:
    mov rdx, rdi
    add rdx, 4
    sub rcx, rdx
    mov esi, ecx
    call patch_dword_at_offset
    inc rbx
    jmp .loop
.done:
    pop rbx
    ret

; Loads a symbol into rax. rdi = symbol index.
; Globals live in the static data area and are addressed absolutely (patched like
; rodata); function-scope names live in the current frame.
emit_load_symbol:
    push rbx
    mov rbx, rdi
    mov rax, [current_symbol_scope_ptr]
    cmp qword [rax + rbx*8], 0
    je .local
    mov rax, [current_symbol_data_ptr]
    mov rdi, [rax + rbx*8]
    add rdi, [global_area_off]
    call emit_mov_rax_imm64_patch
    call emit_mov_rax_ptr_from_rax
    pop rbx
    ret
.local:
    mov rdi, rbx
    call get_symbol_slot_disp32
    mov rdi, rax
    call emit_mov_rax_from_rbp_disp32
    pop rbx
    ret

; Emits `symbol += imm` / `symbol -= imm` as a single read-modify-write, which is
; what loop counters and accumulation statements compile to.
; rdi = symbol index, rsi = OP_ADD or OP_SUB, rdx = immediate
emit_compound_assign_imm:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx

    mov rax, [current_symbol_scope_ptr]
    cmp qword [rax + rbx*8], 0
    je .local

    ; global: absolute address through the data-patch table
    mov rax, [current_symbol_data_ptr]
    mov rdi, [rax + rbx*8]
    add rdi, [global_area_off]
    call emit_mov_rax_imm64_patch
    mov rdi, r13
    cmp r12, OP_ADD
    je .global_add
    call emit_sub_qword_ptr_rax_imm32
    jmp .done
.global_add:
    call emit_add_qword_ptr_rax_imm32
    jmp .done

.local:
    mov rdi, rbx
    call get_symbol_slot_disp32
    mov rdi, rax                     ; frame displacement
    mov rsi, r13                     ; immediate
    cmp r12, OP_ADD
    je .local_add
    call emit_sub_qword_rbp_imm32
    jmp .done
.local_add:
    call emit_add_qword_rbp_imm32
.done:
    pop r13
    pop r12
    pop rbx
    ret

; Stores rax into a symbol. rdi = symbol index.
emit_store_symbol:
    push rbx
    mov rbx, rdi
    mov rax, [current_symbol_scope_ptr]
    cmp qword [rax + rbx*8], 0
    je .local
    call emit_mov_rdx_rax
    mov rax, [current_symbol_data_ptr]
    mov rdi, [rax + rbx*8]
    add rdi, [global_area_off]
    call emit_mov_rax_imm64_patch
    call emit_mov_ptr_rax_rdx
    pop rbx
    ret
.local:
    mov rdi, rbx
    call get_symbol_slot_disp32
    mov rdi, rax
    call emit_mov_rbp_disp32_from_rax
    pop rbx
    ret

; ==================== Register-allocating expression evaluator ====================
;
; Only two register classes are in play here: the seven caller-saved registers below
; form a stack that mirrors expression nesting depth, so a binary node evaluates its
; left child at depth d and its right child at depth d+1 and combines them in place.
; Anything outside the supported shapes (calls, division, deep trees) falls back to
; the proven stack evaluator, which keeps this change safe.

emit_reg_id:
    ; rdi = depth (0..6) -> rax = register id
    lea rcx, [register_stack]
    movzx eax, byte [rcx + rdi]
    ret

; rdi = expression index, rsi = depth budget
; Returns 1 when the whole subtree can be evaluated in registers.
can_reg_alloc:
    mov rcx, [current_expr_type_ptr]
    mov rdx, [rcx + rdi*8]
    cmp rdx, 4
    jne .ra_ok
    xor rax, rax
    ret
.ra_ok:
    push rbx
    push r12
    mov r12, rsi
    cmp r12, 0
    jle .no
    call get_expr_ptr_codegen
    mov rbx, rax
    mov rcx, [rbx]
    cmp rcx, EXPR_NUMBER
    je .yes
    cmp rcx, EXPR_VARIABLE
    je .yes
    cmp rcx, EXPR_BINARY
    jne .no
    mov rax, [rbx+8]
    cmp rax, OP_ADD
    je .binary
    cmp rax, OP_SUB
    je .binary
    cmp rax, OP_MUL
    je .binary
    cmp rax, OP_EQ
    je .binary
    cmp rax, OP_NE
    je .binary
    cmp rax, OP_LT
    je .binary
    cmp rax, OP_LE
    je .binary
    cmp rax, OP_GT
    je .binary
    cmp rax, OP_GE
    jne .no
.binary:
    dec r12
    mov rdi, [rbx+16]
    mov rsi, r12
    call can_reg_alloc
    test rax, rax
    jz .no
    mov rdi, [rbx+24]
    mov rsi, r12
    call can_reg_alloc
    jmp .done
.yes:
    mov rax, 1
    jmp .done
.no:
    xor rax, rax
.done:
    pop r12
    pop rbx
    ret

; mov reg, [reg]
emit_load_reg_ptr_reg:
    push rbx
    mov rbx, rdi
    mov rdi, 0
    mov rsi, rbx
    shr rsi, 3
    and rsi, 1
    call emit_rex
    mov al, 0x8B
    call write_byte
    mov al, 0x00                 ; mod = 00 -> memory operand [reg]
    mov rcx, rbx
    and rcx, 7
    shl rcx, 3
    or al, cl
    mov rcx, rbx
    and rcx, 7
    or al, cl
    call write_byte
    pop rbx
    ret

; Entry point used everywhere: allocate registers when possible, else use the stack.
; rdi = expression index; the value ends up in rax.
; rdi = binary node of a string == / != / < / <= / > / >=; result in rax (1 / 0)
emit_string_compare:
    push rbx
    push r13
    call get_expr_ptr_codegen
    mov r13, rax
    mov rdi, [r13+16]
    call emit_expr
    call emit_push_rax
    mov rdi, [r13+24]
    call emit_expr
    call emit_push_rax
    call emit_pop_rdx                 ; right pointer
    call emit_pop_rcx                 ; left pointer
    mov rax, [r13+8]
    cmp rax, OP_EQ
    je .str_eq_ne
    cmp rax, OP_NE
    je .str_eq_ne
    ; Lexicographical compare loop:
    ; loop: movzx eax, byte [rcx]; movzx r8d, byte [rdx]; cmp eax, r8d; jne +12; test eax, eax; je +8; inc rcx; inc rdx; jmp -24
    mov al, 0x0F
    call write_byte
    mov al, 0xB6
    call write_byte
    mov al, 0x01
    call write_byte
    mov al, 0x44
    call write_byte
    mov al, 0x0F
    call write_byte
    mov al, 0xB6
    call write_byte
    mov al, 0x02
    call write_byte
    mov al, 0x44
    call write_byte
    mov al, 0x39
    call write_byte
    mov al, 0xC0
    call write_byte
    mov al, 0x75
    call write_byte
    mov al, 0x0C
    call write_byte
    mov al, 0x85
    call write_byte
    mov al, 0xC0
    call write_byte
    mov al, 0x74
    call write_byte
    mov al, 0x08
    call write_byte
    mov al, 0x48
    call write_byte
    mov al, 0xFF
    call write_byte
    mov al, 0xC1
    call write_byte
    mov al, 0x48
    call write_byte
    mov al, 0xFF
    call write_byte
    mov al, 0xC2
    call write_byte
    mov al, 0xEB
    call write_byte
    mov al, 0xE8
    call write_byte
    ; sub eax, r8d (sets signed flags for < <= > >=)
    mov al, 0x44
    call write_byte
    mov al, 0x29
    call write_byte
    mov al, 0xC0
    call write_byte
    mov rax, [r13+8]
    mov bl, 0x9C                      ; setl
    cmp rax, OP_LT
    je .str_setcc
    mov bl, 0x9E                      ; setle
    cmp rax, OP_LE
    je .str_setcc
    mov bl, 0x9F                      ; setg
    cmp rax, OP_GT
    je .str_setcc
    mov bl, 0x9D                      ; setge
.str_setcc:
    mov al, 0x0F
    call write_byte
    mov al, bl
    call write_byte
    mov al, 0xC0
    call write_byte
    mov al, 0x48
    call write_byte
    mov al, 0x0F
    call write_byte
    mov al, 0xB6
    call write_byte
    mov al, 0xC0
    call write_byte
    jmp .done
.str_eq_ne:
    mov rdi, RT_STRCMP
    call emit_call_runtime
    cmp qword [r13+8], OP_NE
    jne .done
    call emit_xor_rax_imm1            ; != is the inverse
.done:
    pop r13
    pop rbx
    ret

; rdi = binary node of a string concatenation; result pointer in rax
emit_string_concat:
    push rbx
    push r13
    call get_expr_ptr_codegen
    mov r13, rax
    mov rdi, [r13+16]
    call emit_expr
    call emit_push_rax
    mov rdi, [r13+24]
    call emit_expr
    call emit_push_rax
    call emit_pop_rdx                 ; right pointer
    call emit_pop_rcx                 ; left pointer
    call t23_emit_strcat
    pop r13
    pop rbx
    ret

; Entry point used everywhere: string comparison, then constant folding, then the
; register allocator, then the proven stack evaluator. rdi = expression index.
emit_expr:
    push rdi
    push rbx
    call get_expr_ptr_codegen
    mov rbx, rax
    cmp qword [rbx], EXPR_BINARY
    jne .plain
    mov rcx, [rbx+8]
    cmp rcx, OP_EQ
    je .maybe_string
    cmp rcx, OP_NE
    je .maybe_string
    cmp rcx, OP_LT
    je .maybe_string
    cmp rcx, OP_LE
    je .maybe_string
    cmp rcx, OP_GT
    je .maybe_string
    cmp rcx, OP_GE
    je .maybe_string
    cmp rcx, OP_ADD
    je .maybe_concat
    jmp .plain
.maybe_concat:
    mov rdi, [rbx+16]
    mov rcx, [current_expr_type_ptr]
    mov rax, [rcx + rdi*8]
    cmp rax, 2
    jne .plain
    pop rbx
    pop rdi
    push rdi
    call emit_string_concat
    pop rdi
    mov rax, 1
    ret
.maybe_string:
    mov rdi, [rbx+16]
    call expr_type_or_symbol
    cmp rax, 2
    je .string_compare
    mov rdi, [rbx+24]
    call expr_type_or_symbol
    cmp rax, 2
    jne .plain
.string_compare:
    pop rbx
    pop rdi                           ; the expression index, as emit_string_compare wants
    push rdi
    call emit_string_compare
    pop rdi
    mov rax, 1
    ret

.plain:
    pop rbx
    pop rdi
    push rdi
    mov rsi, 7
    call can_reg_alloc
    pop rdi
    test rax, rax
    jz emit_expr_stack
    push rdi
    mov rsi, 0
    call emit_expr_reg
    pop rdi
    mov rax, 1
    ret

; rdi = expression index, rsi = depth. Result in REGS[depth].
emit_expr_reg:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov r12, rdi
    mov r13, rsi

    ; constant folding first: a constant subtree becomes one immediate load
    call try_const_expr
    test rax, rax
    jz .dispatch
    mov rbx, rdx
    mov rdi, r13
    call emit_reg_id
    mov rsi, rax
    mov rdi, rbx
    call emit_mov_reg_imm64
    jmp .done

.dispatch:
    mov rdi, r12
    call get_expr_ptr_codegen
    mov rcx, [rax]
    cmp rcx, EXPR_NUMBER
    je .number
    cmp rcx, EXPR_VARIABLE
    je .variable
    cmp rcx, EXPR_BINARY
    je .binary
    jmp .done

.number:
    mov rbx, [rax+8]
    mov rdi, r13
    call emit_reg_id
    mov rsi, rax
    mov rdi, rbx
    call emit_mov_reg_imm64
    jmp .done

.variable:
    mov rbx, rax
    mov rcx, [rbx+8]                 ; symbol index
    mov rax, [current_symbol_scope_ptr]
    cmp qword [rax + rcx*8], 0
    je .variable_local
    ; global: load the absolute address, then dereference the same register
    mov rax, [current_symbol_data_ptr]
    mov rbx, [rax + rcx*8]
    add rbx, [global_area_off]
    mov rdi, r13
    call emit_reg_id
    mov rsi, rax
    mov rdi, rbx
    call emit_mov_reg_imm64_patch
    mov rdi, r13
    call emit_reg_id
    mov rdi, rax
    call emit_load_reg_ptr_reg
    jmp .done
.variable_local:
    mov rdi, rcx
    call get_symbol_slot_disp32
    mov rbx, rax
    mov rdi, r13
    call emit_reg_id
    mov rsi, rax
    mov rdi, rbx
    call emit_mov_reg_rbp_disp32
    jmp .done

.binary:
    mov rbx, rax
    mov rdi, [rbx+16]
    mov rsi, r13
    call emit_expr_reg
    mov rdi, [rbx+24]
    mov rsi, r13
    inc rsi
    call emit_expr_reg
    ; dst = REGS[depth] in r14, src = REGS[depth+1] in r15
    mov rdi, r13
    call emit_reg_id
    mov r14, rax
    mov rdi, r13
    inc rdi
    call emit_reg_id
    mov r15, rax
    mov rax, [rbx+8]
    cmp rax, OP_ADD
    je .add
    cmp rax, OP_SUB
    je .sub
    cmp rax, OP_MUL
    je .mul
    cmp rax, OP_BIT_AND
    je .bitand
    cmp rax, OP_BIT_OR
    je .bitor
    cmp rax, OP_BIT_XOR
    je .bitxor
    cmp rax, OP_EQ
    je .eq
    cmp rax, OP_NE
    je .ne
    cmp rax, OP_LT
    je .lt
    cmp rax, OP_LE
    je .le
    cmp rax, OP_GT
    je .gt
    jmp .ge
.add:
    mov rdi, r14
    mov rsi, r15
    mov rdx, 0x01
    call emit_alu_reg_reg
    jmp .done
.sub:
    mov rdi, r14
    mov rsi, r15
    mov rdx, 0x29
    call emit_alu_reg_reg
    jmp .done
.mul:
    mov rdi, r14
    mov rsi, r15
    call emit_imul_reg_reg
    jmp .done
.bitand:
    mov rdi, r14
    mov rsi, r15
    mov rdx, 0x21
    call emit_alu_reg_reg
    jmp .done
.bitor:
    mov rdi, r14
    mov rsi, r15
    mov rdx, 0x09
    call emit_alu_reg_reg
    jmp .done
.bitxor:
    mov rdi, r14
    mov rsi, r15
    mov rdx, 0x31
    call emit_alu_reg_reg
    jmp .done
.eq:
    mov rsi, 0x94
    jmp .compare
.ne:
    mov rsi, 0x95
    jmp .compare
.lt:
    mov rsi, 0x9C
    jmp .compare
.le:
    mov rsi, 0x9E
    jmp .compare
.gt:
    mov rsi, 0x9F
    jmp .compare
.ge:
    mov rsi, 0x9D
.compare:
    push rsi
    mov rdi, r14
    mov rsi, r15
    mov rdx, 0x39
    call emit_alu_reg_reg
    pop rsi
    mov rdi, r14
    call emit_setcc_reg
.done:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; Recursive constant evaluation. rdi = expression index.
; Returns rax = 1 with the value in rdx when the subtree is constant, else rax = 0.
try_const_expr:
    push rbx
    push r12
    push r13
    push r14

    cmp qword [fold_context],-1
    je .ordinary
    cmp qword [fold_budget],0
    je .not_const
    dec qword [fold_budget]
.ordinary:
    mov rbx, rdi
    call get_expr_ptr_codegen
    mov rcx, [rax]
    cmp rcx, EXPR_NUMBER
    je .number
    cmp rcx, EXPR_VARIABLE
    je .variable
    cmp rcx, EXPR_BINARY
    jne .not_const

    mov r12, rax
    mov rdi, [r12+16]
    call try_const_expr
    test rax, rax
    jz .not_const
    mov r13, rdx                 ; left value

    mov rdi, [r12+24]
    call try_const_expr
    test rax, rax
    jz .not_const
    mov r14, rdx                 ; right value

    mov rax, [r12+8]
    cmp rax, OP_ADD
    je .add
    cmp rax, OP_SUB
    je .sub
    cmp rax, OP_MUL
    je .mul
    cmp rax, OP_DIV
    je .div
    cmp rax, OP_MOD
    je .mod
    cmp rax, OP_EQ
    je .eq
    cmp rax, OP_NE
    je .ne
    cmp rax, OP_LT
    je .lt
    cmp rax, OP_LE
    je .le
    cmp rax, OP_GT
    je .gt
    cmp rax, OP_GE
    je .ge
    jmp .not_const

.add:
    mov rdx, r13
    add rdx, r14
    jmp .ok
.sub:
    mov rdx, r13
    sub rdx, r14
    jmp .ok
.mul:
    mov rdx, r13
    imul rdx, r14
    jmp .ok
.div:
.mod:
    test r14,r14
    jz .not_const
    mov rax,r13
    cmp r14,-1
    jne .safe
    neg rax
    jo .not_const                 ; preserve INT_MIN / -1 as a runtime trap
    mov rax,r13
.safe:
    cqo
    idiv r14
    cmp qword [r12+8],OP_DIV
    cmove rdx,rax
    jmp .ok
.eq:
    xor edx, edx
    cmp r13, r14
    sete dl
    jmp .ok
.ne:
    xor edx, edx
    cmp r13, r14
    setne dl
    jmp .ok
.lt:
    xor edx, edx
    cmp r13, r14
    setl dl
    jmp .ok
.le:
    xor edx, edx
    cmp r13, r14
    setle dl
    jmp .ok
.gt:
    xor edx, edx
    cmp r13, r14
    setg dl
    jmp .ok
.ge:
    xor edx, edx
    cmp r13, r14
    setge dl
    jmp .ok

.variable:
    mov rcx,[fold_context]
    cmp rcx,-1
    je .not_const
    mov rax,[rax+8]
    mov rdx,[fold_iteration]
    cmp rax,[prefix_index+rcx*8]
    je .ok
    mov rcx,[prefix_root+rcx*8]
    cmp rax,[rcx+8]
    jne .not_const
    mov rdx,[fold_value]
    jmp .ok
.number:
    mov rdx, [rax+8]
.ok:
    mov rax, 1
    jmp .done
.not_const:
    xor rax, rax
.done:
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

%include "compiler/surface_codegen.inc"
%include "compiler/width_codegen.inc"

emit_expr_stack:
    push rbx
    push r12
    push r13
    mov r12, rdi
    call get_expr_ptr_codegen
    mov rbx, rax
    mov rax, [rbx]
    cmp rax, EXPR_NUMBER
    je .number
    cmp rax, EXPR_STRING
    je .string
    cmp rax, EXPR_VARIABLE
    je .variable
    cmp rax, EXPR_BINARY
    je .binary
    cmp rax, EXPR_CALL
    je .call_expr
    cmp rax, EXPR_OK
    je .ok_expr
    cmp rax, EXPR_ERR
    je .err_expr
    cmp rax, EXPR_IS_OK
    je .is_ok_expr
    cmp rax, EXPR_ERR_CODE
    je .err_code_expr
    cmp rax, EXPR_TRY
    je .try_expr
    cmp rax,47
    je .error_status
    cmp rax,45
    je .width
    cmp rax,46
    je .unsigned
    cmp rax, EXPR_ARGS
    je .args_expr
    cmp rax, EXPR_COPY
    je .copy_expr
    cmp rax, EXPR_ARGC
    je .argc_expr
    cmp rax, EXPR_ARGV
    je .argv_expr
    cmp rax, EXPR_TO_FLOAT
    je .to_float_expr
    cmp rax, EXPR_TO_INT
    je .to_int_expr
    cmp rax, EXPR_SQRT
    je .sqrt_expr
    cmp rax, EXPR_ABS
    je .abs_expr
    cmp rax, EXPR_MAP_NEW
    je .map_new_expr
    cmp rax, EXPR_MAP_HAS
    je .map_has_expr
    cmp rax, EXPR_READ_LINE
    je .read_line_expr
    cmp rax, EXPR_ARRAY
    je .array_expr
    cmp rax, EXPR_TUPLE
    je .array_expr
    cmp rax, EXPR_INDEX
    je .index_expr
    cmp rax, EXPR_LEN
    je .len_expr
    cmp rax, EXPR_READ_FILE
    je .read_file_expr
    cmp rax, EXPR_VEC_NEW
    je .vec_new_expr
    cmp rax, EXPR_VEC_PUSH
    je .vec_push_expr
    cmp rax, EXPR_VEC_POP
    je .vec_pop_expr
    cmp rax, EXPR_SLICE
    je .slice_expr
    cmp rax, EXPR_CHAR_AT
    je .char_at_expr
    cmp rax, EXPR_INT_TO_STR
    je .int_to_str_expr
    cmp rax, EXPR_STR_FIND
    je .str_find_expr
    cmp rax, EXPR_FN_REF
    je .fn_ref_expr
    cmp rax, EXPR_CLOSURE
    je .closure_expr
    cmp rax, EXPR_INDIRECT_CALL
    je .indirect_call_expr
    cmp rax, EXPR_SMAP_NEW
    je .smap_new_expr
    cmp rax, EXPR_MEM_READ
    je .mem_read_expr
    cmp rax, EXPR_ADDR_OF
    je .addr_of_expr
    cmp rax, EXPR_DEREF
    je .deref_expr
    cmp rax, EXPR_TERNARY
    je .ternary_expr
    cmp rax, EXPR_DLL_LOAD
    je .dll_load_expr
    cmp rax, EXPR_DLL_CALL
    je .dll_call_expr
    cmp rax, EXPR_FREE
    je .free_expr
    xor rax, rax
    jmp .done

.width:
    mov rdi,[rbx+8]
    call emit_expr
    mov rdi,r12
    call expr_type_full
    call emit_width
    mov eax,1
    jmp .done
.unsigned:
    mov rdi,[rbx+16]
    call emit_expr
    call emit_push_rax
    mov rdi,[rbx+24]
    call emit_expr
    call emit_pop_rcx
    mov rax,[rbx+8]
    call emit_unsigned
    mov eax,1
    jmp .done
.free_expr:
    call t23_emit_free_expr
    mov rax, 1
    jmp .done

.dll_load_expr:
    ; [8] = dll path string expr -> LoadLibraryA(rcx = path)
    mov rdi, [rbx+8]
    call emit_expr
    call emit_mov_rcx_rax
    mov rdi, IMPORT_LOADLIBRARYA
    call emit_call_import
    mov rax, 1
    jmp .done

.dll_call_expr:
    ; [8] = dll handle expr, [16] = call_arg_pool start (slot 0 = proc name string), [24] = total count (1 + nargs)
    push r14
    push r15
    mov r12, [rbx+16]                    ; pool start
    mov r13, [rbx+24]                    ; 1 + nargs
    ; Step 1: GetProcAddress(dll_handle, proc_name)
    mov rdi, [rbx+8]
    call emit_expr
    call emit_push_rax                   ; dll handle
    mov rdi, [current_call_args_ptr]
    mov rdi, [rdi + r12*8]               ; proc_name string expr
    call emit_expr
    call emit_mov_rdx_rax                ; rdx = proc_name
    call emit_pop_rcx                    ; rcx = dll handle
    mov rdi, IMPORT_GETPROCADDRESS
    call emit_call_import                ; rax = proc address
    ; Step 2: evaluate args 1..r13-1, call proc address
    dec r13                              ; r13 = real arg count
    inc r12                              ; r12 = first real arg in pool
    cmp r13, 4
    ja .dcall_stack
    call emit_push_rax                   ; save proc address on stack
    xor r14, r14
.dcall_eval:
    cmp r14, r13
    jae .dcall_pop
    mov rdi, [current_call_args_ptr]
    mov rcx, r12
    add rcx, r14
    mov rdi, [rdi + rcx*8]
    call emit_expr
    call emit_push_rax
    inc r14
    jmp .dcall_eval
.dcall_pop:
    mov r14, r13
.dcall_pop_loop:
    test r14, r14
    jz .dcall_invoke
    dec r14
    cmp r14, 0
    je .dcall_rcx
    cmp r14, 1
    je .dcall_rdx
    cmp r14, 2
    je .dcall_r8
    call emit_pop_r9
    jmp .dcall_pop_loop
.dcall_rcx:
    call emit_pop_rcx
    jmp .dcall_pop_loop
.dcall_rdx:
    call emit_pop_rdx
    jmp .dcall_pop_loop
.dcall_r8:
    call emit_pop_r8
    jmp .dcall_pop_loop
.dcall_invoke:
    call emit_pop_rax                    ; proc address
    ; call rax (FF D0)
    mov al, 0xFF
    call write_byte
    mov al, 0xD0
    call write_byte
    pop r15
    pop r14
    mov rax, 1
    jmp .done
.dcall_stack:
    ; >4 args: save proc addr at top of reserved stack area
    mov r15, r13
    sub r15, 4
    mov rdi, r15
    shl rdi, 3
    add rdi, 48
    and rdi, -16
    push rdi
    call emit_push_rax                   ; temp push proc addr
    mov rdi, [rsp]
    call emit_sub_rsp_imm32
    ; Actually simpler: mov r11, rax before sub rsp? No, args clobber r11. Pop into [rsp+delta-8]!
    ; Load from [rsp + delta] (where we pushed proc addr before sub rsp!)
    mov r14, r13
.dcall_extra:
    dec r14
    cmp r14, 3
    jbe .dcall_first4
    mov rdi, [current_call_args_ptr]
    mov rcx, r12
    add rcx, r14
    mov rdi, [rdi + rcx*8]
    call emit_expr
    mov rdi, r14
    sub rdi, 4
    shl rdi, 3
    add rdi, 32
    call emit_mov_rsp_disp32_from_rax
    jmp .dcall_extra
.dcall_first4:
    mov r14, 4
.dcall_first4_loop:
    dec r14
    mov rdi, [current_call_args_ptr]
    mov rcx, r12
    add rcx, r14
    mov rdi, [rdi + rcx*8]
    call emit_expr
    call emit_push_rax
    test r14, r14
    jnz .dcall_first4_loop
    call emit_pop_rcx
    call emit_pop_rdx
    call emit_pop_r8
    call emit_pop_r9
    ; mov rax, [rsp + delta] (48 8B 84 24 <disp32>)
    mov al, 0x48
    call write_byte
    mov al, 0x8B
    call write_byte
    mov al, 0x84
    call write_byte
    mov al, 0x24
    call write_byte
    mov rdi, [rsp]
    call write_dword
    mov al, 0xFF
    call write_byte
    mov al, 0xD0
    call write_byte
    pop rdi
    add rdi, 8                           ; also discard temp pushed proc addr
    call emit_add_rsp_imm32
    pop r15
    pop r14
    mov rax, 1
    jmp .done

.addr_of_expr:
    ; [8] = symbol index
    mov rdi, [rbx+8]
    mov rax, [current_symbol_scope_ptr]
    cmp qword [rax + rdi*8], 0
    je .addr_local
    mov rax, [current_symbol_data_ptr]
    mov rdi, [rax + rdi*8]
    add rdi, [global_area_off]
    call emit_mov_rax_imm64_patch
    mov rax, 1
    jmp .done
.addr_local:
    call get_symbol_slot_disp32
    ; lea rax, [rbp + disp32] (48 8D 85 <disp32>)
    push rax
    mov al, 0x48
    call write_byte
    mov al, 0x8D
    call write_byte
    mov al, 0x85
    call write_byte
    pop rdi
    call write_dword
    mov rax, 1
    jmp .done

.deref_expr:
    ; [8] = ptr expr -> mov rax, [rax] (48 8B 00)
    mov rdi, [rbx+8]
    call emit_expr
    mov al, 0x48
    call write_byte
    mov al, 0x8B
    call write_byte
    mov al, 0x00
    call write_byte
    mov rax, 1
    jmp .done

.mem_read_expr:
    ; [8] = addr expr, [16] = size expr (1, 2, 4, or 8)
    mov rdi, [rbx+8]
    call emit_expr
    call emit_push_rax                   ; addr
    mov rdi, [rbx+16]
    call emit_expr                       ; rax = size
    call emit_pop_rcx                    ; rcx = addr
    mov al, 0x48
    call write_byte
    mov al, 0x83
    call write_byte
    mov al, 0xF8
    call write_byte
    mov al, 0x01
    call write_byte
    call emit_jz_placeholder
    mov r12, rax                         ; is1_patch
    mov al, 0x48
    call write_byte
    mov al, 0x83
    call write_byte
    mov al, 0xF8
    call write_byte
    mov al, 0x02
    call write_byte
    call emit_jz_placeholder
    mov r13, rax                         ; is2_patch
    mov al, 0x48
    call write_byte
    mov al, 0x83
    call write_byte
    mov al, 0xF8
    call write_byte
    mov al, 0x04
    call write_byte
    call emit_jz_placeholder
    push rax                             ; is4_patch
    ; default 8 bytes: mov rax, [rcx] (48 8B 01)
    mov al, 0x48
    call write_byte
    mov al, 0x8B
    call write_byte
    mov al, 0x01
    call write_byte
    call emit_jmp_placeholder
    push rax                             ; end1
    ; is1: movzx eax, byte [rcx] (0F B6 01)
    call get_current_offset
    mov rsi, rax
    mov rdi, r12
    call patch_rel32_at_offset
    mov al, 0x0F
    call write_byte
    mov al, 0xB6
    call write_byte
    mov al, 0x01
    call write_byte
    call emit_jmp_placeholder
    push rax                             ; end2
    ; is2: movzx eax, word [rcx] (0F B7 01)
    call get_current_offset
    mov rsi, rax
    mov rdi, r13
    call patch_rel32_at_offset
    mov al, 0x0F
    call write_byte
    mov al, 0xB7
    call write_byte
    mov al, 0x01
    call write_byte
    call emit_jmp_placeholder
    push rax                             ; end3
    ; is4: mov eax, [rcx] (8B 01)
    call get_current_offset
    mov rsi, rax
    mov rdi, [rsp+24]                    ; is4_patch
    call patch_rel32_at_offset
    mov al, 0x8B
    call write_byte
    mov al, 0x01
    call write_byte
    ; end:
    call get_current_offset
    mov r12, rax
    pop rdi                              ; end3
    mov rsi, r12
    call patch_rel32_at_offset
    pop rdi                              ; end2
    mov rsi, r12
    call patch_rel32_at_offset
    pop rdi                              ; end1
    mov rsi, r12
    call patch_rel32_at_offset
    pop rdi                              ; discard is4_patch
    mov rax, 1
    jmp .done

.ternary_expr:
    ; [8] = cond, [16] = then_expr, [24] = else_expr (stack-safe for nested ternaries)
    mov rdi, [rbx+8]
    call emit_expr
    test rax, rax
    jz .fail
    call emit_test_rax_rax
    call emit_jz_placeholder
    push rax                             ; else_patch
    mov rdi, [rbx+16]
    call emit_expr
    test rax, rax
    jz .tern_pop1_fail
    call emit_jmp_placeholder
    push rax                             ; end_patch
    call get_current_offset
    mov rsi, rax
    mov rdi, [rsp+8]                     ; else_patch
    call patch_rel32_at_offset
    mov rdi, [rbx+24]
    call emit_expr
    test rax, rax
    jz .tern_pop2_fail
    call get_current_offset
    mov rsi, rax
    pop rdi                              ; end_patch
    call patch_rel32_at_offset
    pop rdi                              ; discard else_patch
    mov rax, 1
    jmp .done
.tern_pop2_fail:
    pop rdi
.tern_pop1_fail:
    pop rdi
    jmp .fail

.smap_new_expr:
    ; Allocate 8 + 1024*16 = 16392 bytes, zero with rep stosq (2049 qwords)
    mov rdi, 16392
    call emit_mov_rcx_imm64
    call t23_emit_slab_alloc
    call emit_push_rax                   ; save map ptr
    ; push rdi (57); mov rdi, rax (48 89 C7); xor eax, eax (31 C0); mov ecx, 2049 (B9 01 08 00 00); rep stosq (F3 48 AB); pop rdi (5F)
    mov al, 0x57
    call write_byte
    mov al, 0x48
    call write_byte
    mov al, 0x89
    call write_byte
    mov al, 0xC7
    call write_byte
    mov al, 0x31
    call write_byte
    mov al, 0xC0
    call write_byte
    mov al, 0xB9
    call write_byte
    mov edi, 2049
    call write_dword
    mov al, 0xF3
    call write_byte
    mov al, 0x48
    call write_byte
    mov al, 0xAB
    call write_byte
    mov al, 0x5F
    call write_byte
    call emit_pop_rax
    mov rax, 1
    jmp .done

.fn_ref_expr:
    ; Allocate 16-byte closure object: [0]=1 (len), [8]=&fn
    mov rdi, 16
    call emit_mov_rcx_imm64
    call t23_emit_slab_alloc
    call emit_push_rax
    mov rdi, 1
    call emit_mov_ptr_rax_imm32
    mov rdi, [rbx+8]
    call emit_lea_rax_function_patch
    call emit_mov_rcx_rsp_ptr
    mov rdi, 8
    call emit_mov_ptr_rcx_rax_disp32
    call emit_pop_rax
    mov rax, 1
    jmp .done

.closure_expr:
    ; [8]=fn_idx, [16]=cap_start (in array_item_pool), [24]=cap_count
    mov r13, [rbx+24]                    ; cap_count
    mov rdi, r13
    add rdi, 2
    shl rdi, 3
    call emit_mov_rcx_imm64              ; (cap_count + 2) * 8 bytes
    call t23_emit_slab_alloc
    call emit_push_rax                   ; closure ptr on stack
    mov rdi, r13
    inc rdi
    call emit_mov_ptr_rax_imm32          ; [0] = cap_count + 1
    mov rdi, [rbx+8]
    call emit_lea_rax_function_patch
    call emit_mov_rcx_rsp_ptr
    mov rdi, 8
    call emit_mov_ptr_rcx_rax_disp32     ; [8] = &fn
    xor r12, r12
.closure_cap_loop:
    cmp r12, r13
    jae .closure_cap_done
    mov rdi, [current_array_pool_ptr]
    mov rcx, [rbx+16]
    add rcx, r12
    mov rdi, [rdi + rcx*8]
    call emit_expr
    call emit_mov_rcx_rsp_ptr
    mov rdi, r12
    add rdi, 2
    shl rdi, 3
    call emit_mov_ptr_rcx_rax_disp32     ; [16 + i*8] = cap_i
    inc r12
    jmp .closure_cap_loop
.closure_cap_done:
    call emit_pop_rax
    mov rax, 1
    jmp .done

.indirect_call_expr:
    ; [8]=callee expr, [16]=arg_start (call_arg_pool), [24]=arg_count
    push r14
    push r15
    mov r12, [rbx+16]
    mov r13, [rbx+24]
    cmp r13, 4
    ja .icall_stack
    mov rdi, [rbx+8]
    call emit_expr
    call emit_push_rax                   ; closure ptr
    xor r14, r14
.icall_eval:
    cmp r14, r13
    jae .icall_pop
    mov rdi, [current_call_args_ptr]
    mov rcx, r12
    add rcx, r14
    mov rdi, [rdi + rcx*8]
    call emit_expr
    call emit_push_rax
    inc r14
    jmp .icall_eval
.icall_pop:
    mov r14, r13
.icall_pop_loop:
    test r14, r14
    jz .icall_invoke
    dec r14
    cmp r14, 0
    je .icall_rcx
    cmp r14, 1
    je .icall_rdx
    cmp r14, 2
    je .icall_r8
    call emit_pop_r9
    jmp .icall_pop_loop
.icall_rcx:
    call emit_pop_rcx
    jmp .icall_pop_loop
.icall_rdx:
    call emit_pop_rdx
    jmp .icall_pop_loop
.icall_r8:
    call emit_pop_r8
    jmp .icall_pop_loop
.icall_invoke:
    ; pop r11 (41 5B)
    mov al, 0x41
    call write_byte
    mov al, 0x5B
    call write_byte
    ; mov rax, [r11 + 8] (49 8B 43 08)
    mov al, 0x49
    call write_byte
    mov al, 0x8B
    call write_byte
    mov al, 0x43
    call write_byte
    mov al, 0x08
    call write_byte
    ; call rax (FF D0)
    mov al, 0xFF
    call write_byte
    mov al, 0xD0
    call write_byte
    pop r15
    pop r14
    mov rax, 1
    jmp .done
.icall_stack:
    ; >4 args: reserve shadow + stack args + 16B for saved callee
    mov r15, r13
    sub r15, 4
    mov rdi, r15
    shl rdi, 3
    add rdi, 48
    and rdi, -16
    push rdi                             ; save total rsp delta
    call emit_sub_rsp_imm32
    mov rdi, [rbx+8]
    call emit_expr
    mov rdi, [rsp]
    sub rdi, 8
    call emit_mov_rsp_disp32_from_rax    ; save closure ptr at top of reserved area
    mov r14, r13
.icall_extra:
    dec r14
    cmp r14, 3
    jbe .icall_first4
    mov rdi, [current_call_args_ptr]
    mov rcx, r12
    add rcx, r14
    mov rdi, [rdi + rcx*8]
    call emit_expr
    mov rdi, r14
    sub rdi, 4
    shl rdi, 3
    add rdi, 32
    call emit_mov_rsp_disp32_from_rax
    jmp .icall_extra
.icall_first4:
    mov r14, 4
.icall_first4_loop:
    dec r14
    mov rdi, [current_call_args_ptr]
    mov rcx, r12
    add rcx, r14
    mov rdi, [rdi + rcx*8]
    call emit_expr
    call emit_push_rax
    test r14, r14
    jnz .icall_first4_loop
    call emit_pop_rcx
    call emit_pop_rdx
    call emit_pop_r8
    call emit_pop_r9
    ; mov r11, [rsp + delta - 8] (4C 8B 9C 24 <disp32>)
    mov al, 0x4C
    call write_byte
    mov al, 0x8B
    call write_byte
    mov al, 0x9C
    call write_byte
    mov al, 0x24
    call write_byte
    mov rdi, [rsp]
    sub rdi, 8
    call write_dword
    ; mov rax, [r11 + 8]; call rax
    mov al, 0x49
    call write_byte
    mov al, 0x8B
    call write_byte
    mov al, 0x43
    call write_byte
    mov al, 0x08
    call write_byte
    mov al, 0xFF
    call write_byte
    mov al, 0xD0
    call write_byte
    pop rdi
    call emit_add_rsp_imm32
    pop r15
    pop r14
    mov rax, 1
    jmp .done

.char_at_expr:
    mov rdi, [rbx+8]
    call emit_expr
    call emit_push_rax
    mov rdi, [rbx+16]
    call emit_expr
    call emit_push_rax
    call emit_pop_rdx                 ; idx
    call emit_pop_rcx                 ; str
    ; movzx rax, byte [rcx + rdx]
    mov al, 0x48
    call write_byte
    mov al, 0x0F
    call write_byte
    mov al, 0xB6
    call write_byte
    mov al, 0x04
    call write_byte
    mov al, 0x11
    call write_byte
    mov rax, 1
    jmp .done

.args_expr:
    call emit_args_array
    jmp .done
.copy_expr:
    mov rdi,[rbx+8]
    call expr_type_full
    push rax
    mov rdi,[rbx+8]
    call emit_expr
    surface_fragment copy_begin,copy_length
    cmp qword [rsp],2
    je .copy_string
    surface_fragment copy_length,copy_length_done
    jmp .have_slice
.copy_string:
    surface_fragment copy_length_done,copy_end
    jmp .have_slice
.slice_expr:
    ; [8]=container, [16]=start, [24]=end
    mov rdi, [rbx+8]
    call expr_type_full
    push rax                          ; save container type on compiler stack
    mov rdi, [rbx+8]
    call emit_expr
    call emit_push_rax                ; [rsp+16] = container
    mov rdi, [rbx+16]
    call emit_expr
    call emit_push_rax                ; [rsp+8]  = start
    mov rdi, [rbx+24]
    call emit_expr
    call emit_push_rax                ; [rsp]    = end
.have_slice:
    ; rcx = end - start; if rcx < 0 then rcx = 0
    mov al, 0x48
    call write_byte
    mov al, 0x8B
    call write_byte
    mov al, 0x0C
    call write_byte
    mov al, 0x24
    call write_byte
    mov al, 0x48
    call write_byte
    mov al, 0x2B
    call write_byte
    mov al, 0x4C
    call write_byte
    mov al, 0x24
    call write_byte
    mov al, 0x08
    call write_byte
    mov al, 0x48
    call write_byte
    mov al, 0x83
    call write_byte
    mov al, 0xF9
    call write_byte
    mov al, 0x00
    call write_byte
    mov al, 0x7D
    call write_byte
    mov al, 0x03
    call write_byte
    mov al, 0x48
    call write_byte
    mov al, 0x31
    call write_byte
    mov al, 0xC9
    call write_byte
    ; push rcx ([rsp]=len, [rsp+8]=end, [rsp+16]=start, [rsp+24]=container)
    mov al, 0x51
    call write_byte
    pop rdx                           ; rdx = container type
    cmp rdx, 2
    je .slice_string
    ; Array or Vec slice -> returns array [len][elems...]
    push rdx                          ; save whether vec (8) or array
    ; rcx = len*8 + 8
    mov al, 0x48
    call write_byte
    mov al, 0xC1
    call write_byte
    mov al, 0xE1
    call write_byte
    mov al, 0x03
    call write_byte
    mov al, 0x48
    call write_byte
    mov al, 0x83
    call write_byte
    mov al, 0xC1
    call write_byte
    mov al, 0x08
    call write_byte
    call t23_emit_scoped_alloc            ; rax = dst
    ; rcx = [rsp] (len); mov [rax], rcx
    mov al, 0x48
    call write_byte
    mov al, 0x8B
    call write_byte
    mov al, 0x0C
    call write_byte
    mov al, 0x24
    call write_byte
    mov al, 0x48
    call write_byte
    mov al, 0x89
    call write_byte
    mov al, 0x08
    call write_byte
    ; mov r8, [rsp+24] (container)
    mov al, 0x4C
    call write_byte
    mov al, 0x8B
    call write_byte
    mov al, 0x44
    call write_byte
    mov al, 0x24
    call write_byte
    mov al, 0x18
    call write_byte
    pop rdx
    cmp rdx, 8
    je .slice_vec_data
    ; array: add r8, 8
    mov al, 0x49
    call write_byte
    mov al, 0x83
    call write_byte
    mov al, 0xC0
    call write_byte
    mov al, 0x08
    call write_byte
    jmp .slice_arr_copy
.slice_vec_data:
    ; vec: mov r8, [r8+16]
    mov al, 0x4D
    call write_byte
    mov al, 0x8B
    call write_byte
    mov al, 0x40
    call write_byte
    mov al, 0x10
    call write_byte
.slice_arr_copy:
    ; mov r9, [rsp+16] (start); shl r9, 3; add r8, r9
    mov al, 0x4C
    call write_byte
    mov al, 0x8B
    call write_byte
    mov al, 0x4C
    call write_byte
    mov al, 0x24
    call write_byte
    mov al, 0x10
    call write_byte
    mov al, 0x49
    call write_byte
    mov al, 0xC1
    call write_byte
    mov al, 0xE1
    call write_byte
    mov al, 0x03
    call write_byte
    mov al, 0x4D
    call write_byte
    mov al, 0x01
    call write_byte
    mov al, 0xC8
    call write_byte
    ; Copy loop: xor r9, r9; cmp r9, rcx; jge +14; mov r11,[r8+r9*8]; mov [rax+8+r9*8],r11; inc r9; jmp -19
    ; Count: 4D 8B 1C C8 (4) + 4C 89 5C C8 08 (5) + 49 FF C1 (3) + EB ED (2) = 14 (0x0E)
    ; Total: 49 39 C9 (3) + 7D 0E (2) + 14 = 19 (-19 = 0xED)
    mov al, 0x4D
    call write_byte
    mov al, 0x31
    call write_byte
    mov al, 0xC9
    call write_byte
    mov al, 0x49
    call write_byte
    mov al, 0x39
    call write_byte
    mov al, 0xC9
    call write_byte
    mov al, 0x7D
    call write_byte
    mov al, 0x0E
    call write_byte
    mov al, 0x4F
    call write_byte
    mov al, 0x8B
    call write_byte
    mov al, 0x1C
    call write_byte
    mov al, 0xC8
    call write_byte
    mov al, 0x4E
    call write_byte
    mov al, 0x89
    call write_byte
    mov al, 0x5C
    call write_byte
    mov al, 0xC8
    call write_byte
    mov al, 0x08
    call write_byte
    mov al, 0x49
    call write_byte
    mov al, 0xFF
    call write_byte
    mov al, 0xC1
    call write_byte
    mov al, 0xEB
    call write_byte
    mov al, 0xED
    call write_byte
    ; add rsp, 32
    mov al, 0x48
    call write_byte
    mov al, 0x83
    call write_byte
    mov al, 0xC4
    call write_byte
    mov al, 0x20
    call write_byte
    mov rax, 1
    jmp .done

.slice_string:
    ; inc rcx (len + 1)
    mov al, 0x48
    call write_byte
    mov al, 0xFF
    call write_byte
    mov al, 0xC1
    call write_byte
    call t23_emit_scoped_alloc            ; rax = dst
    ; mov rcx, [rsp] (len)
    mov al, 0x48
    call write_byte
    mov al, 0x8B
    call write_byte
    mov al, 0x0C
    call write_byte
    mov al, 0x24
    call write_byte
    ; mov r8, [rsp+24] (src); add r8, [rsp+16] (start)
    mov al, 0x4C
    call write_byte
    mov al, 0x8B
    call write_byte
    mov al, 0x44
    call write_byte
    mov al, 0x24
    call write_byte
    mov al, 0x18
    call write_byte
    mov al, 0x4C
    call write_byte
    mov al, 0x03
    call write_byte
    mov al, 0x44
    call write_byte
    mov al, 0x24
    call write_byte
    mov al, 0x10
    call write_byte
    ; Byte copy loop: xor r9,r9; cmp r9,rcx; jge +13; mov r11b,[r8+r9]; mov [rax+r9],r11b; inc r9; jmp -18
    ; 47 8A 1C 08 (4) + 46 88 1C 08 (4) + 49 FF C1 (3) + EB EE (2) = 13 (0x0D); total 3+2+13=18 (-18=0xEE)
    mov al, 0x4D
    call write_byte
    mov al, 0x31
    call write_byte
    mov al, 0xC9
    call write_byte
    mov al, 0x49
    call write_byte
    mov al, 0x39
    call write_byte
    mov al, 0xC9
    call write_byte
    mov al, 0x7D
    call write_byte
    mov al, 0x0D
    call write_byte
    mov al, 0x47
    call write_byte
    mov al, 0x8A
    call write_byte
    mov al, 0x1C
    call write_byte
    mov al, 0x08
    call write_byte
    mov al, 0x46
    call write_byte
    mov al, 0x88
    call write_byte
    mov al, 0x1C
    call write_byte
    mov al, 0x08
    call write_byte
    mov al, 0x49
    call write_byte
    mov al, 0xFF
    call write_byte
    mov al, 0xC1
    call write_byte
    mov al, 0xEB
    call write_byte
    mov al, 0xEE
    call write_byte
    ; mov byte [rax+rcx], 0
    mov al, 0xC6
    call write_byte
    mov al, 0x04
    call write_byte
    mov al, 0x08
    call write_byte
    mov al, 0x00
    call write_byte
    ; add rsp, 32
    mov al, 0x48
    call write_byte
    mov al, 0x83
    call write_byte
    mov al, 0xC4
    call write_byte
    mov al, 0x20
    call write_byte
    mov rax, 1
    jmp .done

.int_to_str_expr:
    mov rdi, [rbx+8]
    call emit_expr
    call emit_push_rax                ; [rsp] = n
    mov rdi, 24
    call emit_mov_rcx_imm64
    call t23_emit_scoped_alloc            ; rax = buf
    call emit_pop_rcx                 ; rcx = n
    ; mov r8, rax; mov r9, rax
    mov al, 0x49
    call write_byte
    mov al, 0x89
    call write_byte
    mov al, 0xC0
    call write_byte
    mov al, 0x49
    call write_byte
    mov al, 0x89
    call write_byte
    mov al, 0xC1
    call write_byte
    ; test rcx, rcx; jge +10; mov byte [r9], '-'; inc r9; neg rcx
    mov al, 0x48
    call write_byte
    mov al, 0x85
    call write_byte
    mov al, 0xC9
    call write_byte
    mov al, 0x7D
    call write_byte
    mov al, 0x0A
    call write_byte
    mov al, 0x41
    call write_byte
    mov al, 0xC6
    call write_byte
    mov al, 0x01
    call write_byte
    mov al, 0x2D
    call write_byte
    mov al, 0x49
    call write_byte
    mov al, 0xFF
    call write_byte
    mov al, 0xC1
    call write_byte
    mov al, 0x48
    call write_byte
    mov al, 0xF7
    call write_byte
    mov al, 0xD9
    call write_byte
    ; mov r11, r9 (digit_start); mov rax, rcx; mov r10, 10
    mov al, 0x4D
    call write_byte
    mov al, 0x89
    call write_byte
    mov al, 0xCB
    call write_byte
    mov al, 0x48
    call write_byte
    mov al, 0x89
    call write_byte
    mov al, 0xC8
    call write_byte
    mov al, 0x49
    call write_byte
    mov al, 0xC7
    call write_byte
    mov al, 0xC2
    call write_byte
    mov edi, 10
    call write_dword
    ; do { cqo; idiv r10; add dl, '0'; mov [r9], dl; inc r9; test rax, rax } while (rax != 0)
    mov al, 0x48
    call write_byte
    mov al, 0x99
    call write_byte
    mov al, 0x49
    call write_byte
    mov al, 0xF7
    call write_byte
    mov al, 0xF2
    call write_byte
    mov al, 0x80
    call write_byte
    mov al, 0xC2
    call write_byte
    mov al, 0x30
    call write_byte
    mov al, 0x41
    call write_byte
    mov al, 0x88
    call write_byte
    mov al, 0x11
    call write_byte
    mov al, 0x49
    call write_byte
    mov al, 0xFF
    call write_byte
    mov al, 0xC1
    call write_byte
    mov al, 0x48
    call write_byte
    mov al, 0x85
    call write_byte
    mov al, 0xC0
    call write_byte
    mov al, 0x75
    call write_byte
    mov al, 0xED
    call write_byte
    ; mov byte [r9], 0; dec r9
    mov al, 0x41
    call write_byte
    mov al, 0xC6
    call write_byte
    mov al, 0x01
    call write_byte
    mov al, 0x00
    call write_byte
    mov al, 0x49
    call write_byte
    mov al, 0xFF
    call write_byte
    mov al, 0xC9
    call write_byte
    ; Reverse digits [r11..r9]: cmp r11,r9; jae +20; mov al,[r11]; mov dl,[r9]; mov [r11],dl; mov [r9],al; inc r11; dec r9; jmp -25
    mov al, 0x4D
    call write_byte
    mov al, 0x39
    call write_byte
    mov al, 0xCB
    call write_byte
    mov al, 0x73
    call write_byte
    mov al, 0x14
    call write_byte
    mov al, 0x41
    call write_byte
    mov al, 0x8A
    call write_byte
    mov al, 0x03
    call write_byte
    mov al, 0x41
    call write_byte
    mov al, 0x8A
    call write_byte
    mov al, 0x11
    call write_byte
    mov al, 0x41
    call write_byte
    mov al, 0x88
    call write_byte
    mov al, 0x13
    call write_byte
    mov al, 0x41
    call write_byte
    mov al, 0x88
    call write_byte
    mov al, 0x01
    call write_byte
    mov al, 0x49
    call write_byte
    mov al, 0xFF
    call write_byte
    mov al, 0xC3
    call write_byte
    mov al, 0x49
    call write_byte
    mov al, 0xFF
    call write_byte
    mov al, 0xC9
    call write_byte
    mov al, 0xEB
    call write_byte
    mov al, 0xE7
    call write_byte
    ; mov rax, r8
    mov al, 0x4C
    call write_byte
    mov al, 0x89
    call write_byte
    mov al, 0xC0
    call write_byte
    mov rax, 1
    jmp .done

.str_find_expr:
    ; str_find(hay, needle) -> index or -1
    mov rdi, [rbx+8]
    call emit_expr
    call emit_push_rax
    mov rdi, [rbx+16]
    call emit_expr
    call emit_push_rax
    call emit_pop_rdx                 ; rdx = needle
    call emit_pop_rcx                 ; rcx = hay
    ; xor r8, r8 (outer index)
    mov al, 0x4D
    call write_byte
    mov al, 0x31
    call write_byte
    mov al, 0xC0
    call write_byte
    call get_current_offset
    push rax                          ; [rsp] = outer_loop
    ; lea r10, [rcx + r8]; xor r9, r9
    mov al, 0x4E
    call write_byte
    mov al, 0x8D
    call write_byte
    mov al, 0x14
    call write_byte
    mov al, 0x01
    call write_byte
    mov al, 0x4D
    call write_byte
    mov al, 0x31
    call write_byte
    mov al, 0xC9
    call write_byte
    call get_current_offset
    push rax                          ; [rsp] = inner_loop, [rsp+8] = outer_loop
    ; mov al, [rdx + r9]; test al, al; jz found
    mov al, 0x42
    call write_byte
    mov al, 0x8A
    call write_byte
    mov al, 0x04
    call write_byte
    mov al, 0x0A
    call write_byte
    mov al, 0x84
    call write_byte
    mov al, 0xC0
    call write_byte
    call emit_jz_placeholder
    push rax                          ; [rsp] = patch_found
    ; mov r11b, [r10 + r9]; cmp al, r11b; jne mismatch
    mov al, 0x47
    call write_byte
    mov al, 0x8A
    call write_byte
    mov al, 0x1C
    call write_byte
    mov al, 0x0A
    call write_byte
    mov al, 0x44
    call write_byte
    mov al, 0x38
    call write_byte
    mov al, 0xD8
    call write_byte
    call emit_jnz_placeholder
    push rax                          ; [rsp] = patch_mismatch
    ; inc r9; jmp inner_loop
    mov al, 0x49
    call write_byte
    mov al, 0xFF
    call write_byte
    mov al, 0xC1
    call write_byte
    call emit_jmp_placeholder
    mov rdi, rax
    mov rsi, [rsp+16]                 ; inner_loop
    call patch_rel32_at_offset
    ; mismatch:
    call get_current_offset
    mov rsi, rax
    pop rdi                           ; patch_mismatch
    call patch_rel32_at_offset
    ; cmp byte [r10], 0; jz not_found
    mov al, 0x41
    call write_byte
    mov al, 0x80
    call write_byte
    mov al, 0x3A
    call write_byte
    mov al, 0x00
    call write_byte
    call emit_jz_placeholder
    push rax                          ; [rsp] = patch_not_found
    ; inc r8; jmp outer_loop
    mov al, 0x49
    call write_byte
    mov al, 0xFF
    call write_byte
    mov al, 0xC0
    call write_byte
    call emit_jmp_placeholder
    mov rdi, rax
    mov rsi, [rsp+24]                 ; outer_loop
    call patch_rel32_at_offset
    ; not_found: mov rax, -1; jmp end
    call get_current_offset
    mov rsi, rax
    pop rdi                           ; patch_not_found
    call patch_rel32_at_offset
    mov rdi, -1
    call emit_mov_rax_imm64
    call emit_jmp_placeholder
    push rax                          ; [rsp] = patch_end
    ; found: mov rax, r8
    call get_current_offset
    mov rsi, rax
    mov rdi, [rsp+8]                  ; patch_found
    call patch_rel32_at_offset
    mov al, 0x4C
    call write_byte
    mov al, 0x89
    call write_byte
    mov al, 0xC0
    call write_byte
    ; end:
    call get_current_offset
    mov rsi, rax
    pop rdi                           ; patch_end
    call patch_rel32_at_offset
    add rsp, 24                       ; pop patch_found, inner_loop, outer_loop
    mov rax, 1
    jmp .done

.vec_new_expr:
    ; Header layout (24 bytes): [0]=cap, [8]=len, [16]=data_ptr
    mov rdi, [rbx+8]
    cmp rdi, -1
    jne .vec_new_has_cap
    mov rdi, 4
    call emit_mov_rax_imm64
    jmp .vec_new_alloc
.vec_new_has_cap:
    call emit_expr
    ; Clamp cap <= 0 to 4: test rax, rax; jg +7; mov rax, 4
    mov al, 0x48
    call write_byte
    mov al, 0x85
    call write_byte
    mov al, 0xC0
    call write_byte
    mov al, 0x7F
    call write_byte
    mov al, 0x07
    call write_byte
    mov al, 0x48
    call write_byte
    mov al, 0xC7
    call write_byte
    mov al, 0xC0
    call write_byte
    mov edi, 4
    call write_dword
.vec_new_alloc:
    call emit_push_rax                ; [rsp] = cap
    mov rdi, 24
    call emit_mov_rcx_imm64
    call t23_emit_slab_alloc          ; rax = hdr
    call emit_push_rax                ; [rsp] = hdr, [rsp+8] = cap
    ; mov rcx, [rsp+8] ; shl rcx, 3
    mov al, 0x48
    call write_byte
    mov al, 0x8B
    call write_byte
    mov al, 0x4C
    call write_byte
    mov al, 0x24
    call write_byte
    mov al, 0x08
    call write_byte
    mov al, 0x48
    call write_byte
    mov al, 0xC1
    call write_byte
    mov al, 0xE1
    call write_byte
    mov al, 0x03
    call write_byte
    call t23_emit_slab_alloc          ; rax = data_ptr
    call emit_pop_rdx                 ; rdx = hdr
    call emit_pop_rcx                 ; rcx = cap
    ; mov [rdx], rcx
    mov al, 0x48
    call write_byte
    mov al, 0x89
    call write_byte
    mov al, 0x0A
    call write_byte
    ; mov qword [rdx+8], 0
    mov al, 0x48
    call write_byte
    mov al, 0xC7
    call write_byte
    mov al, 0x42
    call write_byte
    mov al, 0x08
    call write_byte
    xor edi, edi
    call write_dword
    ; mov [rdx+16], rax
    mov al, 0x48
    call write_byte
    mov al, 0x89
    call write_byte
    mov al, 0x42
    call write_byte
    mov al, 0x10
    call write_byte
    ; mov rax, rdx
    mov al, 0x48
    call write_byte
    mov al, 0x89
    call write_byte
    mov al, 0xD0
    call write_byte
    mov rax, 1
    jmp .done

.vec_push_expr:
    ; push(v, x) -> returns new len; grows capacity 2x when len == cap
    mov rdi, [rbx+8]
    call emit_expr
    call emit_push_rax                ; [rsp] = hdr
    mov rdi, [rbx+16]
    call emit_expr
    call emit_push_rax                ; [rsp] = x, [rsp+8] = hdr
    ; mov rdx, [rsp+8]
    mov al, 0x48
    call write_byte
    mov al, 0x8B
    call write_byte
    mov al, 0x54
    call write_byte
    mov al, 0x24
    call write_byte
    mov al, 0x08
    call write_byte
    ; mov rcx, [rdx+8]  (len)
    mov al, 0x48
    call write_byte
    mov al, 0x8B
    call write_byte
    mov al, 0x4A
    call write_byte
    mov al, 0x08
    call write_byte
    ; cmp rcx, [rdx]    (cap)
    mov al, 0x48
    call write_byte
    mov al, 0x3B
    call write_byte
    mov al, 0x0A
    call write_byte
    call emit_jl_placeholder
    push rax                          ; save patch_no_grow
    ; Grow: rcx = [rdx] * 2
    mov al, 0x48
    call write_byte
    mov al, 0x8B
    call write_byte
    mov al, 0x0A
    call write_byte
    mov al, 0x48
    call write_byte
    mov al, 0xD1
    call write_byte
    mov al, 0xE1
    call write_byte
    ; push rcx (new_cap)
    mov al, 0x51
    call write_byte
    ; shl rcx, 3 (bytes)
    mov al, 0x48
    call write_byte
    mov al, 0xC1
    call write_byte
    mov al, 0xE1
    call write_byte
    mov al, 0x03
    call write_byte
    call t23_emit_slab_alloc          ; rax = new_data
    ; pop rcx (new_cap)
    mov al, 0x59
    call write_byte
    ; mov rdx, [rsp+8] (hdr)
    mov al, 0x48
    call write_byte
    mov al, 0x8B
    call write_byte
    mov al, 0x54
    call write_byte
    mov al, 0x24
    call write_byte
    mov al, 0x08
    call write_byte
    ; mov [rdx], rcx (cap = new_cap)
    mov al, 0x48
    call write_byte
    mov al, 0x89
    call write_byte
    mov al, 0x0A
    call write_byte
    ; mov r8, [rdx+16] (old_data)
    mov al, 0x4C
    call write_byte
    mov al, 0x8B
    call write_byte
    mov al, 0x42
    call write_byte
    mov al, 0x10
    call write_byte
    ; mov r9, [rdx+8] (len)
    mov al, 0x4C
    call write_byte
    mov al, 0x8B
    call write_byte
    mov al, 0x4A
    call write_byte
    mov al, 0x08
    call write_byte
    ; mov [rdx+16], rax (data_ptr = new_data)
    mov al, 0x48
    call write_byte
    mov al, 0x89
    call write_byte
    mov al, 0x42
    call write_byte
    mov al, 0x10
    call write_byte
    ; Copy loop: xor rcx, rcx; cmp rcx, r9; jge +13; mov r11,[r8+rcx*8]; mov [rax+rcx*8],r11; inc rcx; jmp -18
    mov al, 0x48
    call write_byte
    mov al, 0x31
    call write_byte
    mov al, 0xC9
    call write_byte
    mov al, 0x4C
    call write_byte
    mov al, 0x39
    call write_byte
    mov al, 0xC9
    call write_byte
    mov al, 0x7D
    call write_byte
    mov al, 0x0D
    call write_byte
    mov al, 0x4D
    call write_byte
    mov al, 0x8B
    call write_byte
    mov al, 0x1C
    call write_byte
    mov al, 0xC8
    call write_byte
    mov al, 0x4C
    call write_byte
    mov al, 0x89
    call write_byte
    mov al, 0x1C
    call write_byte
    mov al, 0xC8
    call write_byte
    mov al, 0x48
    call write_byte
    mov al, 0xFF
    call write_byte
    mov al, 0xC1
    call write_byte
    mov al, 0xEB
    call write_byte
    mov al, 0xEE
    call write_byte
    ; Recycle old_data (in r8) back to Tier-3 size-class free-list: mov rcx, r8
    mov al, 0x4C
    call write_byte
    mov al, 0x89
    call write_byte
    mov al, 0xC1
    call write_byte
    mov byte [t23_used], 1
    mov rdi, RT_INT_SLAB_FREE
    call emit_call_runtime
    ; Patch no_grow target
    call get_current_offset
    mov rsi, rax
    pop rdi
    call patch_rel32_at_offset
    ; Append: pop rax (x), pop rdx (hdr)
    call emit_pop_rax
    call emit_pop_rdx
    ; mov rcx, [rdx+8]
    mov al, 0x48
    call write_byte
    mov al, 0x8B
    call write_byte
    mov al, 0x4A
    call write_byte
    mov al, 0x08
    call write_byte
    ; mov r8, [rdx+16]
    mov al, 0x4C
    call write_byte
    mov al, 0x8B
    call write_byte
    mov al, 0x42
    call write_byte
    mov al, 0x10
    call write_byte
    ; mov [r8 + rcx*8], rax
    mov al, 0x49
    call write_byte
    mov al, 0x89
    call write_byte
    mov al, 0x04
    call write_byte
    mov al, 0xC8
    call write_byte
    ; inc rcx; mov [rdx+8], rcx; mov rax, rcx
    mov al, 0x48
    call write_byte
    mov al, 0xFF
    call write_byte
    mov al, 0xC1
    call write_byte
    mov al, 0x48
    call write_byte
    mov al, 0x89
    call write_byte
    mov al, 0x4A
    call write_byte
    mov al, 0x08
    call write_byte
    mov al, 0x48
    call write_byte
    mov al, 0x89
    call write_byte
    mov al, 0xC8
    call write_byte
    mov rax, 1
    jmp .done

.vec_pop_expr:
    mov rdi, [rbx+8]
    call emit_expr
    ; mov rdx, rax
    mov al, 0x48
    call write_byte
    mov al, 0x89
    call write_byte
    mov al, 0xC2
    call write_byte
    ; mov rcx, [rdx+8]
    mov al, 0x48
    call write_byte
    mov al, 0x8B
    call write_byte
    mov al, 0x4A
    call write_byte
    mov al, 0x08
    call write_byte
    ; cmp rcx, 1; jl bounds_fail
    mov al, 0x48
    call write_byte
    mov al, 0x83
    call write_byte
    mov al, 0xF9
    call write_byte
    mov al, 0x01
    call write_byte
    call emit_jl_placeholder
    push rax
    ; dec rcx; mov [rdx+8], rcx; mov rdx, [rdx+16]; mov rax, [rdx+rcx*8]
    mov al, 0x48
    call write_byte
    mov al, 0xFF
    call write_byte
    mov al, 0xC9
    call write_byte
    mov al, 0x48
    call write_byte
    mov al, 0x89
    call write_byte
    mov al, 0x4A
    call write_byte
    mov al, 0x08
    call write_byte
    mov al, 0x48
    call write_byte
    mov al, 0x8B
    call write_byte
    mov al, 0x52
    call write_byte
    mov al, 0x10
    call write_byte
    mov al, 0x48
    call write_byte
    mov al, 0x8B
    call write_byte
    mov al, 0x04
    call write_byte
    mov al, 0xCA
    call write_byte
    call emit_jmp_placeholder
    push rax
    call get_current_offset
    mov rsi, rax
    mov rdi, [rsp+8]
    call patch_rel32_at_offset
    call emit_bounds_fail
    call get_current_offset
    mov rsi, rax
    mov rdi, [rsp]
    call patch_rel32_at_offset
    add rsp, 16
    mov rax, 1
    jmp .done

.map_new_expr:
    mov rdi, RT_MAP_NEW
    call emit_call_runtime
    mov rax, 1
    jmp .done

.map_has_expr:
    mov rdi, [rbx+8]
    call expr_type_full
    cmp rax, 12
    je .smap_has_expr
    cmp rax, 16
    je .smap_has_expr
    mov rdi, [rbx+8]
    call emit_expr
    call emit_push_rax
    mov rdi, [rbx+16]
    call emit_expr
    call emit_push_rax
    call emit_pop_rdx
    call emit_pop_rcx
    mov rdi, RT_MAP_GET
    call emit_call_runtime
    call emit_mov_rax_r8
    mov rax, 1
    jmp .done
.smap_has_expr:
    mov rdi, [rbx+8]
    call emit_expr
    call emit_push_rax
    mov rdi, [rbx+16]
    call emit_expr
    call emit_push_rax
    call emit_pop_rdx
    call emit_pop_rcx
    call emit_smap_lookup_inline
    call emit_mov_rax_r8
    mov rax, 1
    jmp .done

.read_line_expr:
    mov rdi, RT_READ_LINE
    call emit_call_runtime
    mov rax, 1
    jmp .done

.argc_expr:
    mov rdi, RT_ARGC
    call emit_call_runtime
    mov rax, 1
    jmp .done

.argv_expr:
    mov rdi, [rbx+8]
    call emit_expr
    call emit_push_rax
    call emit_pop_rcx
    mov rdi, RT_ARG
    call emit_call_runtime
    mov rax, 1
    jmp .done

.to_float_expr:
    mov rdi, [rbx+8]
    call emit_expr
    call emit_cvtsi2sd_xmm0_rax
    call emit_movq_rax_xmm0
    mov rax, 1
    jmp .done

.to_int_expr:
    ; `x as int`: float values are truncated; everything else (int, pointer-typed
    ; containers such as map/list) is a plain reinterpretation and passes through.
    mov rdi, [rbx+8]
    push rdi
    call expr_type_full
    mov r12, rax
    pop rdi
    call emit_expr
    cmp r12, 4
    jne .to_int_done
    call emit_movq_xmm0_rax
    call emit_cvttsd2si_rax_xmm0
.to_int_done:
    mov rax, 1
    jmp .done

.sqrt_expr:
    mov rdi, [rbx+8]
    call emit_expr
    call emit_movq_xmm1_rax
    call emit_sqrtsd_xmm0_xmm1
    call emit_movq_rax_xmm0
    mov rax, 1
    jmp .done

.abs_expr:
    mov rdi, [rbx+8]
    call emit_expr
    call emit_push_rax
    mov al, 0x48
    call write_byte
    mov al, 0x83
    call write_byte
    mov al, 0xF8
    call write_byte
    mov al, 0x00
    call write_byte
    call emit_jns_placeholder
    mov [rt_j1], rax
    call emit_pop_rax
    call emit_neg_rax
    call emit_jmp_placeholder
    mov [rt_j2], rax
    call get_current_offset
    mov rsi, rax
    mov rdi, [rt_j1]
    call patch_rel32_at_offset
    call emit_pop_rax
    call get_current_offset
    mov rsi, rax
    mov rdi, [rt_j2]
    call patch_rel32_at_offset
    mov rax, 1
    jmp .done

.ok_expr:
    mov rdi, [rbx+8]
    call emit_expr
    mov al, 0x48
    call write_byte
    mov al, 0xD1
    call write_byte
    mov al, 0xE0
    call write_byte
    mov rax, 1
    jmp .done

.err_expr:
    mov rdi, [rbx+8]
    call emit_expr
    mov al, 0x48
    call write_byte
    mov al, 0xD1
    call write_byte
    mov al, 0xE0
    call write_byte
    mov al, 0x48
    call write_byte
    mov al, 0x83
    call write_byte
    mov al, 0xC8
    call write_byte
    mov al, 0x01
    call write_byte
    mov rax, 1
    jmp .done

.error_status:
    mov rdi,[rbx+8]
    call emit_expr
    surface_fragment result_status,result_status_end
    mov eax,1
    jmp .done

.err_code_expr:
    mov rdi, [rbx+8]
    call emit_expr
    mov al, 0x48
    call write_byte
    mov al, 0xD1
    call write_byte
    mov al, 0xE8
    call write_byte
    mov rax, 1
    jmp .done

.is_ok_expr:
    mov rdi, [rbx+8]
    call emit_expr
    call emit_push_rax
    mov al, 0x48
    call write_byte
    mov al, 0xA8
    call write_byte
    mov al, 0x01
    call write_byte
    call emit_jnz_placeholder
    mov [rt_j1], rax
    call emit_pop_rax
    mov rdi, 1
    call emit_mov_rax_imm64
    call emit_jmp_placeholder
    mov [rt_j2], rax
    call get_current_offset
    mov rsi, rax
    mov rdi, [rt_j1]
    call patch_rel32_at_offset
    call emit_pop_rax
    call emit_xor_rax_rax
    call get_current_offset
    mov rsi, rax
    mov rdi, [rt_j2]
    call patch_rel32_at_offset
    mov rax, 1
    jmp .done

.try_expr:
    mov rdi, [rbx+8]
    call emit_expr
    call emit_push_rax
    mov al, 0x48
    call write_byte
    mov al, 0xA8
    call write_byte
    mov al, 0x01
    call write_byte
    call emit_jz_placeholder
    mov [rt_j1], rax
    call emit_pop_rax
    call t23_emit_fn_return
    call emit_leave_ret
    call get_current_offset
    mov rsi, rax
    mov rdi, [rt_j1]
    call patch_rel32_at_offset
    call emit_pop_rax
    mov al, 0x48
    call write_byte
    mov al, 0xD1
    call write_byte
    mov al, 0xE8
    call write_byte
    mov rax, 1
    jmp .done

.array_expr:
    ; [len][elem0][elem1]... on the heap
    mov r13, [rbx+16]                 ; element count
    mov rdi, r13
    shl rdi, 3
    add rdi, 8
    call emit_mov_rcx_imm64           ; rcx = count*8 + 8 (compile-time constant)
    call t23_emit_array_alloc         ; rax = block
    call emit_push_rax                ; block stays on the emitted stack
    mov rdi, r13
    call emit_mov_ptr_rax_imm32       ; header = element count

    xor r12, r12
.array_store_loop:
    cmp r12, r13
    jae .array_store_done
    mov rax, [current_call_args_ptr]   ; (unused; keeps the pattern explicit)
    mov rdi, [rbx+8]
    add rdi, r12
    mov rdi, [current_array_pool_ptr]
    mov rcx, [rbx+8]
    add rcx, r12
    mov rdi, [rdi + rcx*8]             ; element expression index
    call emit_expr
    call emit_mov_rcx_rsp_ptr          ; rcx = block
    mov rdi, r12
    shl rdi, 3
    add rdi, 8
    call emit_mov_ptr_rcx_rax_disp32
    inc r12
    jmp .array_store_loop
.array_store_done:
    call emit_pop_rax
    mov rax, 1
    jmp .done

.index_expr:
    ; maps go through the runtime; vec uses indirect [cap][len][data_ptr]
    mov rdi, [rbx+8]
    call expr_type_full
    cmp rax, 6
    je .index_map
    cmp rax, 15
    je .index_map
    cmp rax, 12
    je .index_smap
    cmp rax, 16
    je .index_smap
    cmp rax, 8
    je .index_vec
    mov rdi, [rbx+8]
    call emit_expr
    call emit_push_rax                 ; array pointer
    mov rdi, [rbx+16]
    call emit_expr
    call emit_push_rax                 ; index
    call emit_pop_rcx                  ; rcx = index
    call emit_pop_rdx                  ; rdx = array pointer

    call emit_test_rcx_rcx
    call emit_jl_placeholder
    mov r12, rax                       ; negative index
    call emit_cmp_rcx_ptr_rdx          ; index vs length
    call emit_jge_placeholder
    mov r13, rax                       ; index >= length

    mov rdi, 8
    call emit_add_rdx_imm8             ; rdx = &elements[0]
    call emit_load_indexed_rax         ; rax = elements[index]
    call emit_jmp_placeholder
    mov [rt_patch_a], rax

    call get_current_offset            ; failure block
    mov rsi, rax
    mov rdi, r12
    call patch_rel32_at_offset
    call get_current_offset
    mov rsi, rax
    mov rdi, r13
    call patch_rel32_at_offset
    call emit_bounds_fail

    call get_current_offset            ; success continues here
    mov rsi, rax
    mov rdi, [rt_patch_a]
    call patch_rel32_at_offset
    mov rax, 1
    jmp .done

.read_file_expr:
    mov rdi, [rbx+8]
    call emit_expr
    call emit_push_rax
    call emit_pop_rcx
    mov rdi, RT_READ_FILE
    call emit_call_runtime
    mov rax, 1
    jmp .done

.index_map:
    mov rdi, [rbx+8]
    call emit_expr
    call emit_push_rax
    mov rdi, [rbx+16]
    call emit_expr
    call emit_push_rax
    call emit_pop_rdx
    call emit_pop_rcx
    mov rdi, RT_MAP_GET
    call emit_call_runtime
    jmp .map_result

.index_smap:
    mov rdi, [rbx+8]
    call emit_expr
    call emit_push_rax
    mov rdi, [rbx+16]
    call emit_expr
    call emit_push_rax
    call emit_pop_rdx
    call emit_pop_rcx
    call emit_smap_lookup_inline
.map_result:
    ; A missing string value must point to a valid empty C string.
    mov rdi, [rbx+8]
    call expr_type_full
    cmp rax, 15
    je .string_default
    cmp rax, 16
    jne .map_done
.string_default:
    call emit_test_rax_rax
    call emit_jnz_placeholder
    push rax
    mov rdi, [fmt_newline_off]
    inc rdi                            ; terminating NUL
    xor esi, esi
    call emit_mov_reg_imm64_patch
    call get_current_offset
    mov rsi, rax
    pop rdi
    call patch_rel32_at_offset
.map_done:
    mov rax, 1
    jmp .done

.index_vec:
    mov rdi, [rbx+8]
    call emit_expr
    call emit_push_rax
    mov rdi, [rbx+16]
    call emit_expr
    call emit_push_rax
    call emit_pop_rcx                  ; rcx = index
    call emit_pop_rdx                  ; rdx = hdr
    call emit_test_rcx_rcx
    call emit_jl_placeholder
    push rax                           ; patch_neg
    ; cmp rcx, [rdx+8]  (len)
    mov al, 0x48
    call write_byte
    mov al, 0x3B
    call write_byte
    mov al, 0x4A
    call write_byte
    mov al, 0x08
    call write_byte
    call emit_jge_placeholder
    push rax                           ; patch_oob
    ; mov rdx, [rdx+16] (data_ptr)
    mov al, 0x48
    call write_byte
    mov al, 0x8B
    call write_byte
    mov al, 0x52
    call write_byte
    mov al, 0x10
    call write_byte
    ; mov rax, [rdx + rcx*8]
    mov al, 0x48
    call write_byte
    mov al, 0x8B
    call write_byte
    mov al, 0x04
    call write_byte
    mov al, 0xCA
    call write_byte
    call emit_jmp_placeholder
    push rax                           ; patch_ok
    call get_current_offset
    mov rsi, rax
    mov rdi, [rsp+16]
    call patch_rel32_at_offset
    call get_current_offset
    mov rsi, rax
    mov rdi, [rsp+8]
    call patch_rel32_at_offset
    call emit_bounds_fail
    call get_current_offset
    mov rsi, rax
    mov rdi, [rsp]
    call patch_rel32_at_offset
    add rsp, 24
    mov rax, 1
    jmp .done

.len_expr:
    ; Arrays and maps keep a count in the block; strings are NUL-terminated.
    mov rdi, [rbx+8]
    call expr_type_full
    mov rdx, rax
    test rdx, rdx
    jnz .len_typed
    ; unknown type: a call result with a block header is length-prefixed,
    ; anything else (untyped parameter) is treated as a string
    mov rdi, [rbx+8]
    call get_expr_ptr_codegen
    cmp qword [rax], EXPR_CALL
    jne .len_default_string
    mov rdx, 3                          ; length-prefixed block (array/tuple)
    jmp .len_typed
.len_default_string:
    mov rdx, 2
.len_typed:
    cmp rdx, 2
    je .len_string
    cmp rdx, 15
    je .len_map
    cmp rdx, 6
    je .len_map
    cmp rdx, 8
    je .len_map
    call emit_expr
    mov al, 0x48
    call write_byte
    mov al, 0x8B
    call write_byte
    mov al, 0x00
    call write_byte                  ; mov rax, [rax]  (array/tuple header)
    mov rax, 1
    jmp .done

.len_map:
    call emit_expr
    mov al, 0x48
    call write_byte
    mov al, 0x8B
    call write_byte
    mov al, 0x40
    call write_byte
    mov al, 0x08
    call write_byte
    mov rax, 1
    jmp .done

.len_string:
    call emit_expr                   ; rax = pointer
    call emit_xor_r10_r10            ; r10 = length
.len_string_loop:
    call get_current_offset
    mov r13, rax                     ; loop head
    call emit_cmp_byte_ptr_rax_zero
    call emit_jz_placeholder
    mov [rt_patch_a], rax            ; end of string
    call emit_inc_rax
    call emit_inc_r10
    call emit_jmp_placeholder
    mov rdi, rax
    mov rsi, r13
    call patch_rel32_at_offset
    call get_current_offset
    mov rsi, rax
    mov rdi, [rt_patch_a]
    call patch_rel32_at_offset
    call emit_mov_rax_r10
    mov rax, 1
    jmp .done

    jmp .done

.number:
    mov rcx, [current_expr_type_ptr]
    mov rdx, [rcx + r12*8]
    cmp rdx, 4
    je .number_float
    mov rdi, [rbx+8]
    call emit_mov_rax_imm64
    mov rax, 1
    jmp .done
.number_float:
    mov rdi, [rbx+8]
    call emit_mov_rax_imm64
    call emit_cvtsi2sd_xmm0_rax
    mov rdi, 1
    mov rcx, [rbx+16]
.lit_scale:
    cmp rcx, 0
    jle .lit_scale_done
    imul rdi, 10
    dec rcx
    jmp .lit_scale
.lit_scale_done:
    call emit_mov_rax_imm64
    call emit_cvtsi2sd_xmm1_rax
    mov rdi, 3
    call emit_sse_op
    call emit_movq_rax_xmm0
    mov rax, 1
    jmp .done

.string:
    mov rdi, [rbx+8]
    call append_rodata_string
    mov rdi, rax
    call emit_mov_rax_imm64_patch
    mov rax, 1
    jmp .done

.variable:
    mov rdi, [rbx+8]
    call emit_load_symbol
    mov rax, 1
    jmp .done

.binary:
    mov rdi, [rbx+16]
    mov rcx, [current_expr_type_ptr]
    cmp qword [rcx + rdi*8], 4
    je .binary_float
    ; Constant folding: if the whole subtree is constant, emit one immediate load
    ; instead of computing at runtime.
    mov rdi, r12
    call try_const_expr
    test rax, rax
    jz .binary_dynamic
    mov rdi, rdx
    call emit_mov_rax_imm64
    mov rax, 1
    jmp .done

.binary_dynamic:
    ; Short-circuit logical operators (must evaluate right side lazily)
    mov rax, [rbx+8]
    cmp rax, OP_LOGAND
    je .op_logand
    cmp rax, OP_LOGOR
    je .op_logor
    ; Strength reduction: division or modulo by a constant with a provable magic
    ; becomes multiply + shift (+ one multiply/subtract for the remainder).
    cmp rax, OP_DIV
    je .strength_try
    cmp rax, OP_MOD
    je .strength_try
    jmp .binary_normal

.op_logand:
    mov rdi, [rbx+16]
    call emit_expr
    test rax, rax
    jz .fail
    call emit_test_rax_rax
    call emit_jz_placeholder
    push rax
    mov rdi, [rbx+24]
    call emit_expr
    test rax, rax
    jz .log_pop1_fail
    call emit_test_rax_rax
    call emit_jz_placeholder
    push rax
    mov rdi, 1
    call emit_mov_rax_imm64
    call emit_jmp_placeholder
    push rax
    call get_current_offset
    mov rsi, rax
    mov rdi, [rsp+8]
    call patch_rel32_at_offset
    call get_current_offset
    mov rsi, rax
    mov rdi, [rsp+16]
    call patch_rel32_at_offset
    xor rdi, rdi
    call emit_mov_rax_imm64
    call get_current_offset
    mov rsi, rax
    mov rdi, [rsp]
    call patch_rel32_at_offset
    add rsp, 24
    mov rax, 1
    jmp .done

.op_logor:
    mov rdi, [rbx+16]
    call emit_expr
    test rax, rax
    jz .fail
    call emit_test_rax_rax
    call emit_jnz_placeholder
    push rax
    mov rdi, [rbx+24]
    call emit_expr
    test rax, rax
    jz .log_pop1_fail
    call emit_test_rax_rax
    call emit_jnz_placeholder
    push rax
    xor rdi, rdi
    call emit_mov_rax_imm64
    call emit_jmp_placeholder
    push rax
    call get_current_offset
    mov rsi, rax
    mov rdi, [rsp+8]
    call patch_rel32_at_offset
    call get_current_offset
    mov rsi, rax
    mov rdi, [rsp+16]
    call patch_rel32_at_offset
    mov rdi, 1
    call emit_mov_rax_imm64
    call get_current_offset
    mov rsi, rax
    mov rdi, [rsp]
    call patch_rel32_at_offset
    add rsp, 24
    mov rax, 1
    jmp .done

.log_pop1_fail:
    pop rcx
    jmp .fail

.binary_float:
    mov rdi, [rbx+16]
    call emit_expr
    call emit_push_rax
    mov rdi, [rbx+24]
    call emit_expr
    call emit_movq_xmm1_rax
    call emit_pop_rcx
    call emit_movq_xmm0_rcx
    mov rdi, [rbx+8]
    cmp rdi, OP_ADD
    je .f_add
    cmp rdi, OP_SUB
    je .f_sub
    cmp rdi, OP_MUL
    je .f_mul
    cmp rdi, OP_DIV
    je .f_div
    call emit_ucomisd_xmm0_xmm1
    mov rdi, [rbx+8]
    cmp rdi, OP_LT
    jne .f_n1
    xor rdi, rdi
    jmp .f_cc
.f_n1:
    cmp rdi, OP_LE
    jne .f_n2
    mov rdi, 1
    jmp .f_cc
.f_n2:
    cmp rdi, OP_GT
    jne .f_n3
    mov rdi, 2
    jmp .f_cc
.f_n3:
    cmp rdi, OP_GE
    jne .f_n4
    mov rdi, 3
    jmp .f_cc
.f_n4:
    cmp rdi, OP_EQ
    jne .f_n5
    mov rdi, 4
    jmp .f_cc
.f_n5:
    mov rdi, 5
.f_cc:
    call emit_setcc_al_by_code
    mov rax, 1
    jmp .done
.f_add:
    xor rdi, rdi
    jmp .f_math
.f_sub:
    mov rdi, 1
    jmp .f_math
.f_mul:
    mov rdi, 2
    jmp .f_math
.f_div:
    mov rdi, 3
.f_math:
    call emit_sse_op
    call emit_movq_rax_xmm0
    mov rax, 1
    jmp .done

.strength_try:
    mov rdi, [rbx+24]
    call try_const_expr
    test rax, rax
    jz .binary_normal
    cmp rdx, 2
    jl .binary_normal
    ; Search the smallest shift s with m=ceil(2^(64+s)/d) and
    ; e=m*d-2^(64+s) < 2^(s+1). For every signed input |x| <= 2^63,
    ; |x|*e < 2^(64+s), so the quotient cannot cross the next integer.
    ; At s=floor(log2 d) every non-power-of-two d satisfies this test.
    mov r8,rdx
    xor r13d,r13d
    mov r9d,1
.search_shift:
    cmp r9,r8
    jae .binary_normal
    mov rdx,r9
    xor eax,eax
    div r8
    test rdx,rdx
    jz .verify
    inc rax
    jz .binary_normal
.verify:
    mov r10,rax
    mul r8
    cmp rdx,r9
    jne .binary_normal
    cmp rax,r8
    jae .binary_normal
    add r9,r9
    cmp rax,r9
    jb .certified
    inc r13d
    jmp .search_shift
.certified:
    push r8
    push r10
    mov rdi,[rbx+16]
    call emit_expr
    test rax,rax
    jz .strength_failed
    call emit_mov_rcx_rax
    pop rdi
    mov rax,[rsp]
    lea rdx,[rax-1]
    test rax,rdx
    jz .power
    ; For non-powers e>0. Floor(x*m/K) undershoots trunc(x/d) by
    ; exactly one for every negative x, including exact multiples.
    push rdi
    call emit_mov_rdx_imm64
    pop rax
    lea rdi,[div_product]
    mov esi,div_correct-div_product
    test rax,rax
    jns .product
    ; Signed IMUL interpreted the multiplier as m-2^64.
    add esi,div_shift-div_correct
.product:
    call write_template
    test r13d,r13d
    jz .truncate
    lea rdi,[div_shift]
    mov esi,div_truncate-div_shift-1
    call write_template
    mov eax,r13d
    call write_byte
.truncate:
    lea rdi,[div_truncate]
    mov esi,div_bias-div_truncate
    call write_template
    jmp .quotient
.power:
    ; Powers have zero reciprocal error. Bias negatives by d-1.
    bsf r13,rax
    lea rdi,[div_bias]
    mov esi,div_power-div_bias-1
    call write_template
    mov eax,64
    sub eax,r13d
    call write_byte
    lea rdi,[div_power]
    mov esi,div_end-div_power-1
    call write_template
    mov eax,r13d
    call write_byte
.quotient:
    pop rdi
    cmp qword [rbx+8],OP_DIV
    je .strength_done
    call emit_mov_rdx_imm64
    call emit_imul_rax_rdx
    call emit_sub_rcx_rax
    call emit_mov_rax_rcx_reg
.strength_done:
    mov eax,1
    jmp .done
.strength_failed:
    add rsp,16
    jmp .fail

.binary_normal:
    mov rdi, [rbx+16]
    call emit_expr
    test rax, rax
    jz .fail
    call emit_push_rax

    mov rdi, [rbx+24]
    call emit_expr
    test rax, rax
    jz .fail
    call emit_pop_rcx

    mov rax, [rbx+8]
    cmp rax, OP_ADD
    je .op_add
    cmp rax, OP_SUB
    je .op_sub
    cmp rax, OP_MUL
    je .op_mul
    cmp rax, OP_DIV
    je .op_div
    cmp rax, OP_MOD
    je .op_mod
    cmp rax, OP_BIT_AND
    je .op_bitand
    cmp rax, OP_BIT_OR
    je .op_bitor
    cmp rax, OP_BIT_XOR
    je .op_bitxor
    cmp rax, OP_SHL
    je .op_shl
    cmp rax, OP_SHR
    je .op_shr
    cmp rax, OP_USHR
    je .op_ushr
    cmp rax, OP_EQ
    je .op_eq
    cmp rax, OP_NE
    je .op_ne
    cmp rax, OP_LT
    je .op_lt
    cmp rax, OP_LE
    je .op_le
    cmp rax, OP_GT
    je .op_gt
    cmp rax, OP_GE
    je .op_ge
    jmp .fail

.op_bitand:
    call emit_and_rax_rcx
    mov rax, 1
    jmp .done

.op_bitor:
    call emit_or_rax_rcx
    mov rax, 1
    jmp .done

.op_bitxor:
    call emit_xor_rax_rcx
    mov rax, 1
    jmp .done

.op_shl:
    call emit_mov_rdx_rcx              ; rdx = left
    call emit_mov_rcx_rax              ; rcx = right (shift count)
    call emit_mov_rax_rdx              ; rax = left
    call emit_shl_rax_cl
    mov rax, 1
    jmp .done

.op_shr:
    call emit_mov_rdx_rcx
    call emit_mov_rcx_rax
    call emit_mov_rax_rdx
    call emit_sar_rax_cl
    mov rax, 1
    jmp .done

.op_ushr:
    call emit_mov_rdx_rcx
    call emit_mov_rcx_rax
    call emit_mov_rax_rdx
    call emit_shr_rax_cl
    mov rax, 1
    jmp .done

.op_add:
    call emit_add_rax_rcx
    mov rax, 1
    jmp .done

.op_sub:
    call emit_mov_rdx_rcx
    call emit_sub_rdx_rax
    call emit_mov_rax_rdx
    mov rax, 1
    jmp .done

.op_mul:
    call emit_imul_rax_rcx
    mov rax, 1
    jmp .done

.op_div:
    call emit_mov_r8_rax
    call emit_mov_rax_rcx
    call emit_cqo
    call emit_idiv_r8
    mov rax, 1
    jmp .done

.op_mod:
    call emit_mov_r8_rax            ; r8 = right
    call emit_mov_rax_rcx           ; rax = left
    call emit_cqo
    call emit_idiv_r8               ; rdx = remainder
    call emit_mov_rax_rdx
    mov rax, 1
    jmp .done

.op_eq:
    call emit_cmp_rcx_rax
    mov rdi, 0x94
    call emit_setcc_al
    call emit_movzx_rax_al
    mov rax, 1
    jmp .done

.op_ne:
    call emit_cmp_rcx_rax
    mov rdi, 0x95
    call emit_setcc_al
    call emit_movzx_rax_al
    mov rax, 1
    jmp .done

.op_lt:
    call emit_cmp_rcx_rax
    mov rdi, 0x9C
    call emit_setcc_al
    call emit_movzx_rax_al
    mov rax, 1
    jmp .done

.op_le:
    call emit_cmp_rcx_rax
    mov rdi, 0x9E
    call emit_setcc_al
    call emit_movzx_rax_al
    mov rax, 1
    jmp .done

.op_gt:
    call emit_cmp_rcx_rax
    mov rdi, 0x9F
    call emit_setcc_al
    call emit_movzx_rax_al
    mov rax, 1
    jmp .done

.op_ge:
    call emit_cmp_rcx_rax
    mov rdi, 0x9D
    call emit_setcc_al
    call emit_movzx_rax_al
    mov rax, 1
    jmp .done

.call_expr:
    mov rdi, rbx
    call emit_call_with_args
    jmp .done

.fail:
    xor rax, rax

.done:
    pop r13
    pop r12
    pop rbx
    ret

emit_print_item:
    push rbx
    mov rbx, rdi
    call get_expr_ptr_codegen
    mov rdx, [rax]
    ; Any string-typed value (literal, variable, call result or expression such
    ; as a concatenation) goes through the runtime, which scans for the
    ; terminator. expr_type_full also resolves call results.
    push rax                         ; keep the expression node pointer
    mov rdi, rbx
    call expr_type_full
    mov rdx, rax                     ; resolved type
    pop rax                          ; restore the node pointer
    cmp rdx,27
    jne .not_char
    mov rdi,rbx
    call emit_expr
    surface_fragment char_write,char_args_end
    mov edi,RT_WRITE
    call emit_call_runtime
    call emit_pop_rax
    mov eax,1
    jmp .done
.not_char:
    cmp rdx,26
    jne .not_uint
    mov rdi,rbx
    call emit_expr
    mov edi,RT_PRINT_UINT
    call emit_call_runtime
    mov eax,1
    jmp .done
.not_uint:
    cmp rdx, 2
    je .as_string
    cmp rdx, 4
    je .as_float
    cmp rdx, EXPR_STRING
    jne .numeric
    mov rdi, [rax+8]
    call append_rodata_string
    mov rdi, rax
    call emit_print_string_rodata
    mov rax, 1
    pop rbx
    ret

.as_float:
    mov rdi, rbx
    call emit_expr
    mov rdi, RT_PRINT_FLOAT
    call emit_call_runtime
    mov rax, 1
    jmp .done

.as_string:
    mov rdi, rbx
    call emit_expr
    call emit_push_rax
    call emit_pop_rcx
    mov rdi, RT_PRINT_STR
    call emit_call_runtime
    mov rax, 1
    jmp .done

.numeric:
    cmp rdx, EXPR_VARIABLE
    jne .generic_numeric
    mov rcx, [rax+8]                 ; symbol index
    mov rdx, [current_symbol_type_ptr]
    cmp qword [rdx + rcx*8], 2       ; TYPE_STRING
    jne .numeric_int
    mov rdi, rcx
    call emit_load_symbol            ; rax = string pointer
    call emit_push_rax
    call emit_pop_rcx
    mov rdi, RT_PRINT_STR
    call emit_call_runtime
    mov rax, 1
    jmp .done
.numeric_int:
    mov rdi, [rax+8]
    call emit_load_symbol
    call emit_print_int_rax
    mov rax, 1
    jmp .done

.generic_numeric:
    mov rdi, rbx
    call emit_expr
    test rax, rax
    jz .done
    call emit_print_int_rax
    mov rax, 1
.done:
    pop rbx
    ret


; ==================== Generic register encoders ====================
;
; Register ids are the hardware encodings: rax=0 rcx=1 rdx=2 r8=8 r9=9 r10=10 r11=11.

; REX prefix for a 64-bit operation. rdi = R bit, rsi = B bit.
emit_rex:
    mov al, 0x48
    test rdi, rdi
    jz .no_r
    or al, 4
.no_r:
    test rsi, rsi
    jz .no_b
    or al, 1
.no_b:
    call write_byte
    ret

; mov reg, reg   (rdi = dst, rsi = src)
emit_mov_reg_reg:
    push rbx
    push r12
    mov rbx, rdi
    mov r12, rsi
    mov rdi, r12
    shr rdi, 3
    and rdi, 1
    mov rsi, rbx
    shr rsi, 3
    and rsi, 1
    call emit_rex
    mov al, 0x89
    call write_byte
    mov al, 0xC0
    mov rcx, r12
    and rcx, 7
    shl rcx, 3
    or al, cl
    mov rcx, rbx
    and rcx, 7
    or al, cl
    call write_byte
    pop r12
    pop rbx
    ret

; mov reg, imm64   (rdi = immediate, rsi = reg)
emit_mov_reg_imm64:
    push rbx
    push r12
    mov rbx, rdi
    mov r12, rsi
    mov rdi, 0
    mov rsi, r12
    shr rsi, 3
    and rsi, 1
    call emit_rex
    mov al, 0xB8
    mov rcx, r12
    and rcx, 7
    or al, cl
    call write_byte
    mov rdi, rbx
    call write_qword
    pop r12
    pop rbx
    ret

; mov reg, imm64 with a data patch (rdi = rodata/data offset, rsi = reg)
emit_mov_reg_imm64_patch:
    push rbx
    push r12
    mov rbx, rdi
    mov r12, rsi
    mov rdi, 0
    mov rsi, r12
    shr rsi, 3
    and rsi, 1
    call emit_rex
    mov al, 0xB8
    mov rcx, r12
    and rcx, 7
    or al, cl
    call write_byte
    call get_current_offset
    mov rsi, rbx
    mov rdi, rax
    call store_data_patch
    xor rdi, rdi
    call write_qword
    pop r12
    pop rbx
    ret

; mov reg, [rbp+disp32]   (rdi = disp, rsi = reg)
emit_mov_reg_rbp_disp32:
    push rbx
    push r12
    mov rbx, rdi
    mov r12, rsi
    mov rdi, r12
    shr rdi, 3
    and rdi, 1
    mov rsi, 0
    call emit_rex
    mov al, 0x8B
    call write_byte
    mov al, 0x85
    mov rcx, r12
    and rcx, 7
    shl rcx, 3
    or al, cl
    call write_byte
    mov rdi, rbx
    call write_dword
    pop r12
    pop rbx
    ret

; mov [rbp+disp32], reg   (rdi = disp, rsi = reg)
emit_mov_rbp_disp32_reg:
    push rbx
    push r12
    mov rbx, rdi
    mov r12, rsi
    mov rdi, r12
    shr rdi, 3
    and rdi, 1
    mov rsi, 0
    call emit_rex
    mov al, 0x89
    call write_byte
    mov al, 0x85
    mov rcx, r12
    and rcx, 7
    shl rcx, 3
    or al, cl
    call write_byte
    mov rdi, rbx
    call write_dword
    pop r12
    pop rbx
    ret

; ALU reg, reg   (rdi = dst, rsi = src, rdx = opcode: 1 add, 0x29 sub, 0x39 cmp)
emit_alu_reg_reg:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov rdi, r12
    shr rdi, 3
    and rdi, 1
    mov rsi, rbx
    shr rsi, 3
    and rsi, 1
    call emit_rex
    mov rax, r13
    call write_byte
    mov al, 0xC0
    mov rcx, r12
    and rcx, 7
    shl rcx, 3
    or al, cl
    mov rcx, rbx
    and rcx, 7
    or al, cl
    call write_byte
    pop r13
    pop r12
    pop rbx
    ret

; imul reg, reg  (rdi = dst, rsi = src)
emit_imul_reg_reg:
    push rbx
    push r12
    mov rbx, rdi
    mov r12, rsi
    mov rdi, rbx
    shr rdi, 3
    and rdi, 1
    mov rsi, r12
    shr rsi, 3
    and rsi, 1
    call emit_rex
    mov al, 0x0F
    call write_byte
    mov al, 0xAF
    call write_byte
    mov al, 0xC0
    mov rcx, rbx
    and rcx, 7
    shl rcx, 3
    or al, cl
    mov rcx, r12
    and rcx, 7
    or al, cl
    call write_byte
    pop r12
    pop rbx
    ret

; setcc reg, reg (rdi = reg, sil = condition opcode) then zero-extend
emit_setcc_reg:
    push rbx
    push r12
    mov rbx, rdi
    mov r12, rsi
    mov rdi, 0
    mov rsi, rbx
    shr rsi, 3
    and rsi, 1
    call emit_rex
    mov al, 0x0F
    call write_byte
    mov al, r12b
    call write_byte
    mov al, 0xC0
    mov rcx, rbx
    and rcx, 7
    or al, cl
    call write_byte
    ; movzx reg, reg8
    mov rdi, rbx
    shr rdi, 3
    and rdi, 1
    mov rsi, rbx
    shr rsi, 3
    and rsi, 1
    call emit_rex
    mov al, 0x0F
    call write_byte
    mov al, 0xB6
    call write_byte
    mov al, 0xC0
    mov rcx, rbx
    and rcx, 7
    shl rcx, 3
    or al, cl
    mov rcx, rbx
    and rcx, 7
    or al, cl
    call write_byte
    pop r12
    pop rbx
    ret

; push/pop an arbitrary register (rdi = reg id)
emit_push_reg:
    push rbx
    mov rbx, rdi
    mov rdi, 0
    mov rsi, rbx
    shr rsi, 3
    and rsi, 1
    call emit_rex
    mov al, 0x50
    mov rcx, rbx
    and rcx, 7
    or al, cl
    call write_byte
    pop rbx
    ret

emit_pop_reg:
    push rbx
    mov rbx, rdi
    mov rdi, 0
    mov rsi, rbx
    shr rsi, 3
    and rsi, 1
    call emit_rex
    mov al, 0x58
    mov rcx, rbx
    and rcx, 7
    or al, cl
    call write_byte
    pop rbx
    ret

; ==================== Loop context ====================

loop_begin:
    push rax
    push rcx
    mov rax, [loop_depth]
    cmp rax, 31
    jge .done
    mov rcx, [break_patch_count]
    mov [loop_break_start + rax*8], rcx
    mov rcx, [continue_patch_count]
    mov [loop_continue_start + rax*8], rcx
    inc qword [loop_depth]
.done:
    pop rcx
    pop rax
    ret

; Patches this loop's pending `continue` jumps to rdi.
loop_patch_continues:
    push rbx
    push r12
    push r13
    mov r12, rdi
    mov rax, [loop_depth]
    cmp rax, 1
    jl .done
    dec rax
    mov rbx, rax
    xor r13, r13
    mov rcx, [continue_patch_count]
.loop:
    cmp r13, rcx
    jae .done
    cmp [continue_patch_depth + r13*8], rbx
    jne .skip
    mov qword [continue_patch_depth + r13*8], -1
    push rcx
    mov rdi, [continue_patch_pos + r13*8]
    mov rsi, r12
    call patch_rel32_at_offset
    pop rcx
.skip:
    inc r13
    jmp .loop
.done:
    pop r13
    pop r12
    pop rbx
    ret

; Closes the innermost loop and patches its `break` jumps to rdi.
loop_end:
    push rbx
    push r12
    push r13
    mov r12, rdi
    dec qword [loop_depth]
    mov rbx, [loop_depth]
    xor r13, r13
    mov rcx, [break_patch_count]
.loop:
    cmp r13, rcx
    jae .after_patch
    cmp [break_patch_depth + r13*8], rbx
    jne .skip
    mov qword [break_patch_depth + r13*8], -1
    push rcx
    mov rdi, [break_patch_pos + r13*8]
    mov rsi, r12
    call patch_rel32_at_offset
    pop rcx
.skip:
    inc r13
    jmp .loop
.after_patch:
    cmp qword [loop_depth], 0
    jne .done
    mov qword [break_patch_count], 0
    mov qword [continue_patch_count], 0
.done:
    pop r13
    pop r12
    pop rbx
    ret

emit_statement_chain:
    push rbx
    push r12
    push r13
    push r14
    push r15

    mov rbx, rdi
    mov r15, 16384
.loop:
    dec r15
    js .done
    cmp rbx, -1
    je .success
    cmp rbx, 16384
    jae .done
    mov rdi, rbx
    call get_stmt_ptr_codegen
    mov r12, rax
    push r12
    mov rax, [r12]
    cmp rax, STMT_ASSIGN
    je .assign
    cmp rax, STMT_PRINT
    je .print
    cmp rax, STMT_WHILE
    je .while_stmt
    cmp rax, STMT_IF
    je .if_stmt
    cmp rax, STMT_CALL
    je .call_stmt
    cmp rax, STMT_RETURN
    je .return_stmt
    cmp rax, STMT_FOR
    je .for_stmt
    cmp rax, STMT_BREAK
    je .break_stmt
    cmp rax, STMT_CONTINUE
    je .continue_stmt
    cmp rax, STMT_INDEX_ASSIGN
    je .index_assign
    cmp rax, STMT_WRITE_FILE
    je .write_file_stmt
    cmp rax, STMT_EXPR
    je .expr_stmt
    cmp rax, STMT_LOAD_ENV
    je .load_env_stmt
    cmp rax, STMT_MEM_WRITE
    je .mem_write_stmt
    cmp rax, STMT_DEREF_ASSIGN
    je .deref_assign_stmt
    cmp rax, STMT_WRITE_BYTES
    je .write_bytes_stmt
    jmp .next

.write_bytes_stmt:
    ; [8] = path string expr, [16] = vec expr ([cap][len][data_ptr])
    mov rdi, [r12+8]
    call emit_expr
    call emit_push_rax                   ; path
    mov rdi, [r12+16]
    call emit_expr
    call emit_push_rax                   ; vec hdr
    call emit_pop_rdx                    ; rdx = vec hdr
    call emit_pop_rcx                    ; rcx = path
    ; Save rbx, r12, r13, r14, r15 (generated code)
    mov al, 0x53
    call write_byte
    mov al, 0x41
    call write_byte
    mov al, 0x54
    call write_byte
    mov al, 0x41
    call write_byte
    mov al, 0x55
    call write_byte
    mov al, 0x41
    call write_byte
    mov al, 0x56
    call write_byte
    mov al, 0x41
    call write_byte
    mov al, 0x57
    call write_byte
    ; mov r12, rcx (path); mov r13, [rdx+8] (len); mov r14, [rdx+16] (data_ptr)
    mov al, 0x49
    call write_byte
    mov al, 0x89
    call write_byte
    mov al, 0xCC
    call write_byte
    mov al, 0x4C
    call write_byte
    mov al, 0x8B
    call write_byte
    mov al, 0x6A
    call write_byte
    mov al, 0x08
    call write_byte
    mov al, 0x4C
    call write_byte
    mov al, 0x8B
    call write_byte
    mov al, 0x72
    call write_byte
    mov al, 0x10
    call write_byte
    ; Allocate r13 + 1 bytes via Tier-3 slab: lea rcx, [r13+1] (49 8D 4D 01)
    mov al, 0x49
    call write_byte
    mov al, 0x8D
    call write_byte
    mov al, 0x4D
    call write_byte
    mov al, 0x01
    call write_byte
    call t23_emit_slab_alloc
    ; mov rbx, rax (packed_buf); xor ecx, ecx (i = 0)
    mov al, 0x48
    call write_byte
    mov al, 0x89
    call write_byte
    mov al, 0xC3
    call write_byte
    mov al, 0x31
    call write_byte
    mov al, 0xC9
    call write_byte
    ; Pack loop: while rcx < r13: al = byte [r14 + rcx*8]; mov [rbx + rcx], al; inc rcx
    call get_current_offset
    push rax                             ; loop_off
    ; cmp rcx, r13 (4C 39 E9)
    mov al, 0x4C
    call write_byte
    mov al, 0x39
    call write_byte
    mov al, 0xE9
    call write_byte
    call emit_jge_placeholder
    push rax                             ; done_patch
    ; mov al, [r14 + rcx*8] (41 8A 04 CE); mov [rbx + rcx], al (88 04 0B); inc rcx (48 FF C1)
    mov al, 0x41
    call write_byte
    mov al, 0x8A
    call write_byte
    mov al, 0x04
    call write_byte
    mov al, 0xCE
    call write_byte
    mov al, 0x88
    call write_byte
    mov al, 0x04
    call write_byte
    mov al, 0x0B
    call write_byte
    mov al, 0x48
    call write_byte
    mov al, 0xFF
    call write_byte
    mov al, 0xC1
    call write_byte
    call emit_jmp_placeholder
    mov rdi, rax
    mov rsi, [rsp+8]                     ; loop_off
    call patch_rel32_at_offset
    call get_current_offset
    mov rsi, rax
    pop rdi                              ; done_patch
    call patch_rel32_at_offset
    pop rax                              ; discard loop_off
    ; sub rsp, 64 (shadow + 3 stack args + &written at [rsp+56])
    mov rdi, 64
    call emit_sub_rsp_imm32
    ; CreateFileA(r12, 0x40000000, 0, 0, 2, 0x80, 0)
    mov al, 0x4C
    call write_byte
    mov al, 0x89
    call write_byte
    mov al, 0xE1                         ; mov rcx, r12
    call write_byte
    mov rdi, 0x40000000
    call emit_mov_rdx_imm64
    call emit_xor_r8_r8
    call emit_xor_r9_r9
    mov rdi, 2                           ; CREATE_ALWAYS
    call emit_mov_rax_imm64
    mov rdi, 32
    call emit_mov_rsp_disp32_from_rax
    mov rdi, 0x80
    call emit_mov_rax_imm64
    mov rdi, 40
    call emit_mov_rsp_disp32_from_rax
    call emit_xor_rax_rax
    mov rdi, 48
    call emit_mov_rsp_disp32_from_rax
    mov rdi, IMPORT_CREATEFILEA
    call emit_call_import
    ; mov r15, rax (handle)
    mov al, 0x49
    call write_byte
    mov al, 0x89
    call write_byte
    mov al, 0xC7
    call write_byte
    ; WriteFile(r15, rbx, r13, rsp+56, 0)
    mov al, 0x4C
    call write_byte
    mov al, 0x89
    call write_byte
    mov al, 0xF9                         ; mov rcx, r15
    call write_byte
    mov al, 0x48
    call write_byte
    mov al, 0x89
    call write_byte
    mov al, 0xDA                         ; mov rdx, rbx
    call write_byte
    mov al, 0x4D
    call write_byte
    mov al, 0x89
    call write_byte
    mov al, 0xE8                         ; mov r8, r13
    call write_byte
    ; lea r9, [rsp+56] (4C 8D 4C 24 38)
    mov al, 0x4C
    call write_byte
    mov al, 0x8D
    call write_byte
    mov al, 0x4C
    call write_byte
    mov al, 0x24
    call write_byte
    mov al, 0x38
    call write_byte
    call emit_xor_rax_rax
    mov rdi, 32
    call emit_mov_rsp_disp32_from_rax
    mov rdi, IMPORT_WRITEFILE
    call emit_call_import
    ; CloseHandle(r15)
    mov al, 0x4C
    call write_byte
    mov al, 0x89
    call write_byte
    mov al, 0xF9
    call write_byte
    mov rdi, IMPORT_CLOSEHANDLE
    call emit_call_import
    ; Free temporary packed_buf in rbx: mov rcx, rbx (48 89 D9)
    mov al, 0x48
    call write_byte
    mov al, 0x89
    call write_byte
    mov al, 0xD9
    call write_byte
    mov byte [t23_used], 1
    mov rdi, RT_INT_SLAB_FREE
    call emit_call_runtime
    mov rdi, 64
    call emit_add_rsp_imm32
    ; pop r15, r14, r13, r12, rbx
    mov al, 0x41
    call write_byte
    mov al, 0x5F
    call write_byte
    mov al, 0x41
    call write_byte
    mov al, 0x5E
    call write_byte
    mov al, 0x41
    call write_byte
    mov al, 0x5D
    call write_byte
    mov al, 0x41
    call write_byte
    mov al, 0x5C
    call write_byte
    mov al, 0x5B
    call write_byte
    jmp .next

.mem_write_stmt:
.deref_assign_stmt:
    ; [8] = addr/ptr expr, [16] = val expr -> mov [rcx], rax (48 89 01)
    mov rdi, [r12+8]
    call emit_expr
    call emit_push_rax
    mov rdi, [r12+16]
    call emit_expr
    call emit_pop_rcx
    mov al, 0x48
    call write_byte
    mov al, 0x89
    call write_byte
    mov al, 0x01
    call write_byte
    jmp .next

.load_env_stmt:
    ; mov rax, r11 (4C 89 D8) then store into env symbol slot
    mov al, 0x4C
    call write_byte
    mov al, 0x89
    call write_byte
    mov al, 0xD8
    call write_byte
    mov rdi, [r12+8]
    call emit_store_symbol
    jmp .next

.expr_stmt:
    mov rdi, [r12+8]
    call emit_expr
    jmp .next

.write_file_stmt:
    ; [8] = path expression, [16] = data expression
    mov rdi, [r12+8]
    call emit_expr
    call emit_push_rax
    mov rdi, [r12+16]
    call emit_expr
    call emit_push_rax
    call emit_pop_rdx                     ; rdx = data
    call emit_pop_rcx                     ; rcx = path
    mov rdi, RT_WRITE_FILE
    call emit_call_runtime
    jmp .next

.index_assign:
    mov rdi, [r12+8]
    call expr_type_full
    cmp rax, 6
    je .index_assign_map
    cmp rax, 15
    je .index_assign_map
    cmp rax, 12
    je .index_assign_smap
    cmp rax, 16
    je .index_assign_smap
    cmp rax, 8
    je .index_assign_vec
    mov rdi, [r12+8]
    call emit_expr
    call emit_push_rax                 ; array pointer
    mov rdi, [r12+16]
    call emit_expr
    call emit_push_rax                 ; index
    mov rdi, [r12+24]
    call emit_expr
    call emit_push_rax                 ; value
    call emit_pop_rax                  ; rax = value
    call emit_pop_rcx                  ; rcx = index
    call emit_pop_rdx                  ; rdx = array pointer

    call emit_test_rcx_rcx
    call emit_jl_placeholder
    mov r12, rax                       ; negative index
    call emit_cmp_rcx_ptr_rdx
    call emit_jge_placeholder
    mov r13, rax                       ; index >= length
    mov rdi, 8
    call emit_add_rdx_imm8
    call emit_store_indexed_rax
    call emit_jmp_placeholder
    mov [rt_patch_a], rax

    call get_current_offset            ; bounds failure block
    mov rsi, rax
    mov rdi, r12
    call patch_rel32_at_offset
    call get_current_offset
    mov rsi, rax
    mov rdi, r13
    call patch_rel32_at_offset
    call emit_bounds_fail

    call get_current_offset            ; continue after the store
    mov rsi, rax
    mov rdi, [rt_patch_a]
    call patch_rel32_at_offset
    jmp .next

.index_assign_vec:
    mov rdi, [r12+8]
    call emit_expr
    call emit_push_rax                 ; hdr
    mov rdi, [r12+16]
    call emit_expr
    call emit_push_rax                 ; idx
    mov rdi, [r12+24]
    call emit_expr
    call emit_push_rax                 ; val
    call emit_pop_rax                  ; rax = val
    call emit_pop_rcx                  ; rcx = idx
    call emit_pop_rdx                  ; rdx = hdr
    call emit_test_rcx_rcx
    call emit_jl_placeholder
    push rax                           ; patch_neg
    call emit_cmp_rcx_ptr_rdx          ; cmp rcx, [rdx] (cap)
    call emit_jge_placeholder
    push rax                           ; patch_oob
    ; If idx >= len, advance len = idx + 1
    mov al, 0x48
    call write_byte
    mov al, 0x3B
    call write_byte
    mov al, 0x4A
    call write_byte
    mov al, 0x08
    call write_byte
    mov al, 0x7C
    call write_byte
    mov al, 0x08
    call write_byte
    mov al, 0x4C
    call write_byte
    mov al, 0x8D
    call write_byte
    mov al, 0x59
    call write_byte
    mov al, 0x01
    call write_byte
    mov al, 0x4C
    call write_byte
    mov al, 0x89
    call write_byte
    mov al, 0x5A
    call write_byte
    mov al, 0x08
    call write_byte
    ; mov rdx, [rdx+16] (data_ptr)
    mov al, 0x48
    call write_byte
    mov al, 0x8B
    call write_byte
    mov al, 0x52
    call write_byte
    mov al, 0x10
    call write_byte
    ; mov [rdx + rcx*8], rax
    mov al, 0x48
    call write_byte
    mov al, 0x89
    call write_byte
    mov al, 0x04
    call write_byte
    mov al, 0xCA
    call write_byte
    call emit_jmp_placeholder
    push rax                           ; patch_ok
    call get_current_offset
    mov rsi, rax
    mov rdi, [rsp+16]
    call patch_rel32_at_offset
    call get_current_offset
    mov rsi, rax
    mov rdi, [rsp+8]
    call patch_rel32_at_offset
    call emit_bounds_fail
    call get_current_offset
    mov rsi, rax
    mov rdi, [rsp]
    call patch_rel32_at_offset
    add rsp, 24
    jmp .next

.for_stmt:
%ifndef VOID_DISABLE_QUOTIENT_SUM
    call try_quotient_sum
    test eax,eax
    jnz .next
%endif
%ifndef VOID_DISABLE_GROUPS
    call try_grouped_fold
    test eax,eax
    jnz .next
%endif
    ; [8] = loop variable symbol, [16] = body, [24] = loop info index
    call loop_begin
    mov rax, [current_loop_info_ptr]
    mov rcx, [r12+24]
    shl rcx, 4
    add rax, rcx
    mov r13, rax                       ; (start, end) pair

    mov rdi, [r13]
    call emit_expr
    mov rdi, [r12+8]
    call emit_store_symbol

    call get_current_offset
    mov r14, rax                       ; loop head

    mov rdi, [r12+8]
    call emit_load_symbol
    call emit_push_rax
    mov rdi, [r13+8]
    call emit_expr
    call emit_pop_rcx
    call emit_cmp_rcx_rax
    call emit_jge_placeholder
    mov r15, rax                       ; exit patch site

    mov rdi, [r12+16]
    cmp rdi, -1
    je .for_increment
    call emit_statement_chain

.for_increment:
    call get_current_offset
    mov rdi, rax
    call loop_patch_continues
    mov rdi, [r12+8]
    mov rsi, OP_ADD
    mov rdx, 1
    call emit_compound_assign_imm
    call emit_jmp_placeholder
    mov rdi, rax
    mov rsi, r14
    call patch_rel32_at_offset
    call get_current_offset
    mov rsi, rax
    mov rdi, r15
    call patch_rel32_at_offset
    call get_current_offset
    mov rdi, rax
    call loop_end
    jmp .next

.index_assign_map:
    mov rdi, [r12+8]
    call emit_expr
    call emit_push_rax
    mov rdi, [r12+16]
    call emit_expr
    call emit_push_rax
    mov rdi, [r12+24]
    call emit_expr
    call emit_push_rax
    call emit_pop_r8
    call emit_pop_rdx
    call emit_pop_rcx
    mov rdi, RT_MAP_SET
    call emit_call_runtime
    jmp .next

.index_assign_smap:
    mov rdi, [r12+8]
    call emit_expr
    call emit_push_rax
    mov rdi, [r12+16]
    call emit_expr
    call emit_push_rax
    mov rdi, [r12+24]
    call emit_expr
    call emit_push_rax
    call emit_pop_r8
    call emit_pop_rdx
    call emit_pop_rcx
    call emit_smap_set_inline
    jmp .next

.break_stmt:
    cmp qword [loop_depth], 0
    je .next
    call emit_jmp_placeholder
    mov rcx, [break_patch_count]
    cmp rcx, 256
    jge .next
    mov [break_patch_pos + rcx*8], rax
    mov rdx, [loop_depth]
    dec rdx
    sub rdx, [r12+8]
    mov [break_patch_depth + rcx*8], rdx
    inc qword [break_patch_count]
    pop r12
    jmp .success

.continue_stmt:
    cmp qword [loop_depth], 0
    je .next
    call emit_jmp_placeholder
    mov rcx, [continue_patch_count]
    cmp rcx, 256
    jge .next
    mov [continue_patch_pos + rcx*8], rax
    mov rdx, [loop_depth]
    dec rdx
    sub rdx, [r12+8]
    mov [continue_patch_depth + rcx*8], rdx
    inc qword [continue_patch_count]
    pop r12
    jmp .success

.call_stmt:
    mov rdi, r12
    call emit_call_with_args
    jmp .next

.return_stmt:
    mov rdi, [r12+8]
    call emit_expr
    call t23_emit_fn_return
    call emit_leave_ret
    pop r12                        ; balance the per-iteration push
    jmp .success                   ; the rest of this block is unreachable

.assign:
    ; Peephole: `x = x + const` / `x = x - const` becomes one read-modify-write.
    mov rdi, [r12+16]
    call get_expr_ptr_codegen
    cmp qword [rax], EXPR_BINARY
    jne .assign_generic
    mov rax, [rax+8]                 ; operator
    cmp rax, OP_ADD
    je .assign_try_compound
    cmp rax, OP_SUB
    jne .assign_generic
.assign_try_compound:
    mov rdi, [r12+16]
    call get_expr_ptr_codegen
    mov rbx, rax                     ; binary node
    mov r13, [rbx+16]                ; left expr index
    mov r14, [rbx+24]                ; right expr index

    ; left must be the same variable as the target
    mov rdi, r13
    call get_expr_ptr_codegen
    cmp qword [rax], EXPR_VARIABLE
    jne .assign_try_right_var
    mov rcx, [rax+8]
    cmp rcx, [r12+8]
    jne .assign_generic
    mov rdi, r14                     ; constant on the right
    jmp .assign_fold_right
.assign_try_right_var:
    ; right must be the target variable and the operator commutative (add only)
    cmp qword [rbx+8], OP_ADD
    jne .assign_generic
    mov rdi, r14
    call get_expr_ptr_codegen
    cmp qword [rax], EXPR_VARIABLE
    jne .assign_generic
    mov rcx, [rax+8]
    cmp rcx, [r12+8]
    jne .assign_generic
    mov rdi, r13
.assign_fold_right:
    call try_const_expr
    test rax, rax
    jz .assign_generic
    mov rdi, [r12+8]
    mov rsi, [rbx+8]
    call emit_compound_assign_imm
    jmp .next

.assign_generic:
    mov rdi, [r12+16]
    call emit_expr
    mov rdi, [r12+8]
    call emit_store_symbol
    jmp .next

.print:
    mov r13, [r12+8]
    mov r14, [r12+16]
.print_loop:
    test r14, r14
    jz .print_done
    mov rdi, [current_print_items_ptr]
    mov rdi, [rdi + r13*8]
    call emit_print_item
    inc r13
    dec r14
    jmp .print_loop
.print_done:
    cmp qword [r12+24], 0
    jne .next
    call emit_print_newline
    jmp .next

.while_stmt:
    call loop_begin
    call get_current_offset
    mov r13, rax
    mov rdi, [r12+8]
    call emit_expr
    call emit_test_rax_rax
    call emit_jz_placeholder
    mov r14, rax
    mov rdi, [r12+16]
    cmp rdi, -1
    je .while_backedge
    call emit_statement_chain
.while_backedge:
    mov rdi, r13
    call loop_patch_continues
    call emit_jmp_placeholder
    mov rdi, rax
    mov rsi, r13
    call patch_rel32_at_offset
    call get_current_offset
    mov rsi, rax
    mov rdi, r14
    call patch_rel32_at_offset
    call get_current_offset
    mov rdi, rax
    call loop_end
    jmp .next

.if_stmt:
    ; Constant condition: emit only the branch that can run.
    mov rdi, [r12+8]
    call try_const_expr
    test rax, rax
    jz .if_dynamic
    cmp rdx, 0
    je .if_const_false
    mov rdi, [r12+16]
    cmp rdi, -1
    je .next
    call emit_statement_chain
    jmp .next
.if_const_false:
    mov rdi, [r12+24]
    cmp rdi, -1
    je .next
    call emit_statement_chain
    jmp .next

.if_dynamic:
    mov rdi, [r12+8]
    call emit_expr
    call emit_test_rax_rax
    call emit_jz_placeholder
    mov r13, rax

    mov rdi, [r12+16]
    cmp rdi, -1
    je .if_then_done
    call emit_statement_chain
.if_then_done:

    mov rax, [r12+24]
    cmp rax, -1
    je .if_no_else

    call emit_jmp_placeholder
    mov r14, rax
    call get_current_offset
    mov rsi, rax
    mov rdi, r13
    call patch_rel32_at_offset

    mov rdi, [r12+24]
    call emit_statement_chain
    call get_current_offset
    mov rsi, rax
    mov rdi, r14
    call patch_rel32_at_offset
    jmp .next

.if_no_else:
    call get_current_offset
    mov rsi, rax
    mov rdi, r13
    call patch_rel32_at_offset
    jmp .next

.next:
    pop r12
    mov rbx, [r12+32]
    jmp .loop

.success:
    mov rax, 1
    jmp .done

.done:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

append_rodata_to_code:
    push rsi
    push rcx
    lea rsi, [rodata_buffer]
    mov rcx, [rodata_buffer_ptr]
    sub rcx, rsi
    mov rdi, rsi
    mov rsi, rcx
    call write_template
    pop rcx
    pop rsi
    ret

align_code_buffer_8:
.loop:
    call get_current_offset
    and rax, 7
    jz .done
    xor eax, eax
    call write_byte
    jmp .loop
.done:
    ret


write_import_block:
    ; Import table built from the tables above, so adding an import is one table row.
    ;   [0..39]        real descriptor + null descriptor
    ;   [ilt_off]      ILT (IMPORT_COUNT entries + null)
    ;   [iat_off]      IAT (same shape)
    ;   [dll_off]      "kernel32.dll"
    ;   entries        hint(2) + name + NUL, padded to even
    push rbx
    push r12
    push r13
    push r14
    push r15

    call align_code_buffer_8
    call get_current_offset
    mov [generated_import_offset], rax
    mov r12, rax                         ; block offset in the code buffer
    mov rbx, r12
    add rbx, 0x1000                      ; RVA of the block

    ; ---- layout ----
    mov rax, IMPORT_COUNT
    inc rax
    shl rax, 3                           ; (N+1) * 8
    mov rcx, 40
    mov [import_ilt_off], rcx
    add rcx, rax
    mov [import_iat_off], rcx
    add rcx, rax                         ; rcx = dll name offset
    mov r14, rcx

    ; hint/name entries
    mov r15, rcx
    add r15, 14                          ; DLL name, terminator and alignment
    xor r13, r13
.entry_loop:
    cmp r13, IMPORT_COUNT
    jae .entries_done
    mov [import_entry_rvas + r13*8], r15
    lea rax, [import_name_lens]
    mov rax, [rax + r13*8]               ; name length
    add r15, rax
    add r15, 4                           ; hint + NUL + round up to even
    and r15, ~1                          ; keep entries even
    inc r13
    jmp .entry_loop
.entries_done:

    ; ---- descriptor ----
    mov rdi, rbx
    add rdi, [import_ilt_off]
    call write_dword
    xor rdi, rdi
    call write_dword                     ; TimeDateStamp
    xor rdi, rdi
    call write_dword                     ; ForwarderChain
    mov rdi, rbx
    add rdi, r14
    call write_dword                     ; Name
    mov rdi, rbx
    add rdi, [import_iat_off]
    call write_dword                     ; FirstThunk

    ; null descriptor
    mov rcx, 5
.null_desc:
    xor rdi, rdi
    call write_dword
    dec rcx
    jnz .null_desc

    ; ---- ILT ----
    xor r13, r13
.ilt_loop:
    cmp r13, IMPORT_COUNT
    jae .ilt_null
    mov rdi, rbx
    add rdi, [import_entry_rvas + r13*8]
    call write_qword
    inc r13
    jmp .ilt_loop
.ilt_null:
    xor rdi, rdi
    call write_qword

    ; ---- IAT ----
    xor r13, r13
.iat_loop:
    cmp r13, IMPORT_COUNT
    jae .iat_null
    mov rdi, rbx
    add rdi, [import_entry_rvas + r13*8]
    call write_qword
    inc r13
    jmp .iat_loop
.iat_null:
    xor rdi, rdi
    call write_qword

    ; ---- DLL name ----
    lea rdi, [kernel32_dll_name]
    mov rsi, 14
    call write_template

    ; ---- hint/name entries ----
    xor r13, r13
.name_loop:
    cmp r13, IMPORT_COUNT
    jae .names_done
    xor rdi, rdi
    call write_word                      ; hint
    lea rax, [import_name_ptrs]
    mov rdi, [rax + r13*8]
    lea rax, [import_name_lens]
    mov rsi, [rax + r13*8]
    inc rsi                              ; include the NUL
    call write_template
    call get_current_offset
    test rax, 1
    jz .name_even
    xor eax, eax
    call write_byte
.name_even:
    inc r13
    jmp .name_loop
.names_done:

    call get_current_offset
    mov [generated_import_size], rax
    sub qword [generated_import_size], r12

    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

patch_data_references:
    push rbx
    push r12
    push r13

    mov r12, [data_patch_count]
    xor rbx, rbx
.loop:
    cmp rbx, r12
    jge .done
    mov rax, [image_base]
    add rax, 0x1000
    add rax, [code_end_offset]
    add rax, [data_patch_off + rbx*8]
    mov rdi, [data_patch_pos + rbx*8]
    mov rsi, rax
    call patch_qword_at_offset
    inc rbx
    jmp .loop
.done:
    pop r13
    pop r12
    pop rbx
    ret

patch_import_references:
    push rbx
    push r12

    mov r12, [import_patch_count]
    xor rbx, rbx
.loop:
    cmp rbx, r12
    jge .done
    mov rdx, [import_patch_kind + rbx*8]   ; 1-based import kind
    dec rdx
    shl rdx, 3                             ; slot offset inside the IAT
    mov rax, [generated_import_offset]
    add rax, [import_iat_off]
    add rax, rdx
    add rax, [image_base]
    add rax, 0x1000
    mov rdi, [import_patch_pos + rbx*8]
    mov rsi, rax
    call patch_qword_at_offset
    inc rbx
    jmp .loop
.done:
    pop r12
    pop rbx
    ret

emit_program_prologue:
    call emit_push_rbp
    call emit_mov_rbp_rsp
    mov rdi, [frame_size_bytes]
    test rdi, rdi
    jz .done
    call emit_sub_rsp_imm32
.done:
    call emit_zero_locals
    ret

emit_program_epilogue:
    call emit_xor_ecx_ecx          ; exit code 0
    mov rdi, RT_EXIT
    call emit_call_runtime
    ret

generate_code:
    lea rax,[ns_marker]
    cmp rdi,rax
    jne .ordinary
    cmp byte [ns_has_input],0
    je .state
    mov rax,[unix_target]
    dec rax
    cmp rax,1
    ja .unsupported             ; input() needs a host-supplied word slice
.state:
    cmp qword [unix_target],0
    je generate_state_image
    cmp qword [unix_target],5
    je .unsupported
    jmp generate_unix_state
.unsupported:
    xor eax,eax
    xor edx,edx
    ret
.ordinary:
%ifdef VOID_UNIX_HOST
    cmp qword [unix_target],5
    je ux_checked_ir
%endif
    cmp qword [external_count],0
    je .init
    cmp qword [unix_target],2
    ja .unsupported
.init:
    mov qword [generated_zero_tail],0
    push rbx
    push r12
    push r13

    mov [current_program_ptr], rdi
    mov rax, [rdi+PROG_STATEMENTS]
    mov [current_stmt_array_ptr], rax
    mov rax, [rdi+PROG_EXPRS]
    mov [current_expr_array_ptr], rax
    mov rax, [rdi+PROG_PRINT_ITEMS]
    mov [current_print_items_ptr], rax
    mov rax, [rdi+PROG_SYMBOL_COUNT]
    mov [current_symbol_count], rax
    mov rax, [rdi+PROG_FUNCTION_COUNT]
    mov [current_function_count], rax
    mov rax, [rdi+PROG_FUNCTION_BODIES]
    mov [current_function_bodies_ptr], rax
    mov rax, [rdi+PROG_PARAM_STARTS]
    mov [current_param_starts_ptr], rax
    mov rax, [rdi+PROG_PARAM_COUNTS]
    mov [current_param_counts_ptr], rax
    mov rax, [rdi+PROG_PARAM_SLOTS]
    mov [current_param_slots_ptr], rax
    mov rax, [rdi+PROG_CALL_ARGS]
    mov [current_call_args_ptr], rax
    mov rax, [rdi+PROG_MAIN_FUNCTION]
    mov [current_main_function], rax
    mov rax, [rdi+PROG_SYMBOL_SCOPE]
    mov [current_symbol_scope_ptr], rax
    mov rax, [rdi+PROG_SYMBOL_DATA]
    mov [current_symbol_data_ptr], rax
    mov rax, [rdi+PROG_GLOBAL_DATA]
    mov [current_global_data_size], rax
    mov rax, [rdi+PROG_LOOP_INFO]
    mov [current_loop_info_ptr], rax
    mov rax, [rdi+PROG_SYMBOL_OWNER]
    mov [current_symbol_owner_ptr], rax
    mov rax, [rdi+PROG_SYMBOL_TYPE]
    mov [current_symbol_type_ptr], rax
    mov rax, [rdi+PROG_EXPR_TYPE]
    mov [current_expr_type_ptr], rax
    mov rax, [rdi+PROG_ARRAY_POOL]
    mov [current_array_pool_ptr], rax

    cmp qword [unix_target],0
    je .windows
    call generate_unix_module
    pop r13
    pop r12
    pop rbx
    ret
.windows:
    call init_codegen
    call t23_analyze_program
    call prepare_builtin_rodata
    ; Reserve the process-lifetime globals inside rodata: it is part of the same
    ; writable section as the code, and absolute references are patched exactly
    ; like string literals.
    call get_rodata_offset
    mov [global_area_off], rax
    mov rcx, [current_global_data_size]
    add [rodata_buffer_ptr], rcx

    ; bump-allocator state (one qword) followed by the heap itself
    call get_rodata_offset
    mov [heap_ptr_off], rax
    add qword [rodata_buffer_ptr], 8
    call get_rodata_offset
    mov [heap_area_off], rax
    add qword [rodata_buffer_ptr], HEAP_SIZE

    ; The reserved data area lives in .bss, which is not zero in the emitted image:
    ; zero the globals and the allocator's bump cell explicitly.
    lea rdi, [rodata_buffer]
    mov rcx, [global_area_off]
    add rdi, rcx
    mov rdx, [heap_area_off]
    sub rdx, rcx
    mov rcx, rdx
    xor eax, eax
    rep stosb
    call t23_reserve_rodata
    call compute_frame_size
    call emit_program_prologue
    call win_init_externals

    ; Top-level statements run as the entry body, walking the statement chain
    ; (function bodies are emitted separately, below).
    mov rdi, [current_program_ptr]
    mov rdi, [rdi+PROG_TOP_STATEMENT]
    cmp rdi, -1
    je .after_top_level
    call emit_statement_chain
    test rax, rax
    jz .error
.after_top_level:
    ; A function named "main" is the implicit entry point after top-level code.
    mov rdi, [current_main_function]
    cmp rdi, -1
    je .no_main
    call emit_call_function_patch
.no_main:

    call emit_program_epilogue
    call emit_all_functions
    call t23_emit_runtime_helpers
    call emit_runtime_support
    call get_current_offset
    mov [code_end_offset], rax
    call append_rodata_to_code
    call write_import_block
    call t23_finalize_arenas
    call patch_data_references
    call patch_import_references
    call patch_call_sites

    lea rax, [code_buffer]
    mov rdx, [code_buffer_ptr]
    sub rdx, rax
    pop r13
    pop r12
    pop rbx
    ret

.error:
    xor rax, rax
    xor rdx, rdx
    pop r13
    pop r12
    pop rbx
    ret


%include "compiler/state/native_codegen.inc"

%include "compiler/unix/module.inc"

%include "compiler/memo.inc"
%include "compiler/prefix.inc"
%include "compiler/affine.inc"
%include "compiler/groups.inc"
%include "compiler/quotient.inc"
%include "compiler/recurrence.inc"
%include "compiler/tier23.inc"

%include "compiler/win_extern.inc"
