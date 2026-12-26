; Void Language Parser (x64 Assembly)
; Builds a minimal executable program representation for void_run.

%include "compiler/common/memory.asm"
%include "compiler/common/strings.asm"
%include "compiler/common/fileio.asm"

BITS 64
DEFAULT REL

global parse, allow_infer
global execute_program
global function_external, external_count
global statement_count
global function_name_storage, expr_count
global function_return_type, struct_field_start, struct_field_count, struct_field_types

section .data
    ; Token types
    TOKEN_EOF equ 0
    TOKEN_IDENT equ 1
    TOKEN_NUMBER equ 2
    TOKEN_STRING equ 3
    TOKEN_PLUS equ 4
    TOKEN_MINUS equ 5
    TOKEN_MUL equ 6
    TOKEN_DIV equ 7
    TOKEN_PERCENT equ 42
    TOKEN_AND equ 48
    TOKEN_OR equ 49
    TOKEN_NOT equ 50
    TOKEN_BIT_AND equ 55
    TOKEN_BIT_OR equ 56
    TOKEN_BIT_XOR equ 57
    TOKEN_SHL equ 58
    TOKEN_SHR equ 59
    TOKEN_BIT_NOT equ 60
    TOKEN_PLUS_ASSIGN equ 51
    TOKEN_MINUS_ASSIGN equ 52
    TOKEN_MUL_ASSIGN equ 53
    TOKEN_DIV_ASSIGN equ 54
    TOKEN_ASSIGN equ 8
    TOKEN_EQ equ 9
    TOKEN_NE equ 10
    TOKEN_LT equ 11
    TOKEN_LE equ 12
    TOKEN_GT equ 13
    TOKEN_GE equ 14
    TOKEN_LPAREN equ 15
    TOKEN_RPAREN equ 16
    TOKEN_LBRACE equ 17
    TOKEN_RBRACE equ 18
    TOKEN_LBRACKET equ 19
    TOKEN_RBRACKET equ 20
    TOKEN_COMMA equ 21
    TOKEN_COLON equ 22
    TOKEN_DOT equ 23
    TOKEN_ARROW equ 24
    TOKEN_IF equ 25
    TOKEN_ELSE equ 26
    TOKEN_WHILE equ 27
    TOKEN_FOR equ 28
    TOKEN_IN equ 29
    TOKEN_RETURN equ 30
    TOKEN_TRUE equ 31
    TOKEN_FALSE equ 32
    TOKEN_NULL equ 33
    TOKEN_FN equ 34
    TOKEN_PRINT equ 35
    TOKEN_LET equ 36
    TOKEN_IMPORT equ 37
    TOKEN_MAIN equ 38
    TOKEN_BREAK equ 39
    TOKEN_CONTINUE equ 40
    TOKEN_LOOP equ 41
    TOKEN_QUESTION equ 43
    TOKEN_MATCH equ 44
    TOKEN_STRUCT equ 62
    TOKEN_ENUM equ 63
    TOKEN_WRITE equ 64
    TOKEN_AS equ 65
    TOKEN_IMPL equ 66
    TOKEN_TYPE equ 67
    TOKEN_CONST equ 68
    TOKEN_PUB equ 69
    TOKEN_MOD_ENTER equ 70
    TOKEN_MOD_EXIT equ 71
    TOKEN_CIRCULAR_IMPORT equ 72
    TOKEN_DEFER equ 73
    TOKEN_UNSAFE equ 74
    TOKEN_ELIF equ 75
    TOKEN_JSON equ 76
    TOKEN_COMPONENT equ 77
    TOKEN_MOUNT equ 78
    TOKEN_SEMICOLON equ 79
    TOKEN_USHR equ 80
    TOKEN_PIPE equ 81
    TOKEN_MOD_ASSIGN equ 82
    TOKEN_AND_ASSIGN equ 83
    TOKEN_OR_ASSIGN equ 84
    TOKEN_XOR_ASSIGN equ 85
    TOKEN_SHL_ASSIGN equ 86
    TOKEN_SHR_ASSIGN equ 87
    TOKEN_PLUS_PLUS equ 88
    TOKEN_MINUS_MINUS equ 89
    TOKEN_INTERPOLATE equ 90
    TOKEN_ASYNC equ 91
    TOKEN_AWAIT equ 92
    TOKEN_TRAIT equ 93
    TOKEN_UNION equ 94
    TOKEN_EXTERN equ 61

    ; Legacy print-only representation kinds.
    PRINT_KIND_INT equ 1
    PRINT_KIND_STRING equ 2

    ; Expression kinds
    EXPR_NUMBER equ 1
    EXPR_STRING equ 2
    EXPR_VARIABLE equ 3
    EXPR_BINARY equ 4
    EXPR_CALL equ 5
    EXPR_ARRAY equ 6
    EXPR_INDEX equ 7
    EXPR_LEN equ 8
    EXPR_READ_FILE equ 9
    EXPR_ARGC equ 10
    EXPR_ARGV equ 11
    EXPR_TO_FLOAT equ 12
    EXPR_TO_INT equ 13
    EXPR_SQRT equ 14
    EXPR_ABS equ 15
    EXPR_OK equ 16
    EXPR_ERR equ 17
    EXPR_IS_OK equ 18
    EXPR_ERR_CODE equ 19
    EXPR_TRY equ 20
    EXPR_MAP_NEW equ 21
    EXPR_MAP_HAS equ 22
    EXPR_READ_LINE equ 23
    EXPR_TUPLE equ 24
    EXPR_VEC_NEW equ 25
    EXPR_VEC_PUSH equ 26
    EXPR_VEC_POP equ 27
    EXPR_SLICE equ 28
    EXPR_CHAR_AT equ 29
    EXPR_INT_TO_STR equ 30
    EXPR_STR_FIND equ 31
    EXPR_FN_REF equ 32
    EXPR_CLOSURE equ 33
    EXPR_INDIRECT_CALL equ 34
    EXPR_SMAP_NEW equ 35
    EXPR_MEM_READ equ 36
    EXPR_ADDR_OF equ 37
    EXPR_DEREF equ 38
    EXPR_TERNARY equ 39
    EXPR_DLL_LOAD equ 40
    EXPR_DLL_CALL equ 41
    EXPR_FREE equ 42
    EXPR_ARGS equ 43
    EXPR_COPY equ 44
    EXPR_WIDTH equ 45
    EXPR_UNSIGNED equ 46
    EXPR_ERROR_STATUS equ 47

    ; Statement kinds
    STMT_ASSIGN equ 1
    STMT_PRINT equ 2
    STMT_WHILE equ 3
    STMT_IF equ 4
    STMT_CALL equ 5
    STMT_RETURN equ 6
    STMT_FOR equ 7
    STMT_BREAK equ 8
    STMT_CONTINUE equ 9
    STMT_INDEX_ASSIGN equ 10
    STMT_WRITE_FILE equ 11
    STMT_EXPR equ 12
    STMT_LOAD_ENV equ 13
    STMT_MEM_WRITE equ 14
    STMT_DEREF_ASSIGN equ 15
    STMT_WRITE_BYTES equ 16

    ; Binary operators
    OP_ADD equ 1
    OP_SUB equ 2
    OP_MUL equ 3
    OP_DIV equ 4
    OP_EQ equ 5
    OP_NE equ 6
    OP_LT equ 7
    OP_LE equ 8
    OP_GT equ 9
    OP_GE equ 10
    OP_MOD equ 11
    OP_BIT_AND equ 12
    OP_BIT_OR equ 13
    OP_BIT_XOR equ 14
    OP_SHL equ 15
    OP_SHR equ 16
    OP_LOGAND equ 17
    OP_LOGOR equ 18
    OP_USHR equ 19

    ; Minimal static types. Void 1.0 currently has integers and string literals;
    ; string *values* (variables, concatenation) are not implemented yet.
    TYPE_UNKNOWN equ 0
    TYPE_INT equ 1
    TYPE_STRING equ 2
    TYPE_INT_ARRAY equ 3
    TYPE_FLOAT equ 4
    TYPE_RESULT equ 5
    TYPE_MAP equ 6
    TYPE_TUPLE equ 7
    TYPE_VEC equ 8
    TYPE_STRUCT equ 9
    TYPE_ENUM equ 10
    TYPE_FN equ 11
    TYPE_SMAP equ 12
    TYPE_DLL equ 13
    TYPE_STR_ARRAY equ 14
    TYPE_MAP_STR equ 15           ; int -> string
    TYPE_SMAP_STR equ 16          ; string -> string
    ; VIR scalar ids. i64 is the default int. Keep signed and unsigned
    ; subranges contiguous for boundary conversion and sizeof.
    TYPE_I8 equ 20
    TYPE_I16 equ 21
    TYPE_I32 equ 22
    TYPE_U8 equ 23
    TYPE_U16 equ 24
    TYPE_U32 equ 25
    TYPE_U64 equ 26
    TYPE_CHAR equ 27
    TYPE_STRUCT_BASE equ 100
    TYPE_ENUM_BASE equ 200
    TYPE_STRUCT_ARRAY_BASE equ 300

    ; Diagnostic codes reported through get_parse_error_message.
    ERR_NONE equ 0
    ERR_SYNTAX equ 1
    ERR_STRING_IN_ARITH equ 2
    ERR_ARITY equ 3
    ERR_TYPE_CONFLICT equ 4
    ERR_STRING_VAR_PRINT equ 5
    ERR_NON_INT_CONDITION equ 6
    ERR_STRING_RETURN equ 7
    ERR_ARRAY_TYPE equ 8
    ERR_DIV_ZERO equ 9
    ERR_TRY_RESULT equ 10
    ERR_RETURN_TYPE equ 11
    ERR_ARG_TYPE equ 12
    ERR_UNKNOWN_TYPE equ 13
    ERR_PRIVATE_ACCESS equ 14
    ERR_CIRCULAR_IMPORT equ 15
    ERR_CONST_REASSIGN equ 16
    ERR_NON_EXHAUSTIVE equ 17
    ERR_WRITE_ARITY equ 18
    ERR_ANNOTATION equ 19
    ERR_RESERVED equ 20
    ERR_IMMUTABLE equ 21
    ERR_RETURN_ANNOTATION equ 22
    ERR_TRAIT equ 23
    ERR_TRAIT_BOUND equ 24
    ERR_UNDEF_VAR equ 25
    ERR_UNDEF_FN equ 26
    ERR_UNKNOWN_FIELD equ 27
    ERR_MESSAGE_COUNT equ 28
    allow_infer db 0
    legacy_depth dq 0

    ; Parser state
    source_ptr dq 0
    source_base dq 0
    parse_error_pos dq 0
    source_size dq 0
    current_token db 0
    is_char_literal db 0
    token_value dq 0
    token_string dq 0
    token_number dq 0
    token_number_decimals dq 0
    token_is_float dq 0
    parse_error_flag dq 0
    parse_error_fmt_buf times 256 db 0

    ; Program representation
    ; [0]  = legacy print count (used by current build/codegen path)
    ; [8]  = legacy print kinds pointer
    ; [16] = legacy print values pointer
    ; [24] = shared string storage pointer
    ; [32] = top-level first statement index (-1 if none)
    ; [40] = statement array pointer
    ; [48] = expression array pointer
    ; [56] = print item array pointer
    ; [64] = variable value array pointer
    ; [72] = variable count
    ; [80] = function count
    ; [88] = function body index array pointer (per function, -1 if none)
    ; [96] = function parameter start array pointer (into param slot pool)
    ; [104]= function parameter count array pointer
    ; [112]= function parameter slot pool pointer (symbol slot per param)
    ; [120]= call argument pool pointer (expression index per argument)
    ; [128]= call argument pool count
    ; [136]= index of function named "main" (-1 if none)
    checked_program_print_count dq 0
    checked_program_kinds_ptr dq checked_program_kinds
    checked_program_values_ptr dq checked_program_values
    checked_program_strings_ptr dq checked_program_string_storage
    checked_program_top_statement dq -1
    checked_program_statements_ptr dq checked_program_statements
    checked_program_exprs_ptr dq checked_program_expr_nodes
    checked_program_print_items_ptr dq checked_program_print_items
    checked_program_symbol_values_ptr dq symbol_runtime_values
    checked_program_symbol_count dq 0
    checked_program_function_count dq 0
    checked_program_function_bodies_ptr dq function_body_indices
    checked_program_function_param_starts_ptr dq function_param_starts
    checked_program_function_param_counts_ptr dq function_param_counts
    checked_program_function_param_slots_ptr dq function_param_slot_pool
    checked_program_call_args_ptr dq call_arg_pool
    checked_program_call_arg_count dq 0
    checked_program_main_function dq -1
    ; [144]= per-symbol scope flags pointer (1 = global storage)
    ; [152]= per-symbol global data offsets pointer
    ; [160]= global data area size in bytes
    checked_program_symbol_scope_ptr dq symbol_is_global
    checked_program_symbol_data_ptr dq symbol_data_offset
    checked_program_global_data_size dq 0
    ; [168]= loop info pool pointer, [176]= loop info entry count
    checked_program_loop_info_ptr dq loop_info_pool
    checked_program_loop_info_count dq 0
    ; [184]= per-symbol owner table (0 = global scope, otherwise function index + 1)
    checked_program_symbol_owner_ptr dq symbol_owner
    ; [192]= per-symbol static type (0 unknown, 1 int, 2 string)
    checked_program_symbol_type_ptr dq symbol_type
    ; [200]= per-expression type table (0 unknown, 1 int, 2 string)
    checked_program_expr_type_ptr dq expr_type
    ; [208]= array element pool pointer, [216]= pool count
    checked_program_array_pool_ptr dq array_item_pool
    checked_program_array_pool_count dq 0

    error_message_syntax db "syntax error", 10, 0
    error_message_string_arith db "string value used in arithmetic", 10, 0
    error_message_arity db "wrong number of arguments in call", 10, 0
    error_message_conflict db "conflicting types for a variable", 10, 0
    error_message_string_print db "printing a string variable is not supported yet", 10, 0
    error_message_condition db "condition must be an integer", 10, 0
    error_message_return db "string return values are not supported yet", 10, 0
    ; Indexed by ERR_* code: 0/1 = generic syntax, then the specific diagnostics.
    error_message_array db "arrays hold integers only; index must be an integer", 10, 0
    error_message_divzero db "division by zero is not a valid constant expression", 10, 0
    error_message_try db "the ? operator needs a Result value (use ok(...) or err(...))", 10, 0
    error_message_return_type db "return type does not match function annotation", 10, 0
    error_message_arg_type db "argument type does not match parameter annotation", 10, 0
    error_message_unknown_type db "unknown type name in annotation", 10, 0
    error_message_private_access db "cannot access private item from another module", 10, 0
    error_message_circular_import db "circular import detected", 10, 0
    error_message_const_reassign db "cannot reassign constant", 10, 0
    error_message_non_exhaustive db "non-exhaustive match on enum", 10, 0
    error_message_write_arity db "write takes one argument; use write_file(path, content) for files",10,0
    error_annotation db "variable declaration requires a type annotation",10,0
    error_reserved db "reserved name cannot be used for a variable",10,0
    error_immutable db "immutable array: use list() for mutable elements",10,0
    error_return_annotation db "value-returning function requires -> Type",10,0
    error_trait_missing db "impl is missing a method required by the trait",10,0
    error_trait_bound db "generic parameter does not satisfy its trait bound",10,0
    error_undef_var db "undefined variable",10,0
    error_undef_fn db "undefined function",10,0
    error_unknown_field db "unknown struct field or method",10,0
    dbg_trait_check db "TRCHK",10,0
    dbg_trait_seen db "TRSEEN",10,0
    error_message_table dq error_message_syntax, error_message_syntax, error_message_string_arith, error_message_arity, error_message_conflict, error_message_string_print, error_message_condition, error_message_return, error_message_array, error_message_divzero, error_message_try, error_message_return_type, error_message_arg_type, error_message_unknown_type, error_message_private_access, error_message_circular_import, error_message_const_reassign, error_message_non_exhaustive, error_message_write_arity, error_annotation, error_reserved, error_immutable, error_return_annotation, error_trait_missing, error_trait_bound, error_undef_var, error_undef_fn, error_unknown_field

    ; Type annotation names
    typename_int db "int", 0
    integer_sizes db 1,2,4,1,2,4,8,1
    integer_names:
    db "i8",0,TYPE_I8
    db "int8",0,TYPE_I8
    db "i16",0,TYPE_I16
    db "int16",0,TYPE_I16
    db "i32",0,TYPE_I32
    db "int32",0,TYPE_I32
    db "u8",0,TYPE_U8
    db "uint8",0,TYPE_U8
    db "u16",0,TYPE_U16
    db "uint16",0,TYPE_U16
    db "u32",0,TYPE_U32
    db "uint32",0,TYPE_U32
    db "u64",0,TYPE_U64
    db "uint64",0,TYPE_U64
    db "i64",0,TYPE_INT
    db "int64",0,TYPE_INT
    db 0
    typename_bool db "bool", 0
    typename_char db "char", 0
    typename_string db "string", 0
    typename_str db "str", 0
    typename_float db "float", 0
    typename_f64 db "f64", 0
    typename_f32 db "f32", 0
    typename_result db "Result", 0
    typename_map db "map", 0
    typename_tuple db "tuple", 0
    typename_vec db "vec", 0
    typename_list db "list",0
    typename_void db "void", 0

    ; Keyword table
    keyword_if db "if", 0
    keyword_else db "else", 0
    keyword_while db "while", 0
    keyword_for db "for", 0
    keyword_in db "in", 0
    keyword_fn db "fn", 0
    keyword_let db "let", 0
    keyword_print db "print", 0
    keyword_return db "return", 0
    keyword_true db "true", 0
    keyword_false db "false", 0
    keyword_null db "null", 0
    keyword_import db "import", 0
    keyword_extern db "extern",0
    keyword_main db "main", 0
    builtin_len_name db "len", 0
    builtin_read_file_name db "read_file", 0
    builtin_write_file_name db "write_file", 0
    builtin_write_bytes_name db "write_bytes", 0
    builtin_args_name db "args",0
    builtin_copy_name db "copy",0
    builtin_argc_name db "argc", 0
    builtin_argv_name db "argv", 0
    builtin_to_float_name db "to_float", 0
    builtin_to_int_name db "to_int", 0
    builtin_sqrt_name db "sqrt", 0
    builtin_abs_name db "abs", 0
    builtin_ok_name db "ok", 0
    builtin_err_name db "err", 0
    builtin_is_ok_name db "is_ok", 0
    builtin_err_code_name db "err_code", 0
    builtin_map_name db "map", 0
    builtin_has_name db "has", 0
    builtin_read_line_name db "read_line", 0
    builtin_vec_name db "vec", 0
    builtin_push_name db "push", 0
    builtin_pop_name db "pop", 0
    builtin_free_name db "free", 0
    builtin_char_at_name db "char_at", 0
    builtin_int_to_str_name db "int_to_str", 0
    builtin_str_find_name db "str_find", 0
    keyword_break db "break", 0
    keyword_continue db "continue", 0
    keyword_loop db "loop", 0
    keyword_match db "match", 0
    keyword_struct db "struct", 0
    keyword_union db "union", 0
    keyword_enum db "enum", 0
    keyword_write db "write", 0
    keyword_as db "as", 0
    keyword_as_local db "as", 0
    keyword_impl db "impl", 0
    keyword_type db "type", 0
    keyword_const db "const", 0
    keyword_pub db "pub", 0
    keyword_self db "self", 0
    keyword_mod_enter db "__mod_enter", 0
    keyword_mod_exit db "__mod_exit", 0
    keyword_circular_import db "__circular_import", 0
    keyword_and db "and", 0
    keyword_or db "or", 0
    keyword_not db "not", 0
    keyword_defer db "defer", 0
    keyword_unsafe db "unsafe", 0
    keyword_elif db "elif", 0
    builtin_sizeof_name db "sizeof", 0
    builtin_alignof_name db "alignof", 0
    builtin_mem_name db "mem", 0
    builtin_read_name db "read", 0
    builtin_write_name db "write", 0
    builtin_va_count_name db "va_count", 0
    builtin_va_arg_name db "va_arg", 0
    va_sym_name db "__va", 0
    builtin_dll_name db "DLL", 0
    builtin_load_name db "load", 0
    keyword_json db "json", 0
    op_method_add db "add", 0
    op_method_sub db "sub", 0
    op_method_mul db "mul", 0
    op_method_div db "div", 0
    op_method_eq db "eq", 0
    keyword_component db "component", 0
    keyword_mount db "mount", 0
    keyword_async db "async", 0
    keyword_await db "await", 0
    keyword_trait db "trait", 0
    name_thread_start db "thread_start", 0
    name_thread_finish db "thread_finish", 0
    kw_comp_state db "state", 0
    kw_comp_props db "props", 0
    kw_comp_template db "template", 0
    json_lbrace db "{", 0
    json_rbrace db "}", 0
    json_comma db ",", 0
    json_quote db '"', 0
    json_colon db '":', 0
    comp_html_prefix db '<div id="', 0
    comp_html_mid db '" data-component="', 0
    comp_html_end db '">', 0
    comp_html_close db '</div>', 0

section .bss
    number_base resq 1
    token_after_newline resq 1
    tern_cond_idx resq 1
    tern_then_idx resq 1
    tern_else_idx resq 1
    token_text resb 4096
    stmt_ident resb 256

    symbol_count resq 1
    symbol_runtime_values resq 2048
    symbol_name_storage resb 65536
    function_count resq 1
    current_function_index resq 1
    declaring_function_index resq 1
    function_name_storage resb 32768
    external_count resq 1
    function_external resb 512
global foreign_types
    foreign_types resb 512*12
    function_body_indices resq 512
    function_param_starts resq 512
    function_param_counts resq 512
    function_param_slot_pool resq 2048
    function_param_pool_count resq 1
    function_return_flag resq 1
    function_return_value resq 1
    function_return_type resq 2048
    function_return_annotated resb 2048

    ; Call argument plumbing.
    ; call_arg_pool is the persistent table stored in the program header; arguments
    ; are collected on a scratch stack first so that nested calls cannot interleave
    ; their argument ranges.
    call_arg_pool resq 32768
    call_arg_count resq 1
    await_finish_fn resq 1
    trait_count resq 1
    trait_names resb 32 * 64
    trait_method_count resq 32
    trait_method_names resb 32 * 16 * 64
    trait_pair_count resq 1
    trait_pairs resq 64
    impl_type_name resb 64
    impl_trait_idx resq 1

    call_arg_stack resq 1024
    call_arg_sp resq 1

    ; `for` needs (start, end) expression pairs that do not fit in the 5-qword
    ; statement record, so they live in a side pool.
    array_item_pool resq 8192
    array_item_count resq 1
    loop_info_pool resq 2048
    loop_info_count resq 1
    parser_loop_depth resq 1
    loop_synthetic_name resb 32
    match_pats resq 32
    match_bodies resq 32
    match_count resq 1
    match_pat_names resb 32

    ; Struct and Enum tables
    enum_count resq 1
    enum_names resb 64 * 64
    enum_var_count resq 1
    enum_var_owner resq 512
    enum_var_names resb 512 * 64
    enum_var_values resq 512
    enum_has_payload resb 64
    enum_var_pcount resq 512
    enum_var_ptypes resq 512 * 4
    match_target_mode resq 1
    match_target_sym resq 1
    match_result resq 1
    match_result_seen resq 1
    match_is_payload resq 1
    match_enum_idx resq 1
    match_has_wild resq 1
    match_covered resb 512

    struct_count resq 1
    struct_names resb 64 * 64
    struct_field_start resq 64
    struct_is_union resb 64
    pending_is_union resb 1
    struct_field_count resq 64
    struct_total_fields resq 1
    struct_field_names resb 512 * 64
    struct_field_types resq 512
    struct_lit_vals resq 64
    field_ident resb 256
    for_val_sym resq 1
    for_iter_count resq 1

    ; P0-3 / P0-4 tables: type aliases, consts, visibility, impl blocks
    type_alias_count resq 1
    type_alias_names resb 64 * 64
    type_alias_types resq 64
    symbol_is_const resb 2048
    function_is_pub resb 512
    function_module_id resq 512
    current_module_id resq 1
    next_module_id resq 1
    module_id_stack resq 32
    module_id_sp resq 1
    pending_is_pub resq 1
    current_impl_struct resq 1
    method_mangle_buf resb 128

    ; P0-2 closure tables
    closure_count resq 1
    closure_active resq 1
    closure_outer_fn resq 1
    closure_env_sym resq 1
    closure_cap_count resq 1
    closure_cap_syms resq 32
    closure_name_buf resb 32

    ; P0-1 Generics (monomorphization) tables
    active_tparam_count resq 1
    active_tparam_names resb 8 * 32
    active_tparam_types resq 8
    gfn_count resq 1
    gfn_names resb 32 * 64
    gfn_tparam_count resq 32
    gfn_tparam_names resb 32 * 4 * 32
    gfn_body_ptr resq 32
    gfn_body_end resq 32
    gfn_param_tidx resq 32 * 8
    gfn_tparam_trait resb 32 * 4
    gstruct_count resq 1
    gstruct_names resb 32 * 64
    gstruct_tparam_count resq 32
    gstruct_tparam_names resb 32 * 4 * 32
    gstruct_body_ptr resq 32
    gstruct_body_end resq 32
    mono_saved_ptr resq 1
    mono_saved_end resq 1
    mono_saved_tok resq 1
    mono_saved_num resq 1
    mono_saved_dec resq 1
    mono_saved_flt resq 1
    mono_saved_ttext resb 256
    mono_saved_sident resb 256
    mono_mangle_buf resb 128
    mono_arg_types resq 8
    mono_explicit_count resq 1

    ; P1 Batch A: labeled loops & defer
    loop_labels resb 32 * 32
    pending_loop_label resb 32
    defer_count resq 1
    defer_stmts resq 32
    defer_ret_count resq 1

    ; P1 Batch B: default/named params, varargs, match enhancements
    function_param_names resb 2048 * 32
    function_param_defaults resq 2048
    function_is_varargs resb 512
    match_arm_kind resq 32
    match_arm_aux resq 32
    match_arm_preludes resq 32

    ; Native anonymous object & component tables
    anon_struct_count resq 1
    comp_count resq 1
    comp_names resb 32 * 64
    comp_tpl_exprs resq 32
    comp_tpl_buf resb 2048
    json_key_buf resb 128

    ; Symbol storage class: top-level names live in a static data area (visible to
    ; every function), names declared inside a function live in that call's frame.
    symbol_is_global resq 2048
    symbol_owner resq 2048        ; 0 = global scope, otherwise function index + 1
    symbol_data_offset resq 2048
    global_data_size resq 1
    in_function_scope resq 1
    symbol_type resq 2048
    symbol_annotated resb 2048
    symbol_extent resq 2048
    vec_item_type resq 2048
    annotation_extent resq 1
    in_array_type resq 1
    expr_type resq 65536

    checked_program_kinds resq 1024
    checked_program_values resq 1024
    checked_program_string_storage resb 65536
    string_storage_offset resq 1

    statement_count resq 1
    expr_count resq 1
    print_item_count resq 1

    ; Statement layout (40 bytes / 5 qwords)
    ; [0] kind
    ; [8] a
    ; [16] b
    ; [24] c
    ; [32] next
    checked_program_statements resq 65536 * 5

    ; Expression layout (32 bytes / 4 qwords)
    ; [0] kind
    ; [8] value/op
    ; [16] left/index
    ; [24] right
    checked_program_expr_nodes resq 65536 * 4

    checked_program_print_items resq 65536
    runtime_print_line resb 512
    runtime_number_buffer resb 32

section .text

; ==================== Lexer ====================

init_lexer:
    mov qword [legacy_depth],0
    mov [source_base], rdi
    mov [source_ptr], rdi
    mov qword [parse_error_pos], 0
    lea rax, [rdi+rsi]
    mov [source_size], rax
    mov byte [current_token], TOKEN_EOF
    ret

next_char:
    mov rsi, [source_ptr]
    cmp rsi, [source_size]
    jge .eof
    mov al, [rsi]
    inc rsi
    mov [source_ptr], rsi
    ret
.eof:
    mov al, 0
    ret

peek_char:
    mov rsi, [source_ptr]
    cmp rsi, [source_size]
    jge .eof
    mov al, [rsi]
    ret
.eof:
    mov al, 0
    ret

skip_whitespace:
    mov qword [token_after_newline], 0
.loop:
    call peek_char
    cmp al, ' '
    je .skip_one
    cmp al, 9
    je .skip_one
    cmp al, 10
    je .skip_newline
    cmp al, 13
    je .skip_newline
    cmp al, ';'
    je .single_line_semicolon
    cmp al, '#'
    je .single_line_hash
    cmp al, '/'
    je .check_comment
    ret

.skip_newline:
    mov qword [token_after_newline], 1
.skip_one:
    call next_char
    jmp .loop

.check_comment:
    call next_char
    call peek_char
    cmp al, '/'
    je .single_line
    cmp al, '*'
    je .multi_line
    dec qword [source_ptr]
    ret

.single_line_semicolon:
    cmp qword [in_array_type],0
    jne .preserve_separator
    call next_char
    jmp .single_loop

.preserve_separator:
    ret
.single_line_hash:
    call next_char
    jmp .single_loop

.single_line:
    call next_char
    ; Legacy sources can be concatenated by either project loader. Nest
    ; compatibility regions so imports cannot switch the caller's mode.
    mov rsi,[source_ptr]
    lea rax,[rsi+8]
    cmp rax,[source_size]
    ja .single_loop
    cmp dword [rsi],' @vo'
    jne .end_legacy
    cmp dword [rsi+4],'id03'
    jne .single_loop
    inc qword [legacy_depth]
    jmp .single_loop
.end_legacy:
    cmp dword [rsi],' @en'
    jne .single_loop
    cmp word [rsi+4],'d0'
    jne .single_loop
    cmp byte [rsi+6],'3'
    jne .single_loop
    cmp qword [legacy_depth],0
    je .single_loop
    dec qword [legacy_depth]
.single_loop:
    call next_char
    cmp al, 0
    je .done
    cmp al, 10
    jne .single_loop
    jmp .loop

.multi_line:
    call next_char
.multi_loop:
    call next_char
    cmp al, 0
    je .done
    cmp al, '*'
    jne .multi_loop
    call peek_char
    cmp al, '/'
    jne .multi_loop
    call next_char
    jmp .loop

.done:
    ret

read_ident:
    lea rdi, [token_text]
    mov byte [rdi], 0
.read_loop:
    call peek_char
    cmp al, '_'
    je .valid_char
    cmp al, 'a'
    jb .check_upper
    cmp al, 'z'
    jbe .valid_char
.check_upper:
    cmp al, 'A'
    jb .check_digit
    cmp al, 'Z'
    jbe .valid_char
.check_digit:
    cmp al, '0'
    jb .check_underscore
    cmp al, '9'
    jbe .valid_char
.check_underscore:
    cmp al, '_'
    jne .done
.valid_char:
    call next_char
    mov [rdi], al
    inc rdi
    jmp .read_loop
.done:
    mov byte [rdi], 0
    ret

read_number:
    push rbx
    mov qword [token_number], 0
    mov qword [token_number_decimals], 0
    mov qword [token_is_float], 0
.read_loop:
    call peek_char
    cmp al, '0'
    jb .done
    cmp al, '9'
    ja .done
    call next_char
    sub al, '0'
    mov rbx, [token_number]
    imul rbx, 10
    movzx rax, al
    add rbx, rax
    mov [token_number], rbx
    jmp .read_loop
.done:
    ; fractional part: 3.14 is stored as mantissa 314 with 2 decimals, so codegen
    ; can build the double as mantissa / 10^decimals without float parsing here.
    call peek_char
    cmp al, '.'
    jne .tail
    ; "0..5" is a range, not a float: a second dot means the lexer must stop here
    mov rsi, [source_ptr]
    inc rsi
    cmp rsi, [source_size]
    jge .tail
    mov al, [rsi]
    cmp al, '.'
    je .tail
    cmp al, '0'
    jb .tail
    cmp al, '9'
    ja .tail
    mov qword [token_is_float], 1
    call next_char
.frac_loop:
    call peek_char
    cmp al, '0'
    jb .tail
    cmp al, '9'
    ja .tail
    call next_char
    sub al, '0'
    mov rbx, [token_number]
    imul rbx, 10
    movzx rax, al
    add rbx, rax
    mov [token_number], rbx
    inc qword [token_number_decimals]
    jmp .frac_loop
.tail:
    pop rbx
    ret

read_string:
    lea rdi, [token_text]
    mov byte [rdi], 0
    call next_char                        ; skip first '"'
    ; Check for triple-quoted multiline string """..."""
    mov rsi, [source_ptr]
    lea rcx, [rsi + 2]
    cmp rcx, [source_size]
    ja .read_loop
    cmp byte [rsi], '"'
    jne .read_loop
    cmp byte [rsi+1], '"'
    jne .read_loop
    add qword [source_ptr], 2
.read_triple_loop:
    mov rsi, [source_ptr]
    cmp rsi, [source_size]
    jae .unterminated
    lea rcx, [rsi + 3]
    cmp rcx, [source_size]
    ja .triple_char
    cmp byte [rsi], '"'
    jne .triple_char
    cmp byte [rsi+1], '"'
    jne .triple_char
    cmp byte [rsi+2], '"'
    jne .triple_char
    add qword [source_ptr], 3
    jmp .done
.triple_char:
    call next_char
    lea rdx,[token_text+4095]
    cmp rdi,rdx
    jae .unterminated
    mov [rdi], al
    inc rdi
    jmp .read_triple_loop
.read_loop:
    call next_char
    cmp al, 0
    je .unterminated
    cmp al, '"'
    je .done
    cmp al, 92
    je .escape
    cmp al,'$'
    jne .plain
    mov rcx,[source_ptr]
    cmp rcx,[source_size]
    jae .unterminated
    cmp byte [rcx],'{'
    jne .plain
    inc qword [source_ptr]
    mov byte [current_token],TOKEN_INTERPOLATE
    jmp .done
.plain:
    lea rdx,[token_text+4095]
    cmp rdi,rdx
    jae .unterminated
    mov [rdi], al
    inc rdi
    jmp .read_loop
.escape:
    call next_char
    cmp al, 'n'
    je .newline
    cmp al, 't'
    je .tab
    cmp al, 'r'
    je .carriage_return
    cmp al, 92
    je .backslash
    cmp al, '"'
    je .quote
    jmp .store_escape
.newline:
    mov al, 10
    jmp .store_escape
.tab:
    mov al, 9
    jmp .store_escape
.carriage_return:
    mov al, 13
    jmp .store_escape
.backslash:
    mov al, 92
    jmp .store_escape
.quote:
    mov al, '"'
.store_escape:
    lea rdx,[token_text+4095]
    cmp rdi,rdx
    jae .unterminated
    mov [rdi], al
    inc rdi
    jmp .read_loop
.unterminated:
    call parser_fail
.done:
    mov byte [rdi], 0
    ret

next_token:
    mov byte [is_char_literal],0
    call skip_whitespace
    call peek_char
    cmp al, 0
    je .token_eof

    cmp al, '_'
    je .ident
    cmp al, 'a'
    jb .check_upper
    cmp al, 'z'
    jbe .ident
.check_upper:
    cmp al, 'A'
    jb .check_digit
    cmp al, 'Z'
    jbe .ident
.check_digit:
    cmp al, '0'
    jb .check_symbols
    cmp al, '9'
    jbe .number
.check_symbols:
    cmp al, '+'
    je .token_plus
    cmp al, '-'
    je .token_minus
    cmp al, '*'
    je .token_mul
    cmp al, '%'
    je .token_percent
    cmp al, '/'
    je .token_div
    cmp al, '='
    je .token_assign_or_eq
    cmp al, '~'
    je .token_tilde
    cmp al, '^'
    je .token_caret
    cmp al, '&'
    je .token_amp
    cmp al, '|'
    je .token_pipe
    cmp al, '!'
    je .token_not_or_ne
    cmp al, '<'
    je .token_lt_or_le
    cmp al, '>'
    je .token_gt_or_ge
    cmp al, '?'
    je .token_question
    cmp al, '('
    je .token_lparen
    cmp al, ')'
    je .token_rparen
    cmp al, '{'
    je .token_lbrace
    cmp al, '}'
    je .token_rbrace
    cmp al, '['
    je .token_lbracket
    cmp al, ']'
    je .token_rbracket
    cmp al, ','
    je .token_comma
    cmp al, ':'
    je .token_colon
    cmp al, ';'
    je .token_semicolon
    cmp al, '.'
    je .token_dot
    cmp al, '"'
    je .string
    cmp al, 0x27
    je .char_lit

    call next_char
    jmp parser_fail

.ident:
    call read_ident
    lea rdi, [token_text]

    lea rsi, [keyword_if]
    call str_eq_literal
    test rax, rax
    jnz .token_if

    lea rsi, [keyword_else]
    call str_eq_literal
    test rax, rax
    jnz .token_else

    lea rsi, [keyword_while]
    call str_eq_literal
    test rax, rax
    jnz .token_while

    lea rsi, [keyword_for]
    call str_eq_literal
    test rax, rax
    jnz .token_for

    lea rsi, [keyword_in]
    call str_eq_literal
    test rax, rax
    jnz .token_in

    lea rsi, [keyword_fn]
    call str_eq_literal
    test rax, rax
    jnz .token_fn

    lea rsi, [keyword_let]
    call str_eq_literal
    test rax, rax
    jnz .token_let

    lea rsi, [keyword_print]
    call str_eq_literal
    test rax, rax
    jnz .token_print

    lea rsi, [keyword_return]
    call str_eq_literal
    test rax, rax
    jnz .token_return

    lea rsi, [keyword_true]
    call str_eq_literal
    test rax, rax
    jnz .token_true

    lea rsi, [keyword_false]
    call str_eq_literal
    test rax, rax
    jnz .token_false

    lea rsi, [keyword_null]
    call str_eq_literal
    test rax, rax
    jnz .token_null

    lea rsi, [keyword_import]
    call str_eq_literal
    test rax, rax
    jnz .token_import

    lea rsi,[keyword_extern]
    call str_eq_literal
    test eax,eax
    jnz .token_extern
    lea rsi, [keyword_main]
    call str_eq_literal
    test rax, rax
    jnz .token_main

    lea rsi, [keyword_break]
    call str_eq_literal
    test rax, rax
    jnz .token_break

    lea rsi, [keyword_continue]
    call str_eq_literal
    test rax, rax
    jnz .token_continue

    lea rsi, [keyword_loop]
    call str_eq_literal
    test rax, rax
    jnz .token_loop

    lea rsi, [keyword_match]
    call str_eq_literal
    test rax, rax
    jnz .token_match

    lea rsi, [keyword_struct]
    call str_eq_literal
    test rax, rax
    jnz .token_struct

    lea rsi, [keyword_union]
    call str_eq_literal
    test rax, rax
    jnz .token_union

    lea rsi, [keyword_enum]
    call str_eq_literal
    test rax, rax
    jnz .token_enum

    lea rsi, [keyword_write]
    call str_eq_literal
    test rax, rax
    jnz .token_write

    lea rsi, [keyword_as]
    call str_eq_literal
    test rax, rax
    jnz .token_as

    lea rsi, [keyword_impl]
    call str_eq_literal
    test rax, rax
    jnz .token_impl

    lea rsi, [keyword_type]
    call str_eq_literal
    test rax, rax
    jnz .token_type

    lea rsi, [keyword_const]
    call str_eq_literal
    test rax, rax
    jnz .token_const

    lea rsi, [keyword_pub]
    call str_eq_literal
    test rax, rax
    jnz .token_pub

    lea rsi, [keyword_mod_enter]
    call str_eq_literal
    test rax, rax
    jnz .token_mod_enter

    lea rsi, [keyword_mod_exit]
    call str_eq_literal
    test rax, rax
    jnz .token_mod_exit

    lea rsi, [keyword_circular_import]
    call str_eq_literal
    test rax, rax
    jnz .token_circular_import

    lea rsi, [keyword_and]
    call str_eq_literal
    test rax, rax
    jnz .token_kw_and

    lea rsi, [keyword_or]
    call str_eq_literal
    test rax, rax
    jnz .token_kw_or

    lea rsi, [keyword_not]
    call str_eq_literal
    test rax, rax
    jnz .token_kw_not

    lea rsi, [keyword_defer]
    call str_eq_literal
    test rax, rax
    jnz .token_defer

    lea rsi, [keyword_unsafe]
    call str_eq_literal
    test rax, rax
    jnz .token_unsafe

    lea rsi, [keyword_elif]
    call str_eq_literal
    test rax, rax
    jnz .token_elif

    lea rsi, [keyword_json]
    call str_eq_literal
    test rax, rax
    jnz .token_json

    lea rsi, [keyword_component]
    call str_eq_literal
    test rax, rax
    jnz .token_component

    lea rsi, [keyword_mount]
    call str_eq_literal
    test rax, rax
    jnz .token_mount

    lea rsi, [keyword_async]
    call str_eq_literal
    test rax, rax
    jnz .token_async

    lea rsi, [keyword_await]
    call str_eq_literal
    test rax, rax
    jnz .token_await

    lea rsi, [keyword_trait]
    call str_eq_literal
    test rax, rax
    jnz .token_trait

    mov byte [current_token], TOKEN_IDENT
    lea rax, [token_text]
    mov [token_string], rax
    ret

.number:
    call peek_char
    cmp al, '0'
    jne .number_plain
    mov rsi, [source_ptr]
    inc rsi
    cmp rsi, [source_size]
    jge .number_plain
    mov al, [rsi]
    cmp al, 'x'
    je .number_radix
    cmp al, 'X'
    je .number_radix
    cmp al, 'b'
    je .number_radix
    cmp al, 'B'
    je .number_radix
    cmp al, 'o'
    je .number_radix
    cmp al, 'O'
    je .number_radix
.number_plain:
    call read_number
    mov byte [current_token], TOKEN_NUMBER
    ret
.number_radix:
    call read_radix_number
    mov byte [current_token], TOKEN_NUMBER
    ret

.string:
    mov byte [current_token], TOKEN_STRING
    call read_string
    cmp qword [parse_error_flag], 0
    jne .token_eof
    lea rax, [token_text]
    mov [token_string], rax
    ret

.char_lit:
    call next_char                        ; skip opening '
    call peek_char
    test al, al
    jz .char_err
    cmp al, 0x5C                          ; backslash escape
    jne .char_plain
    call next_char
    call peek_char
    cmp al, 'n'
    je .char_esc_n
    cmp al, 't'
    je .char_esc_t
    cmp al, 'r'
    je .char_esc_r
    cmp al, '0'
    je .char_esc_0
    jmp .char_plain
.char_esc_n:
    mov al, 10
    jmp .char_store
.char_esc_t:
    mov al, 9
    jmp .char_store
.char_esc_r:
    mov al, 13
    jmp .char_store
.char_esc_0:
    xor al, al
    jmp .char_store
.char_plain:
.char_store:
    movzx rax, al
    mov [token_number], rax
    mov qword [token_number_decimals], 0
    call next_char                        ; consume char
    call peek_char
    cmp al, 0x27                          ; closing '
    jne .char_err
    call next_char
    mov byte [is_char_literal],1
    mov byte [current_token], TOKEN_NUMBER
    ret
.char_err:
    jmp parser_fail

.token_assign_or_eq:
    call next_char
    call peek_char
    cmp al, '='
    jne .token_assign
    call next_char
    mov byte [current_token], TOKEN_EQ
    ret
.token_assign:
    mov byte [current_token], TOKEN_ASSIGN
    ret

.token_not_or_ne:
    call next_char
    call peek_char
    cmp al, '='
    jne .not_single
    call next_char
    mov byte [current_token], TOKEN_NE
    ret
.not_single:
    mov byte [current_token], TOKEN_NOT
    ret
.token_not_or_ne_dead:
    cmp al, '='
    jne .token_error
    call next_char
    mov byte [current_token], TOKEN_NE
    ret

.token_lt_or_le:
    call next_char
    call peek_char
    cmp al, '<'
    jne .lt_not_shift
    call next_char
    call peek_char
    cmp al, '='
    jne .lt_shl_plain
    call next_char
    mov byte [current_token], TOKEN_SHL_ASSIGN
    ret
.lt_shl_plain:
    mov byte [current_token], TOKEN_SHL
    ret
.lt_not_shift:
    cmp al, '='
    jne .token_lt
    call next_char
    mov byte [current_token], TOKEN_LE
    ret
.token_lt:
    mov byte [current_token], TOKEN_LT
    ret

.token_gt_or_ge:
    call next_char
    call peek_char
    cmp al, '>'
    jne .gt_not_shift
    call next_char
    call peek_char
    cmp al, '>'
    jne .gt_shr_check_eq
    call next_char
    mov byte [current_token], TOKEN_USHR
    ret
.gt_shr_check_eq:
    cmp al, '='
    jne .gt_shr_plain
    call next_char
    mov byte [current_token], TOKEN_SHR_ASSIGN
    ret
.gt_shr_plain:
    mov byte [current_token], TOKEN_SHR
    ret
.gt_not_shift:
    cmp al, '='
    jne .token_gt
    call next_char
    mov byte [current_token], TOKEN_GE
    ret
.token_gt:
    mov byte [current_token], TOKEN_GT
    ret

.token_tilde:
    call next_char
    mov byte [current_token], TOKEN_BIT_NOT
    ret

.token_caret:
    call next_char
    call peek_char
    cmp al, '='
    jne .caret_plain
    call next_char
    mov byte [current_token], TOKEN_XOR_ASSIGN
    ret
.caret_plain:
    mov byte [current_token], TOKEN_BIT_XOR
    ret

.token_amp:
    call next_char
    call peek_char
    cmp al, '&'
    jne .amp_check_eq
    call next_char
    mov byte [current_token], TOKEN_AND
    ret
.amp_check_eq:
    cmp al, '='
    jne .amp_single
    call next_char
    mov byte [current_token], TOKEN_AND_ASSIGN
    ret
.amp_single:
    mov byte [current_token], TOKEN_BIT_AND
    ret

.token_pipe:
    call next_char
    call peek_char
    cmp al, '|'
    jne .pipe_check_gt
    call next_char
    mov byte [current_token], TOKEN_OR
    ret
.pipe_check_gt:
    cmp al, '>'
    jne .pipe_check_eq
    call next_char
    mov byte [current_token], TOKEN_PIPE
    ret
.pipe_check_eq:
    cmp al, '='
    jne .pipe_single
    call next_char
    mov byte [current_token], TOKEN_OR_ASSIGN
    ret
.pipe_single:
    mov byte [current_token], TOKEN_BIT_OR
    ret

.token_plus:
    call next_char
    call peek_char
    cmp al, '='
    jne .plus_check_inc
    call next_char
    mov byte [current_token], TOKEN_PLUS_ASSIGN
    ret
.plus_check_inc:
    cmp al, '+'
    jne .plus_plain
    call next_char
    mov byte [current_token], TOKEN_PLUS_PLUS
    ret
.plus_plain:
    mov byte [current_token], TOKEN_PLUS
    ret

.token_minus:
    call next_char
    call peek_char
    cmp al, '='
    jne .minus_check_dec
    call next_char
    mov byte [current_token], TOKEN_MINUS_ASSIGN
    ret
.minus_check_dec:
    cmp al, '-'
    jne .minus_plain
    call next_char
    mov byte [current_token], TOKEN_MINUS_MINUS
    ret
.minus_plain:
    mov byte [current_token], TOKEN_MINUS
    ret

.token_percent:
    call next_char
    call peek_char
    cmp al, '='
    jne .percent_plain
    call next_char
    mov byte [current_token], TOKEN_MOD_ASSIGN
    ret
.percent_plain:
    mov byte [current_token], TOKEN_PERCENT
    ret

.token_semicolon:
    call next_char
    mov byte [current_token], TOKEN_SEMICOLON
    ret

.token_mul:
    call next_char
    call peek_char
    cmp al, '='
    jne .mul_plain
    call next_char
    mov byte [current_token], TOKEN_MUL_ASSIGN
    ret
.mul_plain:
    mov byte [current_token], TOKEN_MUL
    ret

.token_div:
    call next_char
    call peek_char
    cmp al, '='
    jne .div_plain
    call next_char
    mov byte [current_token], TOKEN_DIV_ASSIGN
    ret
.div_plain:
    mov byte [current_token], TOKEN_DIV
    ret

.token_lparen:
    call next_char
    mov byte [current_token], TOKEN_LPAREN
    ret

.token_question:
    call next_char
    mov byte [current_token], TOKEN_QUESTION
    ret

.token_rparen:
    call next_char
    mov byte [current_token], TOKEN_RPAREN
    ret

.token_lbrace:
    call next_char
    mov byte [current_token], TOKEN_LBRACE
    ret

.token_rbrace:
    call next_char
    mov byte [current_token], TOKEN_RBRACE
    ret

.token_lbracket:
    call next_char
    mov byte [current_token], TOKEN_LBRACKET
    ret

.token_rbracket:
    call next_char
    mov byte [current_token], TOKEN_RBRACKET
    ret

.token_comma:
    call next_char
    mov byte [current_token], TOKEN_COMMA
    ret

.token_colon:
    call next_char
    mov byte [current_token], TOKEN_COLON
    ret

.token_dot:
    call next_char
    mov byte [current_token], TOKEN_DOT
    ret

.token_if:
    mov byte [current_token], TOKEN_IF
    ret

.token_else:
    mov byte [current_token], TOKEN_ELSE
    ret

.token_while:
    mov byte [current_token], TOKEN_WHILE
    ret

.token_for:
    mov byte [current_token], TOKEN_FOR
    ret

.token_in:
    mov byte [current_token], TOKEN_IN
    ret

.token_extern:
    mov byte [current_token],TOKEN_EXTERN
    ret
.token_fn:
    mov byte [current_token], TOKEN_FN
    ret

.token_let:
    mov byte [current_token], TOKEN_LET
    ret

.token_print:
    mov byte [current_token], TOKEN_PRINT
    ret

.token_return:
    mov byte [current_token], TOKEN_RETURN
    ret

.token_true:
    mov byte [current_token], TOKEN_TRUE
    ret

.token_false:
    mov byte [current_token], TOKEN_FALSE
    ret

.token_null:
    mov byte [current_token], TOKEN_NULL
    ret

.token_import:
    mov byte [current_token], TOKEN_IMPORT
    ret

.token_main:
    mov byte [current_token], TOKEN_MAIN
    ret

.token_break:
    mov byte [current_token], TOKEN_BREAK
    ret

.token_continue:
    mov byte [current_token], TOKEN_CONTINUE
    ret

.token_loop:
    mov byte [current_token], TOKEN_LOOP
    ret

.token_match:
    mov byte [current_token], TOKEN_MATCH
    ret

.token_struct:
    mov byte [current_token], TOKEN_STRUCT
    ret

.token_union:
    mov byte [current_token], TOKEN_UNION
    ret

.token_enum:
    mov byte [current_token], TOKEN_ENUM
    ret

.token_write:
    ; Keep write as a contextual keyword so File.write and mem.write
    ; share the member syntax without affecting the stdout statement.
    cmp byte [current_token], TOKEN_DOT
    je .write_member
    cmp byte [current_token], TOKEN_FN
    jne .stdout
    cmp qword [current_impl_struct], -1
    je .stdout
.write_member:
    mov byte [current_token], TOKEN_IDENT
    ret
.stdout:
    mov byte [current_token], TOKEN_WRITE
    ret

.token_as:
    mov byte [current_token], TOKEN_AS
    ret

.token_impl:
    mov byte [current_token], TOKEN_IMPL
    ret

.token_type:
    mov byte [current_token], TOKEN_TYPE
    ret

.token_const:
    mov byte [current_token], TOKEN_CONST
    ret

.token_pub:
    mov byte [current_token], TOKEN_PUB
    ret

.token_mod_enter:
    mov byte [current_token], TOKEN_MOD_ENTER
    ret

.token_mod_exit:
    mov byte [current_token], TOKEN_MOD_EXIT
    ret

.token_circular_import:
    mov byte [current_token], TOKEN_CIRCULAR_IMPORT
    ret

.token_kw_and:
    mov byte [current_token], TOKEN_AND
    ret

.token_kw_or:
    mov byte [current_token], TOKEN_OR
    ret

.token_kw_not:
    mov byte [current_token], TOKEN_NOT
    ret

.token_defer:
    mov byte [current_token], TOKEN_DEFER
    ret

.token_unsafe:
    mov byte [current_token], TOKEN_UNSAFE
    ret

.token_elif:
    mov byte [current_token], TOKEN_ELIF
    ret

.token_json:
    mov byte [current_token], TOKEN_JSON
    ret

.token_component:
    mov byte [current_token], TOKEN_COMPONENT
    ret

.token_mount:
    mov byte [current_token], TOKEN_MOUNT
    ret

.token_async:
    mov byte [current_token], TOKEN_ASYNC
    ret

.token_await:
    mov byte [current_token], TOKEN_AWAIT
    ret

.token_trait:
    mov byte [current_token], TOKEN_TRAIT
    ret

.token_error:
    jmp parser_fail

.token_eof:
    mov byte [current_token], TOKEN_EOF
    ret

; ==================== Parser Helpers ====================

; Fails the parse with a specific diagnostic code. rdi = ERR_* code.
parser_fail_code:
    ; rdi = ERR_* code; the flag itself carries the code (non-zero == failed).
    test rdi, rdi
    jnz .store
    mov rdi, ERR_SYNTAX
.store:
    cmp qword [parse_error_flag], 0
    jne .keep_pos
    mov rax, [source_ptr]
    mov [parse_error_pos], rax
.keep_pos:
    mov [parse_error_flag], rdi
    xor rax, rax
    ret

parser_fail:
    cmp qword [parse_error_flag], 0
    jne .done
    mov rax, [source_ptr]
    mov [parse_error_pos], rax
    mov qword [parse_error_flag], ERR_SYNTAX
.done:
    xor rax, rax
    ret

global get_parse_error_message
get_parse_error_message:
    push rbx
    push r12
    push r13
    push r14
    mov rax, [parse_error_flag]
    cmp rax, ERR_MESSAGE_COUNT
    jae .generic
    lea rcx, [error_message_table]
    mov r12, [rcx + rax*8]
    jmp .have_msg
.generic:
    lea rax, [error_message_table]
    mov r12, [rax]
.have_msg:
    mov rsi, [source_base]
    mov rdx, [parse_error_pos]
    test rsi, rsi
    jz .raw
    cmp rdx, rsi
    jb .raw
    mov r13, 1                            ; line (1-based)
    mov r14, 1                            ; col (1-based)
.scan:
    cmp rsi, rdx
    jae .fmt
    mov al, [rsi]
    inc rsi
    cmp al, 10
    jne .same_line
    inc r13
    mov r14, 1
    jmp .scan
.same_line:
    inc r14
    jmp .scan
.fmt:
    lea rbx, [parse_error_fmt_buf]
    mov dword [rbx], 'line'
    mov byte [rbx+4], ' '
    add rbx, 5
    mov rdi, r13
    lea rsi, [runtime_number_buffer]
    call int_to_str
    mov rdi, rbx
    mov rsi, rax
    call strcpy
.adv1:
    cmp byte [rbx], 0
    je .colon
    inc rbx
    jmp .adv1
.colon:
    mov byte [rbx], ':'
    inc rbx
    mov rdi, r14
    lea rsi, [runtime_number_buffer]
    call int_to_str
    mov rdi, rbx
    mov rsi, rax
    call strcpy
.adv2:
    cmp byte [rbx], 0
    je .sep
    inc rbx
    jmp .adv2
.sep:
    mov byte [rbx], ':'
    mov byte [rbx+1], ' '
    add rbx, 2
    mov rdi, rbx
    mov rsi, r12
    call strcpy
    lea rax, [parse_error_fmt_buf]
    pop r14
    pop r13
    pop r12
    pop rbx
    ret
.raw:
    mov rax, r12
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

expect_token:
    mov al, [current_token]
    cmp al, dil
    jne parser_fail
    call next_token
    ret

reset_semantic_state:
    push rdi
    push rcx
    push rax

    mov qword [parse_error_flag], 0
    mov qword [checked_program_print_count], 0
    mov qword [checked_program_top_statement], -1
    mov qword [symbol_count], 0
    mov qword [in_array_type],0
    mov qword [checked_program_symbol_count], 0
    mov qword [external_count],0
    mov qword [function_count], 0
    mov qword [checked_program_function_count], 0
    mov qword [current_function_index], -1
    mov qword [declaring_function_index], -1
    mov qword [function_param_pool_count], 0
    mov qword [call_arg_count], 0
    mov qword [checked_program_call_arg_count], 0
    mov qword [call_arg_sp], 0
    mov qword [checked_program_main_function], -1
    mov qword [global_data_size], 0
    mov qword [checked_program_global_data_size], 0
    mov qword [in_function_scope], 0
    mov qword [parser_loop_depth], 0
    mov qword [function_return_flag], 0
    mov qword [function_return_value], 0
    xor rax, rax
    lea rdi, [function_return_type]
    mov rcx, 512
    rep stosq
    lea rdi, [function_return_annotated]
    mov rcx, 512
    rep stosb
    lea rdi, [symbol_annotated]
    mov rcx, 512
    rep stosb
    mov qword [string_storage_offset], 0
    mov qword [statement_count], 0
    mov qword [expr_count], 0
    mov qword [print_item_count], 0
    mov qword [enum_count], 0
    mov qword [enum_var_count], 0
    xor rax, rax
    lea rdi, [enum_has_payload]
    mov rcx, 64
    rep stosb
    lea rdi, [enum_var_pcount]
    mov rcx, 512
    rep stosq
    mov qword [struct_count], 0
    mov qword [struct_total_fields], 0
    mov qword [for_iter_count], 0
    mov qword [type_alias_count], 0
    mov qword [current_module_id], 0
    mov qword [next_module_id], 0
    mov qword [module_id_sp], 0
    mov qword [pending_is_pub], 0
    mov qword [current_impl_struct], -1
    mov qword [closure_count], 0
    mov qword [closure_active], 0
    mov qword [closure_outer_fn], -1
    mov qword [closure_env_sym], -1
    mov qword [closure_cap_count], 0
    mov qword [active_tparam_count], 0
    mov qword [gfn_count], 0
    mov qword [gstruct_count], 0
    mov byte [pending_loop_label], 0
    mov qword [defer_count], 0
    mov qword [defer_ret_count], 0
    mov qword [anon_struct_count], 0
    mov qword [comp_count], 0
    mov byte [pending_is_union], 0
    xor rax, rax
    lea rdi, [struct_is_union]
    mov rcx, 64
    rep stosb
    xor rax, rax
    lea rdi, [function_is_varargs]
    mov rcx, 512
    rep stosb
    xor rax, rax
    lea rdi, [symbol_is_const]
    mov rcx, 2048
    rep stosb
    lea rdi, [function_is_pub]
    mov rcx, 512
    rep stosb
    lea rdi, [function_module_id]
    mov rcx, 512
    rep stosq

    lea rdi, [symbol_runtime_values]
    mov rcx, 512
    xor rax, rax
    rep stosq

    pop rax
    pop rcx
    pop rdi
    ret

find_function:
    push rbx
    push r12
    xor rbx, rbx
    mov rcx, [function_count]
.loop:
    cmp rbx, rcx
    jge .not_found
    lea r12, [function_name_storage]
    mov rax, rbx
    shl rax, 6
    add r12, rax
    push rdi
    mov rsi, r12
    call strcmp
    pop rdi
    test rax, rax
    jz .found
    inc rbx
    jmp .loop
.found:
    mov rax, rbx
    pop r12
    pop rbx
    ret
.not_found:
    mov rax, -1
    pop r12
    pop rbx
    ret

declare_function:
    push rbx
    push r12
    mov r12, rdi
    call find_function
    cmp rax, -1
    jne .done
    mov rbx, [function_count]
    cmp rbx, 512
    jge .error
    mov byte [function_external+rbx],0
    inc qword [function_count]
    mov rax, [function_count]
    mov [checked_program_function_count], rax
    lea rdi, [function_name_storage]
    mov rax, rbx
    shl rax, 6
    add rdi, rax
    mov rsi, r12
    call strcpy
    mov qword [function_body_indices + rbx*8], -1
    mov rax, [current_module_id]
    lea rcx, [function_module_id]
    mov [rcx + rbx*8], rax
    mov rax, [pending_is_pub]
    lea rcx, [function_is_pub]
    mov [rcx + rbx], al
    mov qword [pending_is_pub], 0
    mov rax, rbx
.done:
    pop r12
    pop rbx
    ret

.error:
    pop r12
    pop rbx
    jmp parser_fail

; Checks if function index rdi is accessible from current_module_id.
check_function_visibility:
    lea rcx, [function_module_id]
    mov rax, [rcx + rdi*8]
    cmp rax, [current_module_id]
    je .vis_ok
    lea rcx, [function_is_pub]
    cmp byte [rcx + rdi], 0
    jne .vis_ok
    mov rdi, ERR_PRIVATE_ACCESS
    call parser_fail_code
.vis_ok:
    ret

; Builds "StructName__method" in method_mangle_buf. rdi = struct_idx, rsi = method name.
build_method_name:
    push rbx
    push r12
    mov r12, rsi
    lea rsi, [struct_names]
    mov rax, rdi
    shl rax, 6
    add rsi, rax
    lea rdi, [method_mangle_buf]
.cp_s:
    mov al, [rsi]
    test al, al
    jz .sep
    mov [rdi], al
    inc rsi
    inc rdi
    jmp .cp_s
.sep:
    mov byte [rdi], '_'
    mov byte [rdi+1], '_'
    add rdi, 2
    mov rsi, r12
.cp_m:
    mov al, [rsi]
    mov [rdi], al
    test al, al
    jz .bm_done
    inc rsi
    inc rdi
    jmp .cp_m
.bm_done:
    pop r12
    pop rbx
    ret

; Looks up type alias rdi -> rax = resolved TYPE_* or -1.
find_type_alias:
    push rbx
    push r12
    mov r12, rdi
    xor rbx, rbx
.ta_loop:
    cmp rbx, [type_alias_count]
    jge .ta_none
    lea rdi, [type_alias_names]
    mov rax, rbx
    shl rax, 6
    add rdi, rax
    mov rsi, r12
    call strcmp
    test rax, rax
    jz .ta_found
    inc rbx
    jmp .ta_loop
.ta_found:
    lea rcx, [type_alias_types]
    mov rax, [rcx + rbx*8]
    pop r12
    pop rbx
    ret
.ta_none:
    mov rax, -1
    pop r12
    pop rbx
    ret
.error:
    call parser_fail
    pop r12
    pop rbx
    ret

copy_current_ident:
    lea rdi, [stmt_ident]
    lea rsi, [token_text]
    call strcpy
    ret

; Finds a name that belongs to exactly one scope.
; rdi = name, rsi = owner (0 = global scope, function index + 1 = function scope)
; returns rax = symbol index or -1
find_symbol_exact:
    push rbx
    push r12
    push r13
    mov r13, rsi
    xor rbx, rbx
    mov rcx, [symbol_count]
.loop:
    cmp rbx, rcx
    jge .not_found
    lea rax, [symbol_owner]
    cmp [rax + rbx*8], r13
    jne .next
    lea r12, [symbol_name_storage]
    mov rax, rbx
    shl rax, 6
    add r12, rax
    push rdi
    mov rsi, r12
    call strcmp
    pop rdi
    test rax, rax
    jz .found
.next:
    inc rbx
    jmp .loop
.found:
    mov rax, rbx
    jmp .done
.not_found:
    mov rax, -1
.done:
    pop r13
    pop r12
    pop rbx
    ret

; Resolves a name through the visible scopes: the current function's locals first,
; then the global scope. rdi = name; returns rax = symbol index or -1.
find_symbol:
    push rbx
    mov rbx, rdi
    cmp qword [in_function_scope], 0
    je .globals_only
    mov rsi, [declaring_function_index]
    cmp rsi, -1
    je .globals_only
    inc rsi                       ; owner id for this function
    call find_symbol_exact
    cmp rax, -1
    jne .done
    ; A captured enclosing parameter/local shadows any same-named global.
    ; Leave that name to resolve_captured_var, which emits an env expression.
    cmp qword [closure_active],0
    je .globals_only
    mov rsi,[closure_outer_fn]
    cmp rsi,-1
    je .globals_only
    inc rsi
    mov rdi,rbx
    call find_symbol_exact
    cmp rax,-1
    je .globals_only
    mov rax,-1
    jmp .done
.globals_only:
    mov rdi, rbx
    xor rsi, rsi
    call find_symbol_exact
.done:
    pop rbx
    ret

; Returns the owner id of the scope new names are declared into.
current_scope_owner:
    cmp qword [in_function_scope], 0
    je .global
    mov rax, [declaring_function_index]
    cmp rax, -1
    je .global
    inc rax
    ret
.global:
    xor rax, rax
    ret

; Only bindings are reserved. Member names and std.math functions remain valid.
check_binding_name:
    cmp qword [legacy_depth],0
    jne .ok
    cmp dword [rdi],'max'
    je .bad
    cmp dword [rdi],'min'
    je .bad
    cmp dword [rdi],'sum'
    je .bad
    cmp dword [rdi],'len'
    je .bad
.ok:
    ret
.bad:
    mov edi,ERR_RESERVED
    jmp parser_fail_code

declare_symbol:
    call check_binding_name
    cmp qword [parse_error_flag],0
    jne .failed
    push rbx
    push r12
    push r13
    mov r12, rdi
    call current_scope_owner
    mov r13, rax
    mov rdi, r12
    mov rsi, r13
    call find_symbol_exact
    cmp rax, -1
    jne .done
    mov rbx, [symbol_count]
    cmp rbx, 2048
    jge .error
    inc qword [symbol_count]
    mov rax, [symbol_count]
    mov [checked_program_symbol_count], rax
    lea rdi, [symbol_name_storage]
    mov rax, rbx
    shl rax, 6
    add rdi, rax
    mov rsi, r12
    call strcpy

    ; Record the owning scope (0 = global scope).
    lea rdi, [symbol_owner]
    mov rax, r13
    mov [rdi + rbx*8], rax

    ; Storage class: top-level names get a static slot, function names a frame slot.
    lea rdi, [symbol_is_global]
    mov qword [rdi + rbx*8], 0
    lea rdi, [symbol_type]
    mov qword [rdi + rbx*8], 0
    lea rdi, [symbol_annotated]
    mov byte [rdi + rbx], 0
    mov qword [symbol_extent+rbx*8],0
    mov qword [vec_item_type+rbx*8],0
    lea rdi, [symbol_data_offset]
    mov qword [rdi + rbx*8], 0
    cmp qword [in_function_scope], 0
    jne .local_symbol
    lea rdi, [symbol_is_global]
    mov qword [rdi + rbx*8], 1
    mov rax, [global_data_size]
    lea rdi, [symbol_data_offset]
    mov [rdi + rbx*8], rax
    add rax, 8
    mov [global_data_size], rax
    mov [checked_program_global_data_size], rax
.local_symbol:
    mov rax, rbx
.done:
    pop r13
    pop r12
    pop rbx
    ret
.error:
    call parser_fail
    pop r13
    pop r12
    pop rbx
    ret

.failed:
    xor eax,eax
    ret

alloc_string_literal:
    push rbx
    push r12
    mov r12, rdi
    mov rbx, [string_storage_offset]
    cmp rbx, 65408
    jg .error
    lea rax, [checked_program_string_storage + rbx]
    push rax
    mov rsi, r12
    mov rdi, rax
    call strcpy
    pop rdi
    push rdi
    call strlen
    pop rdx
    add rax, 1
    add [string_storage_offset], rax
    mov rax, rdx
    pop r12
    pop rbx
    ret
.error:
    call parser_fail
    pop r12
    pop rbx
    ret

get_stmt_ptr:
    mov rax, rdi
    lea rax, [rax + rax*4]
    shl rax, 3
    lea rax, [checked_program_statements + rax]
    ret

get_expr_ptr:
    mov rax, rdi
    shl rax, 5
    lea rax, [checked_program_expr_nodes + rax]
    ret

link_statements:
    cmp rdi, -1
    je .done
    push rsi
.walk_tail:
    call get_stmt_ptr
    mov rcx, [rax+32]
    cmp rcx, -1
    je .at_tail
    mov rdi, rcx
    jmp .walk_tail
.at_tail:
    pop rsi
    mov [rax+32], rsi
.done:
    ret

alloc_statement:
    push rbx
    mov rbx, [statement_count]
    cmp rbx, 65536
    jge .error
    inc qword [statement_count]
    mov rdi, rbx
    call get_stmt_ptr
    mov qword [rax], 0
    mov qword [rax+8], 0
    mov qword [rax+16], 0
    mov qword [rax+24], 0
    mov qword [rax+32], -1
    mov rax, rbx
    pop rbx
    ret
.error:
    call parser_fail
    pop rbx
    ret

alloc_expr_node:
    push rbx
    mov rbx, [expr_count]
    cmp rbx, 65536
    jge .error
    inc qword [expr_count]
    mov rdi, rbx
    call get_expr_ptr
    mov qword [rax], 0
    mov qword [rax+8], 0
    mov qword [rax+16], 0
    mov qword [rax+24], 0
    mov rax, rbx
    pop rbx
    ret
.error:
    call parser_fail
    pop rbx
    ret

; Fails the parse when a condition expression is a string. rdi = expression index.
check_int_condition:
    push rdi
    call get_expr_type
    pop rdi
    cmp rax, TYPE_STRING
    jne .ok
    mov rdi, ERR_NON_INT_CONDITION
    call parser_fail_code
.ok:
    ret

; rdi = expression index, rsi = type
set_expr_type:
    cmp rdi, 65536
    jae .done
    mov [expr_type + rdi*8], rsi
.done:
    ret

; rdi = expression index; returns rax = type
get_expr_type:
    cmp rdi, 65536
    jae .unknown
    mov rax, [expr_type + rdi*8]
    ret
.unknown:
    xor rax, rax
    ret

create_number_expr:
    push rbx
    push r12
    mov rbx, rdi
    mov r12, [token_number_decimals]
    call alloc_expr_node
    cmp qword [parse_error_flag], 0
    jne .done
    mov rdi, rax
    push rax
    call get_expr_ptr
    mov qword [rax], EXPR_NUMBER
    mov [rax+8], rbx
    mov [rax+16], r12                  ; decimal digits (0 = integer literal)
    pop rax
    mov rdi, rax
    mov rsi, TYPE_INT
    test r12, r12
    jz .int_type
    mov rsi, TYPE_FLOAT
.int_type:
    ; An untyped integer literal above i64::MAX is typed u64 so it prints as an
    ; unsigned value instead of wrapping to a negative number.
    test rbx, rbx
    jns .set_int_type
    mov rsi, TYPE_U64
.set_int_type:
    call set_expr_type
.done:
    pop r12
    pop rbx
    ret

create_string_expr:
    push rbx
    mov rbx, rdi
    call alloc_expr_node
    cmp qword [parse_error_flag], 0
    jne .done
    mov rdi, rax
    push rax
    call get_expr_ptr
    mov qword [rax], EXPR_STRING
    mov [rax+8], rbx
    pop rax
    mov rdi, rax
    mov rsi, TYPE_STRING
    call set_expr_type
.done:
    pop rbx
    ret

create_variable_expr:
    push rbx
    mov rbx, rdi
    call alloc_expr_node
    cmp qword [parse_error_flag], 0
    jne .done
    mov rdi, rax
    push rax
    call get_expr_ptr
    mov qword [rax], EXPR_VARIABLE
    mov [rax+8], rbx
    pop rax
    ; A variable carries whatever type its symbol currently has.
    mov rcx, [symbol_type + rbx*8]
    mov rdi, rax
    mov rsi, rcx
    call set_expr_type
.done:
    pop rbx
    ret

; rdi = cond expr, rsi = then expr, rdx = else expr -> rax = ternary node
create_ternary_expr:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    call alloc_expr_node
    cmp qword [parse_error_flag], 0
    jne .done
    mov rdi, rax
    push rax
    call get_expr_ptr
    mov qword [rax], EXPR_TERNARY
    mov [rax+8], rbx
    mov [rax+16], r12
    mov [rax+24], r13
    mov rdi, r12
    call get_expr_type
    mov rsi, rax
    pop rax
    test rsi, rsi
    jz .done
    push rax
    mov rdi, rax
    call set_expr_type
    pop rax
.done:
    pop r13
    pop r12
    pop rbx
    ret

; rdi = value expression, rsi = destination. Insert an explicit
; conversion node so optimizers cannot fold across a narrowing boundary.
convert_integer:
    cmp rsi,TYPE_INT
    je .target
    cmp rsi,TYPE_I8
    jb .bad
    cmp rsi,TYPE_CHAR
    ja .bad
.target:
    call get_expr_type
    cmp rax,TYPE_INT
    je .convert
    cmp rax,TYPE_I8
    jb .bad
    cmp rax,TYPE_CHAR
    ja .bad
.convert:
    mov rdx,rsi
    mov esi,EXPR_WIDTH
    jmp create_unary_call_expr
.bad:
    mov rax,-1
    ret

create_binary_expr:
    ; rdi = operator, rsi = left expression, rdx = right expression
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rbx, rdi                     ; operator
    mov r12, rsi                     ; left
    mov r13, rdx                     ; right

    ; Type rule: integers for arithmetic and ordering; strings only for == and !=.
    mov rdi, r12
    call get_expr_type
    mov r14, rax                     ; left type
    mov rdi, r13
    call get_expr_type
    mov r15, rax                     ; right type

    ; Struct operands can overload + - * / == through impl methods. Only when
    ; the method exists; every other operand falls through to the builtin rules.
    cmp r14, TYPE_STRUCT_BASE
    jb .no_struct_ops
    mov rdi, r14
    sub rdi, TYPE_STRUCT_BASE
    lea rsi, [op_method_add]
    cmp rbx, OP_ADD
    je .lookup_op
    lea rsi, [op_method_sub]
    cmp rbx, OP_SUB
    je .lookup_op
    lea rsi, [op_method_mul]
    cmp rbx, OP_MUL
    je .lookup_op
    lea rsi, [op_method_div]
    cmp rbx, OP_DIV
    je .lookup_op
    lea rsi, [op_method_eq]
    cmp rbx, OP_EQ
    je .lookup_op
    jmp .no_struct_ops
.lookup_op:
    call build_method_name
    lea rdi, [method_mangle_buf]
    call find_function
    cmp rax, -1
    je .no_struct_ops
    mov r14, rax                     ; fn index
    mov rcx, [call_arg_count]
    lea rdx, [call_arg_pool]
    mov [rdx + rcx*8], r12
    mov [rdx + rcx*8 + 8], r13
    add qword [call_arg_count], 2
    mov rax, [call_arg_count]
    mov [checked_program_call_arg_count], rax
    mov rdi, r14
    mov rsi, rcx
    mov rdx, 2
    call create_call_expr
    jmp .done
.no_struct_ops:

    cmp r14, TYPE_STRING
    je .string_operand
    cmp r15, TYPE_STRING
    je .string_operand
    jmp .types_ok

.string_operand:
    ; both sides must be strings (unknown tolerated), and the operator must be == or !=
    cmp r14, TYPE_STRING
    je .left_is_string
    cmp r14, TYPE_UNKNOWN
    jne .type_error
.left_is_string:
    cmp r15, TYPE_STRING
    je .right_is_string
    cmp r15, TYPE_UNKNOWN
    jne .type_error
.right_is_string:
    ; Strings support equality, ordering comparisons, and concatenation with +.
    cmp rbx, OP_EQ
    je .types_ok
    cmp rbx, OP_NE
    je .types_ok
    cmp rbx, OP_LT
    je .types_ok
    cmp rbx, OP_LE
    je .types_ok
    cmp rbx, OP_GT
    je .types_ok
    cmp rbx, OP_GE
    je .types_ok
    cmp rbx, OP_ADD
    je .types_ok
    jmp .type_error

.types_ok:
    ; int literals participate in fixed-width operations. Mixing two
    ; different widths requires an explicit cast.
    cmp r14,TYPE_I8
    jb .right_width
    cmp r14,TYPE_U64
    ja .right_width
    cmp r15,TYPE_INT
    je .types_ok_mixed
    cmp r14,r15
    jne .width_error
    jmp .types_ok_mixed
.right_width:
    cmp r15,TYPE_I8
    jb .ordinary
    cmp r15,TYPE_U64
    ja .ordinary
    cmp r14,TYPE_INT
    je .types_ok_mixed
.width_error:
    mov edi,ERR_TYPE_CONFLICT
    call parser_fail_code
    jmp .done
.ordinary:
    ; int/float mixing is not implicit (no silent widening)
    mov rax, r14
    cmp rax, TYPE_FLOAT
    jne .maybe_right_float
    cmp r15, TYPE_INT
    je .type_error
.maybe_right_float:
    mov rax, r15
    cmp rax, TYPE_FLOAT
    jne .types_ok_mixed
    cmp r14, TYPE_INT
    je .type_error
.types_ok_mixed:
    ; A literal zero divisor is always a bug; report it before codegen.
    cmp rbx, OP_DIV
    je .check_zero_divisor
    cmp rbx, OP_MOD
    jne .alloc_now
.check_zero_divisor:
    mov rdi, r13
    call get_expr_ptr
    cmp qword [rax], EXPR_NUMBER
    jne .alloc_now
    cmp qword [rax+8], 0
    jne .alloc_now
    mov rdi, ERR_DIV_ZERO
    call parser_fail_code
    jmp .done
.alloc_now:
    call alloc_expr_node
    cmp qword [parse_error_flag], 0
    jne .done
    mov rdi, rax
    push rax
    call get_expr_ptr
    mov qword [rax], EXPR_BINARY
    cmp r14,TYPE_INT
    jne .left_type
    mov r14,r15
.left_type:
    cmp r14,TYPE_U8
    jb .signed
    cmp r14,TYPE_U64
    ja .signed
    cmp rbx,OP_DIV
    je .unsigned
    cmp rbx,OP_MOD
    je .unsigned
    cmp rbx,OP_SHR
    je .unsigned
    cmp rbx,OP_LT
    jb .signed
    cmp rbx,OP_GE
    ja .signed
.unsigned:
    mov qword [rax],EXPR_UNSIGNED
.signed:
    mov [rax+8], rbx
    mov [rax+16], r12
    mov [rax+24], r13
    pop rax
    mov rdi, rax
    mov rsi, TYPE_INT
    cmp r14,TYPE_I8
    jb .ordinary_result
    cmp r14,TYPE_U64
    ja .ordinary_result
    cmp rbx,OP_EQ
    jb .wrap
    cmp rbx,OP_GE
    jbe .set_type
    cmp rbx,OP_LOGAND
    je .set_type
    cmp rbx,OP_LOGOR
    je .set_type
.wrap:
    call set_expr_type
    mov rdi,rax
    mov rdx,r14
    mov esi,EXPR_WIDTH
    call create_unary_call_expr
    jmp .done
.ordinary_result:
    ; float arithmetic keeps the float type; comparisons always yield an int
    cmp rbx, OP_EQ
    je .set_type
    cmp rbx, OP_NE
    je .set_type
    cmp rbx, OP_LT
    je .set_type
    cmp rbx, OP_LE
    je .set_type
    cmp rbx, OP_GT
    je .set_type
    cmp rbx, OP_GE
    je .set_type
    cmp r14, TYPE_FLOAT
    jne .float_right_check
    mov rsi, TYPE_FLOAT
    jmp .set_type
.float_right_check:
    cmp r15, TYPE_FLOAT
    jne .concat_check
    mov rsi, TYPE_FLOAT
    jmp .set_type
.concat_check:
    cmp rbx, OP_ADD                     ; concatenation keeps the string type
    jne .set_type
    cmp r14, TYPE_STRING
    jne .set_type
    mov rsi, TYPE_STRING
.set_type:
    call set_expr_type
    jmp .done

.type_error:
    mov rdi, ERR_STRING_IN_ARITH
    call parser_fail_code

.done:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

store_print_item:
    push rbx
    mov rbx, [print_item_count]
    cmp rbx, 65536
    jge .error
    mov [checked_program_print_items + rbx*8], rdi
    inc qword [print_item_count]
    mov rax, rbx
    pop rbx
    ret
.error:
    call parser_fail
    pop rbx
    ret

create_assign_statement:
    ; rdi = symbol index, rsi = value expression index
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12, rsi
    call alloc_statement
    cmp qword [parse_error_flag], 0
    jne .done
    mov r13, rax
    mov rdi, rax
    call get_stmt_ptr
    mov qword [rax], STMT_ASSIGN
    mov [rax+8], rbx
    mov [rax+16], r12

    ; Rebinding a vector must not reuse a previous vector's key type.
    mov rdi, r12
    call get_expr_ptr
    xor ecx, ecx
    cmp qword [rax], EXPR_VARIABLE
    jne .record_items
    mov rcx, [rax+8]
    mov rcx, [vec_item_type+rcx*8]
.record_items:
    mov [vec_item_type+rbx*8], rcx
    cmp qword [symbol_extent+rbx*8],0
    je .unify
    mov rdi,r12
    call array_extent
    cmp rax,[symbol_extent+rbx*8]
    jne .type_conflict
.unify:
    ; Unify the symbol's static type with the value's type.
    mov rdi, r12
    call get_expr_type
    test rax, rax
    jz .emit
    mov rcx, [symbol_type + rbx*8]
    test rcx, rcx
    jnz .compare_types
    mov [symbol_type + rbx*8], rax
    jmp .emit
.compare_types:
    cmp rcx, rax
    je .emit
    cmp rax, TYPE_MAP
    je .init_map_type
    mov rdi,r12
    mov rsi,rcx
    call convert_integer
    cmp rax,-1
    je .type_conflict
    lea rcx,[r13+r13*4]
    mov [checked_program_statements+rcx*8+16],rax
    jmp .emit
.init_map_type:
    cmp rcx, TYPE_MAP_STR
    je .map_init
    cmp rcx, TYPE_SMAP
    je .map_init
    cmp rcx, TYPE_SMAP_STR
    jne .type_conflict
.map_init:
    mov rdi, r12
    call get_expr_ptr
    cmp qword [rax], EXPR_MAP_NEW
    jne .type_conflict
    mov rsi, [symbol_type + rbx*8]
    cmp rsi, TYPE_MAP_STR
    je .map_typed
    mov qword [rax], EXPR_SMAP_NEW
.map_typed:
    mov rdi, r12
    call set_expr_type
    jmp .emit
.type_conflict:
    mov rdi, ERR_TYPE_CONFLICT
    call parser_fail_code
.emit:
    mov rax, r13
.done:
    pop r13
    pop r12
    pop rbx
    ret

create_print_statement:
    ; rdi = first print item, rsi = item count
    push rbx
    push r12
    mov rbx, rdi
    mov r12, rsi

    ; Printing a string *value* is not implemented yet; only string literals are.
    push rbx
    push r12
.check_loop:
    cmp r12, 0
    je .check_done
    mov rdi, [checked_program_print_items + rbx*8]
    call get_expr_ptr
    cmp qword [rax], EXPR_VARIABLE
    jne .check_next
    mov rdi, [rax+8]
    mov rcx, [symbol_type + rdi*8]
    cmp rcx, TYPE_STRING
    jne .check_next
    ; string values are supported now: the runtime computes the length
    jmp .check_next
.check_next:
    inc rbx
    dec r12
    jmp .check_loop
.check_done:
    pop r12
    pop rbx
    cmp qword [parse_error_flag], 0
    jne .done

    call alloc_statement
    cmp qword [parse_error_flag], 0
    jne .done
    mov rdi, rax
    push rax
    call get_stmt_ptr
    mov qword [rax], STMT_PRINT
    mov [rax+8], rbx
    mov [rax+16], r12
    pop rax
.done:
    pop r12
    pop rbx
    ret

create_while_statement:
    push rbx
    push r12
    mov rbx, rdi
    mov r12, rsi
    call alloc_statement
    cmp qword [parse_error_flag], 0
    jne .done
    mov rdi, rax
    push rax
    call get_stmt_ptr
    mov qword [rax], STMT_WHILE
    mov [rax+8], rbx
    mov [rax+16], r12
    pop rax
.done:
    pop r12
    pop rbx
    ret

create_if_statement:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    call alloc_statement
    cmp qword [parse_error_flag], 0
    jne .done
    mov rdi, rax
    push rax
    call get_stmt_ptr
    mov qword [rax], STMT_IF
    mov [rax+8], rbx
    mov [rax+16], r12
    mov [rax+24], r13
    pop rax
.done:
    pop r13
    pop r12
    pop rbx
    ret

create_call_statement:
    ; rdi = function index, rsi = argument start index, rdx = argument count
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    call alloc_statement
    cmp qword [parse_error_flag], 0
    jne .done
    mov rdi, rax
    push rax
    call get_stmt_ptr
    mov qword [rax], STMT_CALL
    mov [rax+8], rbx
    mov [rax+16], r12
    mov [rax+24], r13
    pop rax
.done:
    pop r13
    pop r12
    pop rbx
    ret

create_for_statement:
    ; rdi = loop variable symbol, rsi = body statement index, rdx = loop info index
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    call alloc_statement
    cmp qword [parse_error_flag], 0
    jne .done
    mov rdi, rax
    push rax
    call get_stmt_ptr
    mov qword [rax], STMT_FOR
    mov [rax+8], rbx
    mov [rax+16], r12
    mov [rax+24], r13
    pop rax
.done:
    pop r13
    pop r12
    pop rbx
    ret

create_break_statement:
    call alloc_statement
    cmp qword [parse_error_flag], 0
    jne .done
    mov rdi, rax
    push rax
    call get_stmt_ptr
    mov qword [rax], STMT_BREAK
    pop rax
.done:
    ret

create_continue_statement:
    call alloc_statement
    cmp qword [parse_error_flag], 0
    jne .done
    mov rdi, rax
    push rax
    call get_stmt_ptr
    mov qword [rax], STMT_CONTINUE
    pop rax
.done:
    ret

create_return_statement:
    push rbx
    mov rbx, rdi
    call alloc_statement
    cmp qword [parse_error_flag], 0
    jne .done
    mov rdi, rax
    push rax
    call get_stmt_ptr
    mov qword [rax], STMT_RETURN
    mov [rax+8], rbx
    pop rax
    push rax                     ; keep the statement index across the type query
    pop rax
    push rax
    mov rdi, rbx
    call get_expr_type
    test rax, rax
    jz .ret_type_done
    mov rdx, [current_function_index]
    cmp rdx, 0
    jl .ret_type_done
    mov rcx, [function_return_type + rdx*8]
    cmp qword [legacy_depth],0
    jne .return_checked
    cmp byte [function_return_annotated+rdx],0
    jne .return_checked
    cmp qword [closure_env_sym],-1
    jne .return_checked
    mov edi,ERR_RETURN_ANNOTATION
    call parser_fail_code
    jmp .ret_type_done
.return_checked:
    test rcx, rcx
    jz .ret_set_type
    cmp rcx, rax
    je .ret_type_done
    mov rdi,rbx
    mov rsi,rcx
    call convert_integer
    cmp rax,-1
    je .wrong_return
    mov rcx,[rsp]
    lea rcx,[rcx+rcx*4]
    mov [checked_program_statements+rcx*8+8],rax
    jmp .ret_type_done
.wrong_return:
    mov rdi, ERR_RETURN_TYPE
    call parser_fail_code
    jmp .ret_type_done
.ret_set_type:
    mov [function_return_type + rdx*8], rax
.ret_type_done:
    pop rax
.done:
    pop rbx
    ret

create_array_expr:
    ; rdi = first element index in the pool, rsi = element count
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12, rsi
    mov r13, TYPE_INT_ARRAY
    test r12, r12
    jz .arr_type_ready
    lea rcx, [array_item_pool]
    mov rdi, [rcx + rbx*8]
    call get_expr_type
    cmp qword [legacy_depth],0
    jne .element_type
    mov r8,rax
    mov ecx,1
.check_elements:
    cmp rcx,r12
    jae .checked
    lea rdi,[rbx+rcx]
    mov rdi,[array_item_pool+rdi*8]
    call get_expr_type
    cmp rax,r8
    jne .mixed
    inc rcx
    jmp .check_elements
.mixed:
    mov edi,ERR_ARRAY_TYPE
    call parser_fail_code
    jmp .done
.checked:
    mov rax,r8
.element_type:
    cmp rax, TYPE_STRING
    jne .arr_chk_struct
    mov r13, TYPE_STR_ARRAY
    jmp .arr_type_ready
.arr_chk_struct:
    cmp rax, TYPE_STRUCT_BASE
    jb .arr_type_ready
    cmp rax, TYPE_ENUM_BASE
    jae .arr_type_ready
    sub rax, TYPE_STRUCT_BASE
    add rax, TYPE_STRUCT_ARRAY_BASE
    mov r13, rax
.arr_type_ready:
    call alloc_expr_node
    cmp qword [parse_error_flag], 0
    jne .done
    mov rdi, rax
    push rax
    call get_expr_ptr
    mov qword [rax], EXPR_ARRAY
    mov [rax+8], rbx
    mov [rax+16], r12
    pop rax
    mov rdi, rax
    mov rsi, r13
    push rax
    call set_expr_type
    pop rax
.done:
    pop r13
    pop r12
    pop rbx
    ret

; rax = container type, rdi = key expression. Return value type,
; zero for a non-map, or -1 for an incompatible key.
map_access_type:
    mov ecx, TYPE_INT
    mov edx, TYPE_INT
    cmp rax, TYPE_MAP
    je .check
    cmp rax, TYPE_SMAP
    je .string_key
    mov edx, TYPE_STRING
    cmp rax, TYPE_MAP_STR
    je .check
    cmp rax, TYPE_SMAP_STR
    jne .other
.string_key:
    mov ecx, TYPE_STRING
.check:
    push rcx
    push rdx
    call get_expr_type
    pop rdx
    pop rcx
    cmp rax, rcx
    jne .bad
    mov eax, edx
    ret
.bad:
    mov rax, -1
    ret
.other:
    xor eax, eax
    ret

; rbx is the receiver expression for push and both forms of pop.
check_list_receiver:
    cmp qword [legacy_depth],0
    jne .ok
    mov rdi,rbx
    call get_expr_type
    cmp rax,TYPE_VEC
    je .ok
    mov edi,ERR_IMMUTABLE
    jmp parser_fail_code
.ok:
    ret
record_vec_push:
    call check_list_receiver
    ; Preserve the element type of vectors used to collect map keys.
    mov rdi, rbx
    call get_expr_ptr
    cmp qword [rax], EXPR_VARIABLE
    jne .done
    mov rcx, [rax+8]
    mov rdi, r12
    call get_expr_type
    cmp qword [vec_item_type+rcx*8], 0
    je .push_record
    cmp [vec_item_type+rcx*8], rax
    je .done
    mov rax, -1                     ; heterogeneous vector
.push_record:
    mov [vec_item_type+rcx*8], rax
.done:
    ret

create_index_expr:
    ; rdi = array expression, rsi = index expression
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12, rsi
    mov r13, TYPE_INT
    mov rdi, rbx
    call get_expr_type
    push rax
    mov rdi, r12
    call map_access_type
    pop rcx
    test rax, rax
    js .map_error
    jz .nonmap
    mov r13, rax
    jmp .index_alloc
.map_error:
    mov rdi, ERR_TYPE_CONFLICT
    call parser_fail_code
    jmp .done
.nonmap:
    mov rax, rcx
    cmp rax, TYPE_INT_ARRAY
    je .index_container_ok
    cmp rax, TYPE_STR_ARRAY
    je .index_str_arr_ok
    cmp rax, TYPE_TUPLE
    je .index_container_ok
    cmp rax, TYPE_VEC
    jne .not_vec
    mov rdi, rbx
    call get_expr_ptr
    cmp qword [rax], EXPR_VARIABLE
    jne .index_container_ok
    mov rcx, [rax+8]
    cmp qword [vec_item_type+rcx*8], TYPE_STRING
    je .index_str_arr_ok
    cmp qword [vec_item_type+rcx*8], 0
    jne .index_container_ok
    ; Unknown element type (e.g. a list returned by std.str): stay untyped so an
    ; explicit annotation at the destination decides string vs number.
    xor r13, r13
    jmp .index_container_ok
.not_vec:
    cmp rax, TYPE_STRUCT_ARRAY_BASE
    jae .index_struct_arr_ok
    cmp rax, TYPE_STRUCT_BASE
    jae .index_container_ok
    jmp .type_error
.index_str_arr_ok:
    mov r13, TYPE_STRING
    jmp .index_container_ok
.index_struct_arr_ok:
    sub rax, TYPE_STRUCT_ARRAY_BASE
    add rax, TYPE_STRUCT_BASE
    mov r13, rax
    jmp .index_container_ok
.index_container_ok:
    mov rdi, r12
    call get_expr_type
    cmp rax, TYPE_STRING
    je .type_error
.index_alloc:
    call alloc_expr_node
    cmp qword [parse_error_flag], 0
    jne .done
    mov rdi, rax
    push rax
    call get_expr_ptr
    mov qword [rax], EXPR_INDEX
    mov [rax+8], rbx
    mov [rax+16], r12
    pop rax
    mov rdi, rax
    mov rsi, r13
    push rax
    call set_expr_type
    pop rax
    jmp .done
.type_error:
    mov rdi, ERR_ARRAY_TYPE
    call parser_fail_code
.done:
    pop r13
    pop r12
    pop rbx
    ret

create_unary_call_expr:
    ; rdi = expression index, rsi = expr kind, rdx = result type
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    call alloc_expr_node
    cmp qword [parse_error_flag], 0
    jne .done
    mov rdi, rax
    push rax
    call get_expr_ptr
    mov [rax], r12
    mov [rax+8], rbx
    pop rax
    mov rdi, rax
    mov rsi, r13
    call set_expr_type
.done:
    pop r13
    pop r12
    pop rbx
    ret

create_argc_expr:
    push rbx
    call alloc_expr_node
    cmp qword [parse_error_flag], 0
    jne .done
    mov rdi, rax
    push rax
    call get_expr_ptr
    mov qword [rax], EXPR_ARGC
    pop rax
    mov rdi, rax
    mov rsi, TYPE_INT
    call set_expr_type
.done:
    pop rbx
    ret

create_argv_expr:
    ; rdi = index expression
    push rbx
    mov rbx, rdi
    call alloc_expr_node
    cmp qword [parse_error_flag], 0
    jne .done
    mov rdi, rax
    push rax
    call get_expr_ptr
    mov qword [rax], EXPR_ARGV
    mov [rax+8], rbx
    pop rax
    mov rdi, rax
    mov rsi, TYPE_STRING
    call set_expr_type
.done:
    pop rbx
    ret

create_tuple_expr:
    ; rdi = first element index in the pool, rsi = element count
    push rbx
    push r12
    mov rbx, rdi
    mov r12, rsi
    call alloc_expr_node
    cmp qword [parse_error_flag], 0
    jne .done
    mov rdi, rax
    push rax
    call get_expr_ptr
    mov qword [rax], EXPR_TUPLE
    mov [rax+8], rbx
    mov [rax+16], r12
    pop rax
    mov rdi, rax
    mov rsi, TYPE_TUPLE
    call set_expr_type
.done:
    pop r12
    pop rbx
    ret

create_read_file_expr:
    ; rdi = path expression; result is the whole file as a string
    push rbx
    mov rbx, rdi
    call alloc_expr_node
    cmp qword [parse_error_flag], 0
    jne .done
    mov rdi, rax
    push rax
    call get_expr_ptr
    mov qword [rax], EXPR_READ_FILE
    mov [rax+8], rbx
    pop rax
    mov rdi, rax
    mov rsi, TYPE_STRING
    call set_expr_type
.done:
    pop rbx
    ret

create_len_expr:
    ; rdi = array expression
    push rbx
    mov rbx, rdi
    call alloc_expr_node
    cmp qword [parse_error_flag], 0
    jne .done
    mov rdi, rax
    push rax
    call get_expr_ptr
    mov qword [rax], EXPR_LEN
    mov [rax+8], rbx
    pop rax
    mov rdi, rax
    mov rsi, TYPE_INT
    call set_expr_type
.done:
    pop rbx
    ret

create_index_assign_statement:
    ; rdi = array expression, rsi = index expression, rdx = value expression
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov rdi, rbx
    call get_expr_type
    push rax
    mov rdi, r12
    call map_access_type
    pop rcx
    test rax, rax
    js .map_error
    jz .nonmap
    push rax
    mov rdi, r13
    call get_expr_type
    pop rcx
    cmp rax, rcx
    jne .map_error
    jmp .assign_alloc_stmt
.map_error:
    mov rdi, ERR_TYPE_CONFLICT
    call parser_fail_code
    jmp .done
.nonmap:
    mov rax, rcx
    cmp rax, TYPE_INT_ARRAY
    je .assign_container_ok
    cmp rax, TYPE_TUPLE
    je .assign_container_ok
    cmp rax, TYPE_VEC
    je .assign_container_ok
    cmp rax, TYPE_STRUCT_BASE
    jae .assign_struct_ok
    jmp .type_error
.assign_struct_ok:
    mov rdi, r12
    call get_expr_type
    cmp rax, TYPE_STRING
    je .type_error
    jmp .assign_alloc_stmt
.assign_container_ok:
    mov rdi, r12
    call get_expr_type
    cmp rax, TYPE_STRING
    je .type_error
    mov rdi, r13
    call get_expr_type
    cmp rax, TYPE_STRING
    je .type_error
.assign_alloc_stmt:
    call alloc_statement
    cmp qword [parse_error_flag], 0
    jne .done
    mov rdi, rax
    push rax
    call get_stmt_ptr
    mov qword [rax], STMT_INDEX_ASSIGN
    mov [rax+8], rbx
    mov [rax+16], r12
    mov [rax+24], r13
    pop rax
    jmp .done
.type_error:
    mov rdi, ERR_ARRAY_TYPE
    call parser_fail_code
.done:
    pop r13
    pop r12
    pop rbx
    ret


; Builds a fn-value expression for a named function. rdi = fn index.
create_fn_ref_expr:
    push rbx
    mov rbx, rdi
    call alloc_expr_node
    cmp qword [parse_error_flag], 0
    jne .done
    mov rdi, rax
    push rax
    call get_expr_ptr
    mov qword [rax], EXPR_FN_REF
    mov [rax+8], rbx
    pop rax
    mov rdi, rax
    mov rsi, TYPE_FN
    push rax
    call set_expr_type
    pop rax
.done:
    pop rbx
    ret

; await f(x)  ->  thread_finish(thread_start(f, x), f, x)
; Requires std.thread, one argument, and a side-effect-free argument (it is
; evaluated by both calls). The async keyword itself is accepted as a marker.
parse_await_expr:
    push rbx
    push r12
    push r13
    push r14
    push r15
    call next_token
    cmp qword [parse_error_flag], 0
    jne .done
    call parse_factor
    cmp qword [parse_error_flag], 0
    jne .done
    mov r12, rax
    mov rdi, r12
    call get_expr_ptr
    cmp qword [rax], EXPR_CALL
    jne .bad
    mov r14, [rax+8]
    mov r15, [rax+16]
    cmp qword [rax+24], 1
    jne .bad
    lea rdx, [call_arg_pool]
    mov r13, [rdx + r15*8]
    mov rdi, r13
    call get_expr_ptr
    mov rcx, [rax]
    cmp rcx, EXPR_VARIABLE
    je .arg_ok
    cmp rcx, EXPR_NUMBER
    jne .bad
.arg_ok:
    lea rdi, [name_thread_start]
    call find_function
    cmp rax, -1
    je .bad
    mov rbx, rax
    lea rdi, [name_thread_finish]
    call find_function
    cmp rax, -1
    je .bad
    mov [await_finish_fn], rax
    mov rdi, r14
    call create_fn_ref_expr
    cmp qword [parse_error_flag], 0
    jne .done
    mov r14, rax
    mov rcx, [call_arg_count]
    lea rdx, [call_arg_pool]
    mov [rdx + rcx*8], r14
    mov [rdx + rcx*8 + 8], r13
    add qword [call_arg_count], 2
    mov rax, [call_arg_count]
    mov [checked_program_call_arg_count], rax
    mov rdi, rbx
    mov rsi, rcx
    mov rdx, 2
    call create_call_expr
    cmp qword [parse_error_flag], 0
    jne .done
    mov r12, rax
    mov rcx, [call_arg_count]
    lea rdx, [call_arg_pool]
    mov [rdx + rcx*8], r12
    mov [rdx + rcx*8 + 8], r14
    mov [rdx + rcx*8 + 16], r13
    add qword [call_arg_count], 3
    mov rax, [call_arg_count]
    mov [checked_program_call_arg_count], rax
    mov rdi, [await_finish_fn]
    mov rsi, rcx
    mov rdx, 3
    call create_call_expr
    jmp .done
.bad:
    call parser_fail
.done:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

create_call_expr:
    ; rdi = function index, rsi = argument start index, rdx = argument count
    push rbx
    push r12
    push r13
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    call alloc_expr_node
    cmp qword [parse_error_flag], 0
    jne .done
    mov rdi, rax
    push rax
    call get_expr_ptr
    mov qword [rax], EXPR_CALL
    mov [rax+8], rbx
    mov [rax+16], r12
    mov [rax+24], r13
    pop rax

    ; Propagate known argument types into the callee's parameters. Void has no
    ; type annotations, so this is how `len(t)` inside a function learns that `t`
    ; is a string (otherwise it would read the array length header).
    push rax
    cmp byte [function_external+rbx],0
    jne .param_type_done
    xor rcx, rcx
.param_type_loop:
    cmp rcx, r13
    jae .param_type_done
    lea rdx, [function_param_starts]
    mov rdx, [rdx + rbx*8]
    add rdx, rcx
    lea rsi, [function_param_slot_pool]
    mov rsi, [rsi + rdx*8]
    lea rdx, [call_arg_pool]
    mov rdi, r12
    add rdi, rcx
    mov rdi, [rdx + rdi*8]              ; argument expression
    cmp rsi,2048
    jae .param_type_next
    cmp qword [symbol_extent+rsi*8],0
    je .arg_extent_ok
    push rdi
    push rsi
    push rcx
    call array_extent
    pop rcx
    pop rsi
    pop rdi
    cmp rax,[symbol_extent+rsi*8]
    je .arg_extent_ok
    mov edi,ERR_ARG_TYPE
    call parser_fail_code
    pop rax
    jmp .done
.arg_extent_ok:
    push rcx
    call get_expr_type
    pop rcx
    cmp rax, 0
    je .param_type_next
    cmp rsi, 0
    jl .param_type_next
    lea rdx, [symbol_type]
    mov r8, [rdx + rsi*8]
    test r8, r8
    jz .param_set_type
    lea r9, [symbol_annotated]
    cmp byte [r9 + rsi], 0
    je .param_type_next
    cmp r8, rax
    je .param_type_next
    push rcx
    mov rsi,r8
    call convert_integer
    pop rcx
    cmp rax,-1
    je .wrong_arg
    lea rdx,[r12+rcx]
    mov [call_arg_pool+rdx*8],rax
    jmp .param_type_next
.wrong_arg:
    mov rdi, ERR_ARG_TYPE
    call parser_fail_code
    pop rax
    jmp .done
.param_set_type:
    mov [rdx + rsi*8], rax
.param_type_next:
    inc rcx
    jmp .param_type_loop
.param_type_done:
    pop rax                          ; rax = call expression index
    lea rcx, [function_return_type]
    mov rsi, [rcx + rbx*8]
    test rsi, rsi
    jnz .call_type_apply
    ; unknown return type: adopt the first argument's type (covers `return s`)
    cmp r13, 0
    jle .done
    push rax
    lea rcx, [call_arg_pool]
    mov rdi, [rcx + r12*8]
    call get_expr_type
    mov rsi, rax
    pop rax
    test rsi, rsi
    jz .done
.call_type_apply:
    mov rdi, rax
    push rsi
    call set_expr_type
    pop rsi
.done:
    pop r13
    pop r12
    pop rbx
    ret

; Postfix `?` on a Result-typed expression: unwrap or propagate.
maybe_try:
    push rbx
    mov rbx, rdi
    cmp byte [current_token], TOKEN_QUESTION
    jne .done
    mov rdi, rbx
    call get_expr_type
    cmp rax, TYPE_RESULT
    je .accept_try
    ; forward reference: the function's return type is resolved after parsing
    mov rdi, rbx
    call get_expr_ptr
    cmp qword [rax], EXPR_CALL
    jne .not_try
.accept_try:
    call next_token
    call alloc_expr_node
    cmp qword [parse_error_flag], 0
    jne .done
    mov rdi, rax
    push rax
    call get_expr_ptr
    mov qword [rax], EXPR_TRY
    mov [rax+8], rbx
    pop rax
    mov rdi, rax
    mov rsi, TYPE_INT
    call set_expr_type
    jmp .done
.not_try:
    mov rax, rbx
.done:
    pop rbx
    ret

; After a primary expression, index [i] and field .f suffixes can chain arbitrarily.
; rdi = the primary expression index; returns the resulting expression index.
maybe_index:
    push rbx
    push r12
    push r13
    mov rbx, rdi
.post_loop:
    cmp byte [current_token], TOKEN_LBRACKET
    je .do_index
    cmp byte [current_token], TOKEN_DOT
    je .do_field
    cmp byte [current_token], TOKEN_AS
    je .do_as
    cmp byte [current_token], TOKEN_LPAREN
    je .do_indirect_call
.post_stop:
    mov rax, rbx
    jmp .done
.do_indirect_call:
    call parse_indirect_call_args
    cmp qword [parse_error_flag], 0
    jne .done
    mov r12, rdx                          ; arg_start
    mov r13, rax                          ; arg_count
    call alloc_expr_node
    cmp qword [parse_error_flag], 0
    jne .done
    mov rdi, rax
    push rax
    call get_expr_ptr
    mov qword [rax], EXPR_INDIRECT_CALL
    mov [rax+8], rbx
    mov [rax+16], r12
    mov [rax+24], r13
    pop rbx
    jmp .post_loop
.do_as:
    call next_token                       ; past 'as'
    call parse_type_annotation
    cmp qword [parse_error_flag], 0
    jne .done
    mov r12, rax                          ; target type
    mov rdi,rbx
    mov rsi,r12
    call convert_integer
    cmp rax,-1
    je .other_cast
    mov rbx,rax
    jmp .post_loop
.other_cast:
    cmp r12,TYPE_I8
    jb .not_fixed
    cmp r12,TYPE_U64
    jbe .invalid_width
.not_fixed:
    cmp r12, TYPE_INT
    je .as_to_int
    cmp r12, TYPE_FLOAT
    je .as_to_float
    mov rdi, rbx
    mov rsi, r12
    call set_expr_type
    jmp .post_loop
.invalid_width:
    mov edi,ERR_TYPE_CONFLICT
    call parser_fail_code
    jmp .done
.as_to_int:
    call alloc_expr_node
    cmp qword [parse_error_flag], 0
    jne .done
    mov rdi, rax
    push rax
    call get_expr_ptr
    mov qword [rax], EXPR_TO_INT
    mov [rax+8], rbx
    pop rbx
    mov rdi, rbx
    mov rsi, TYPE_INT
    call set_expr_type
    jmp .post_loop
.as_to_float:
    call alloc_expr_node
    cmp qword [parse_error_flag], 0
    jne .done
    mov rdi, rax
    push rax
    call get_expr_ptr
    mov qword [rax], EXPR_TO_FLOAT
    mov [rax+8], rbx
    pop rbx
    mov rdi, rbx
    mov rsi, TYPE_FLOAT
    call set_expr_type
    jmp .post_loop
.do_index:
    call next_token
    call parse_expression
    cmp qword [parse_error_flag], 0
    jne .done
    mov r12, rax                          ; start or index expr
    cmp byte [current_token], TOKEN_DOT
    je .do_slice
    cmp byte [current_token], TOKEN_RBRACKET
    jne .error
    call next_token
    mov rsi, r12
    mov rdi, rbx
    call create_index_expr
    cmp qword [parse_error_flag], 0
    jne .done
    mov rbx, rax
    jmp .post_loop
.do_slice:
    call next_token                       ; past first '.'
    cmp byte [current_token], TOKEN_DOT
    jne .error
    call next_token                       ; past second '.'
    call parse_expression
    cmp qword [parse_error_flag], 0
    jne .done
    mov r13, rax                          ; end expr
    cmp byte [current_token], TOKEN_RBRACKET
    jne .error
    call next_token
    call alloc_expr_node
    cmp qword [parse_error_flag], 0
    jne .done
    mov rdi, rax
    push rax
    call get_expr_ptr
    mov qword [rax], EXPR_SLICE
    mov [rax+8], rbx
    mov [rax+16], r12
    mov [rax+24], r13
    ; Determine slice result type: string -> string, array/vec -> array
    mov rdi, rbx
    call get_expr_type
    mov rsi, TYPE_INT_ARRAY
    cmp rax, TYPE_STRING
    jne .slice_set_type
    mov rsi, TYPE_STRING
.slice_set_type:
    pop rbx
    mov rdi, rbx
    call set_expr_type
    jmp .post_loop
.do_field:
    mov rdi, rbx
    call get_expr_type
    cmp rax, TYPE_DLL
    je .do_dll_call
    cmp rax, TYPE_STRUCT_BASE
    jb .post_stop
    sub rax, TYPE_STRUCT_BASE
    jmp .do_struct_field
.do_dll_call:
    ; dll_expr.ProcName(a0, a1, ...) -> EXPR_DLL_CALL
    call next_token                       ; past '.'
    cmp byte [current_token], TOKEN_IDENT
    jne .error
    lea rdi, [token_text]
    call alloc_string_literal
    cmp qword [parse_error_flag], 0
    jne .done
    mov rdi, rax
    call create_string_expr
    cmp qword [parse_error_flag], 0
    jne .done
    mov r12, rax                          ; proc_name string expr
    call next_token                       ; past ProcName
    cmp byte [current_token], TOKEN_LPAREN
    jne .error
    mov rdi, r12
    call parse_dll_call_args              ; rax = total_count (1+nargs), rdx = pool_start
    cmp qword [parse_error_flag], 0
    jne .done
    mov r12, rdx
    mov r13, rax
    call alloc_expr_node
    cmp qword [parse_error_flag], 0
    jne .done
    mov rdi, rax
    push rax
    call get_expr_ptr
    mov qword [rax], EXPR_DLL_CALL
    mov [rax+8], rbx
    mov [rax+16], r12
    mov [rax+24], r13
    pop rbx
    mov rdi, rbx
    mov rsi, TYPE_INT
    call set_expr_type
    jmp .post_loop
.do_struct_field:
    mov r12, rax                          ; struct index
    call next_token                       ; past '.'
    cmp byte [current_token], TOKEN_IDENT
    jne .error
    mov rdi, r12
    lea rsi, [token_text]
    call find_struct_field                ; rax = field_idx, rdx = field_type
    cmp rax, -1
    je .try_struct_method
    mov r12, rax                          ; field_idx
    mov r13, rdx                          ; field_type
    call next_token                       ; past field name
    mov qword [token_number_decimals], 0
    mov rdi, r12
    call create_number_expr
    cmp qword [parse_error_flag], 0
    jne .done
    mov rsi, rax
    mov rdi, rbx
    call create_index_expr
    cmp qword [parse_error_flag], 0
    jne .done
    mov rbx, rax
    mov rdi, rax
    mov rsi, r13
    call set_expr_type
    jmp .post_loop
.try_struct_method:
    mov rdi, r12
    lea rsi, [token_text]
    call build_method_name
    lea rdi, [method_mangle_buf]
    call find_function
    cmp rax, -1
    jne .struct_method_ok
    mov rdi, ERR_UNKNOWN_FIELD
    call parser_fail_code
    jmp .done
.struct_method_ok:
    mov r12, rax                          ; fn_idx
    mov rdi, r12
    call check_function_visibility
    cmp qword [parse_error_flag], 0
    jne .done
    call next_token                       ; past method name
    cmp byte [current_token], TOKEN_LPAREN
    jne .error
    mov rdi, r12
    mov rsi, rbx
    call parse_method_call_args
    cmp qword [parse_error_flag], 0
    jne .done
    mov rdi, r12
    mov rsi, rdx
    mov rdx, rax
    call create_call_expr
    cmp qword [parse_error_flag], 0
    jne .done
    mov rbx, rax
    jmp .post_loop
.error:
    call parser_fail
.done:
    pop r13
    pop r12
    pop rbx
    ret

; ==================== Expression Parser ====================

parse_factor:
    mov al, [current_token]
    cmp al, TOKEN_NUMBER
    je .number
    cmp al,TOKEN_INTERPOLATE
    je parse_interpolation
    cmp al, TOKEN_STRING
    je .string
    cmp al, TOKEN_IDENT
    je .ident
    cmp al, TOKEN_FN
    je .closure_lit
    cmp al, TOKEN_TRUE
    je .true_lit
    cmp al, TOKEN_FALSE
    je .false_lit
    cmp al, TOKEN_LPAREN
    je .paren
    cmp al, TOKEN_MINUS
    je .unary_minus
    cmp al, TOKEN_AWAIT
    je .await_primary
    cmp al, TOKEN_NOT
    je .unary_not
    cmp al, TOKEN_BIT_NOT
    je .unary_bit_not
    cmp al, TOKEN_BIT_AND
    je .unary_addr_of
    cmp al, TOKEN_MUL
    je .unary_deref
    cmp al, TOKEN_LBRACKET
    je .array
    cmp al, TOKEN_JSON
    je .json_lit
    cmp al, TOKEN_LBRACE
    je .anon_obj_lit
    jmp parser_fail

.json_lit:
    call parse_json_literal
    ret

.anon_obj_lit:
    call parse_anon_object_literal
    ret

.unary_addr_of:
    call next_token                       ; past '&'
    cmp byte [current_token], TOKEN_IDENT
    jne parser_fail
    lea rdi, [token_text]
    call find_symbol
    cmp rax, -1
    je parser_fail
    push rax
    call next_token                       ; past ident
    call alloc_expr_node
    pop rdx
    cmp qword [parse_error_flag], 0
    jne .done
    mov rdi, rax
    push rax
    push rdx
    call get_expr_ptr
    pop rdx
    mov qword [rax], EXPR_ADDR_OF
    mov [rax+8], rdx
    pop rax
    mov rdi, rax
    mov rsi, TYPE_INT
    push rax
    call set_expr_type
    pop rax
    ret

.unary_deref:
    call next_token                       ; past '*'
    call parse_factor
    cmp qword [parse_error_flag], 0
    jne .done
    push rax
    call alloc_expr_node
    pop rdx
    cmp qword [parse_error_flag], 0
    jne .done
    mov rdi, rax
    push rax
    push rdx
    call get_expr_ptr
    pop rdx
    mov qword [rax], EXPR_DEREF
    mov [rax+8], rdx
    pop rax
    mov rdi, rax
    mov rsi, TYPE_INT
    push rax
    call set_expr_type
    pop rax
    ret

.number:
    mov rdi, [token_number]
    call create_number_expr
    cmp qword [parse_error_flag], 0
    jne .done
    cmp byte [is_char_literal],0
    je .numeric
    mov qword [expr_type+rax*8],TYPE_CHAR
.numeric:
    push rax
    call next_token
    pop rax
    cmp byte [current_token],TOKEN_AS
    jne .done
    mov rdi,rax
    jmp maybe_index
.done:
    ret

.string:
    lea rdi, [token_text]
    call alloc_string_literal
    cmp qword [parse_error_flag], 0
    jne .done
    mov rdi, rax
    call create_string_expr
    cmp qword [parse_error_flag], 0
    jne .done
    push rax
    call next_token
    pop rax
    ret

.ident:
    call copy_current_ident
    call next_token
    ; builtin: len(<array>)
    lea rdi, [stmt_ident]
    lea rsi, [builtin_len_name]
    call str_eq_literal
    test rax, rax
    jz .not_len
    cmp byte [current_token], TOKEN_LPAREN
    jne .not_len
    call next_token
    call parse_expression
    cmp qword [parse_error_flag], 0
    jne .done
    cmp byte [current_token], TOKEN_RPAREN
    jne parser_fail
    push rax
    call next_token
    pop rdi
    call create_len_expr
    ret
.not_len:
    ; builtin: read_file(<path>) -> string
    lea rdi, [stmt_ident]
    lea rsi, [builtin_read_file_name]
    call str_eq_literal
    test rax, rax
    jz .not_read_file
    cmp byte [current_token], TOKEN_LPAREN
    jne .not_read_file
    call next_token
    call parse_expression
    cmp qword [parse_error_flag], 0
    jne .done
    cmp byte [current_token], TOKEN_RPAREN
    jne parser_fail
    push rax
    call next_token
    pop rdi
    call create_read_file_expr
    ret
.not_read_file:
    cmp byte [current_token],TOKEN_LPAREN
    jne .check_argc
    lea rdi,[stmt_ident]
    lea rsi,[builtin_args_name]
    call str_eq_literal
    test eax,eax
    jz .check_copy
    call next_token
    cmp byte [current_token],TOKEN_RPAREN
    jne parser_fail
    call next_token
    xor edi,edi
    mov esi,EXPR_ARGS
    mov edx,TYPE_STR_ARRAY
    call create_unary_call_expr
    mov rdi,rax
    jmp maybe_index
.check_copy:
    lea rdi,[stmt_ident]
    lea rsi,[builtin_copy_name]
    call str_eq_literal
    test eax,eax
    jz .check_argc
    call next_token
    call parse_expression
    cmp qword [parse_error_flag],0
    jne .done
    cmp byte [current_token],TOKEN_RPAREN
    jne parser_fail
    push rax
    call next_token
    pop rdi
    call get_expr_type
    cmp rax,TYPE_VEC
    jne .check_copy_type
    mov eax,TYPE_INT_ARRAY
.check_copy_type:
    cmp rax,TYPE_INT_ARRAY
    je .make_copy
    cmp rax,TYPE_STR_ARRAY
    je .make_copy
    cmp rax,TYPE_STRING
    je .make_copy
    cmp rax,TYPE_STRUCT_BASE
    jb parser_fail
    cmp rax,TYPE_ENUM_BASE
    jb .make_copy
    cmp rax,TYPE_STRUCT_ARRAY_BASE
    jb parser_fail
.make_copy:
    mov rdx,rax
    mov esi,EXPR_COPY
    call create_unary_call_expr
    mov rdi,rax
    jmp maybe_index
.check_argc:
    ; builtin: argc()
    lea rdi, [stmt_ident]
    lea rsi, [builtin_argc_name]
    call str_eq_literal
    test rax, rax
    jz .not_argc
    cmp byte [current_token], TOKEN_LPAREN
    jne .not_argc
    call next_token
    cmp byte [current_token], TOKEN_RPAREN
    jne parser_fail
    call next_token
    call create_argc_expr
    ret
.not_argc:
    ; builtin: argv(<index>) -> string
    lea rdi, [stmt_ident]
    lea rsi, [builtin_argv_name]
    call str_eq_literal
    test rax, rax
    jz .not_argv
    cmp byte [current_token], TOKEN_LPAREN
    jne .not_argv
    call next_token
    call parse_expression
    cmp qword [parse_error_flag], 0
    jne .done
    cmp byte [current_token], TOKEN_RPAREN
    jne parser_fail
    push rax
    call next_token
    pop rdi
    call create_argv_expr
    ret
.not_argv:
    ; one-argument builtins: to_float, to_int, sqrt, abs
    lea rdi, [stmt_ident]
    lea rsi, [builtin_to_float_name]
    call str_eq_literal
    test rax, rax
    jnz .builtin_to_float
    lea rdi, [stmt_ident]
    lea rsi, [builtin_to_int_name]
    call str_eq_literal
    test rax, rax
    jnz .builtin_to_int
    lea rdi, [stmt_ident]
    lea rsi, [builtin_sqrt_name]
    call str_eq_literal
    test rax, rax
    jnz .builtin_sqrt
    lea rdi, [stmt_ident]
    lea rsi, [builtin_abs_name]
    call str_eq_literal
    test rax, rax
    jnz .builtin_abs
    lea rdi, [stmt_ident]
    lea rsi, [builtin_ok_name]
    call str_eq_literal
    test rax, rax
    jnz .builtin_ok
    lea rdi, [stmt_ident]
    lea rsi, [builtin_err_name]
    call str_eq_literal
    test rax, rax
    jnz .builtin_err
    lea rdi, [stmt_ident]
    lea rsi, [builtin_is_ok_name]
    call str_eq_literal
    test rax, rax
    jnz .builtin_is_ok
    lea rdi, [stmt_ident]
    lea rsi, [builtin_err_code_name]
    call str_eq_literal
    test rax, rax
    jnz .builtin_err_code
    lea rdi, [stmt_ident]
    lea rsi, [builtin_map_name]
    call str_eq_literal
    test rax, rax
    jnz .builtin_map
    lea rdi, [stmt_ident]
    lea rsi, [builtin_has_name]
    call str_eq_literal
    test rax, rax
    jnz .builtin_has
    lea rdi, [stmt_ident]
    lea rsi, [builtin_read_line_name]
    call str_eq_literal
    test rax, rax
    jnz .builtin_read_line
    lea rdi,[stmt_ident]
    lea rsi,[typename_list]
    call str_eq_literal
    test eax,eax
    jnz .builtin_vec
    lea rdi, [stmt_ident]
    lea rsi, [builtin_vec_name]
    call str_eq_literal
    test rax, rax
    jnz .builtin_vec
    lea rdi, [stmt_ident]
    lea rsi, [builtin_push_name]
    call str_eq_literal
    test rax, rax
    jnz .builtin_push
    lea rdi, [stmt_ident]
    lea rsi, [builtin_pop_name]
    call str_eq_literal
    test rax, rax
    jnz .builtin_pop
    lea rdi, [stmt_ident]
    lea rsi, [builtin_free_name]
    call str_eq_literal
    test rax, rax
    jnz .builtin_free
    lea rdi, [stmt_ident]
    lea rsi, [builtin_char_at_name]
    call str_eq_literal
    test rax, rax
    jnz .builtin_char_at
    lea rdi, [stmt_ident]
    lea rsi, [builtin_int_to_str_name]
    call str_eq_literal
    test rax, rax
    jnz .builtin_int_to_str
    lea rdi, [stmt_ident]
    lea rsi, [builtin_str_find_name]
    call str_eq_literal
    test rax, rax
    jnz .builtin_str_find
    jmp .not_builtin_unary
.builtin_to_float:
    mov rdi, EXPR_TO_FLOAT
    mov rsi, TYPE_FLOAT
    jmp .builtin_unary_parse
.builtin_to_int:
    mov rdi, EXPR_TO_INT
    mov rsi, TYPE_INT
    jmp .builtin_unary_parse
.builtin_sqrt:
    mov rdi, EXPR_SQRT
    mov rsi, TYPE_FLOAT
    jmp .builtin_unary_parse
.builtin_read_line:
    cmp byte [current_token], TOKEN_LPAREN
    jne .not_builtin_unary
    call next_token
    cmp byte [current_token], TOKEN_RPAREN
    jne .builtin_map_fail
    call next_token
    call alloc_expr_node
    cmp qword [parse_error_flag], 0
    jne .done
    mov rdi, rax
    push rax
    call get_expr_ptr
    mov qword [rax], EXPR_READ_LINE
    pop rax
    mov rdi, rax
    mov rsi, TYPE_STRING
    call set_expr_type
    ret

.builtin_map:
    cmp byte [current_token], TOKEN_LPAREN
    jne .not_builtin_unary
    call next_token
    cmp byte [current_token], TOKEN_RPAREN
    jne .builtin_map_fail
    call next_token
    call alloc_expr_node
    cmp qword [parse_error_flag], 0
    jne .done
    mov rdi, rax
    push rax
    call get_expr_ptr
    mov qword [rax], EXPR_MAP_NEW
    pop rax
    mov rdi, rax
    mov rsi, TYPE_MAP
    call set_expr_type
    ret
.builtin_map_fail:
    call parser_fail
    ret

.builtin_vec:
    cmp byte [current_token], TOKEN_LPAREN
    jne .not_builtin_unary
    push rbx
    mov rbx, -1
    call next_token
    cmp byte [current_token], TOKEN_RPAREN
    je .builtin_vec_create
    call parse_expression
    cmp qword [parse_error_flag], 0
    jne .builtin_vec_err
    mov rbx, rax
    cmp byte [current_token], TOKEN_RPAREN
    jne .builtin_vec_fail
.builtin_vec_create:
    call next_token
    call alloc_expr_node
    cmp qword [parse_error_flag], 0
    jne .builtin_vec_err
    mov rdi, rax
    push rax
    call get_expr_ptr
    mov qword [rax], EXPR_VEC_NEW
    mov [rax+8], rbx
    pop rax
    mov rdi, rax
    mov rsi, TYPE_VEC
    call set_expr_type
    pop rbx
    ret
.builtin_vec_fail:
    call parser_fail
.builtin_vec_err:
    pop rbx
    ret

.builtin_push:
    cmp byte [current_token], TOKEN_LPAREN
    jne .not_builtin_unary
    push rbx
    push r12
    call next_token
    call parse_expression
    cmp qword [parse_error_flag], 0
    jne .builtin_push_done
    mov rbx, rax
    cmp byte [current_token], TOKEN_COMMA
    jne .builtin_push_fail
    call next_token
    call parse_expression
    cmp qword [parse_error_flag], 0
    jne .builtin_push_done
    mov r12, rax
    cmp byte [current_token], TOKEN_RPAREN
    jne .builtin_push_fail
    call next_token
    call record_vec_push
    call alloc_expr_node
    cmp qword [parse_error_flag], 0
    jne .builtin_push_done
    mov rdi, rax
    push rax
    call get_expr_ptr
    mov qword [rax], EXPR_VEC_PUSH
    mov [rax+8], rbx
    mov [rax+16], r12
    pop rax
    mov rdi, rax
    mov rsi, TYPE_INT
    call set_expr_type
    jmp .builtin_push_done
.builtin_push_fail:
    call parser_fail
.builtin_push_done:
    pop r12
    pop rbx
    ret

.builtin_pop:
    cmp byte [current_token], TOKEN_LPAREN
    jne .not_builtin_unary
    push rbx
    call next_token
    call parse_expression
    cmp qword [parse_error_flag], 0
    jne .builtin_pop_done
    mov rbx, rax
    call check_list_receiver
    cmp qword [parse_error_flag],0
    jne .builtin_pop_done
    cmp byte [current_token], TOKEN_RPAREN
    jne .builtin_pop_fail
    call next_token
    call alloc_expr_node
    cmp qword [parse_error_flag], 0
    jne .builtin_pop_done
    mov rdi, rax
    push rax
    call get_expr_ptr
    mov qword [rax], EXPR_VEC_POP
    mov [rax+8], rbx
    pop rax
    mov rdi, rax
    mov rsi, TYPE_INT
    call set_expr_type
    jmp .builtin_pop_done
.builtin_pop_fail:
    call parser_fail
.builtin_pop_done:
    pop rbx
    ret

.builtin_free:
    mov rdi, EXPR_FREE
    mov rsi, TYPE_INT
    jmp .builtin_unary_parse

.builtin_int_to_str:
    mov rdi, EXPR_INT_TO_STR
    mov rsi, TYPE_STRING
    jmp .builtin_unary_parse

.builtin_char_at:
    cmp byte [current_token], TOKEN_LPAREN
    jne .not_builtin_unary
    push rbx
    push r12
    call next_token
    call parse_expression
    cmp qword [parse_error_flag], 0
    jne .builtin_ca_done
    mov rbx, rax
    cmp byte [current_token], TOKEN_COMMA
    jne .builtin_ca_fail
    call next_token
    call parse_expression
    cmp qword [parse_error_flag], 0
    jne .builtin_ca_done
    mov r12, rax
    cmp byte [current_token], TOKEN_RPAREN
    jne .builtin_ca_fail
    call next_token
    call alloc_expr_node
    cmp qword [parse_error_flag], 0
    jne .builtin_ca_done
    mov rdi, rax
    push rax
    call get_expr_ptr
    mov qword [rax], EXPR_CHAR_AT
    mov [rax+8], rbx
    mov [rax+16], r12
    pop rax
    mov rdi, rax
    mov rsi, TYPE_INT
    call set_expr_type
    jmp .builtin_ca_done
.builtin_ca_fail:
    call parser_fail
.builtin_ca_done:
    pop r12
    pop rbx
    ret

.builtin_str_find:
    cmp byte [current_token], TOKEN_LPAREN
    jne .not_builtin_unary
    push rbx
    push r12
    call next_token
    call parse_expression
    cmp qword [parse_error_flag], 0
    jne .builtin_sf_done
    mov rbx, rax
    cmp byte [current_token], TOKEN_COMMA
    jne .builtin_sf_fail
    call next_token
    call parse_expression
    cmp qword [parse_error_flag], 0
    jne .builtin_sf_done
    mov r12, rax
    cmp byte [current_token], TOKEN_RPAREN
    jne .builtin_sf_fail
    call next_token
    call alloc_expr_node
    cmp qword [parse_error_flag], 0
    jne .builtin_sf_done
    mov rdi, rax
    push rax
    call get_expr_ptr
    mov qword [rax], EXPR_STR_FIND
    mov [rax+8], rbx
    mov [rax+16], r12
    pop rax
    mov rdi, rax
    mov rsi, TYPE_INT
    call set_expr_type
    jmp .builtin_sf_done
.builtin_sf_fail:
    call parser_fail
.builtin_sf_done:
    pop r12
    pop rbx
    ret

.builtin_has:
    cmp byte [current_token], TOKEN_LPAREN
    jne .not_builtin_unary
    call next_token
    call parse_expression
    cmp qword [parse_error_flag], 0
    jne .done
    mov rbx, rax
    cmp byte [current_token], TOKEN_COMMA
    jne .builtin_map_fail
    call next_token
    call parse_expression
    cmp qword [parse_error_flag], 0
    jne .done
    mov r12, rax
    cmp byte [current_token], TOKEN_RPAREN
    jne .builtin_map_fail
    call next_token
    mov rdi, rbx
    call get_expr_type
    mov rdi, r12
    call map_access_type
    test rax, rax
    jg .has_valid
    mov rdi, ERR_TYPE_CONFLICT
    call parser_fail_code
    jmp .done
.has_valid:
    call alloc_expr_node
    cmp qword [parse_error_flag], 0
    jne .done
    mov rdi, rax
    push rax
    call get_expr_ptr
    mov qword [rax], EXPR_MAP_HAS
    mov [rax+8], rbx
    mov [rax+16], r12
    pop rax
    mov rdi, rax
    mov rsi, TYPE_INT
    call set_expr_type
    ret

.builtin_ok:
    mov rdi, EXPR_OK
    mov rsi, TYPE_RESULT
    jmp .builtin_unary_parse
.builtin_err:
    mov rdi, EXPR_ERR
    mov rsi, TYPE_RESULT
    jmp .builtin_unary_parse
.builtin_is_ok:
    mov rdi, EXPR_IS_OK
    mov rsi, TYPE_INT
    jmp .builtin_unary_parse
.builtin_err_code:
    mov rdi, EXPR_ERROR_STATUS
    mov rsi, TYPE_INT
    jmp .builtin_unary_parse
.builtin_abs:
    mov rdi, EXPR_ABS
    mov rsi, TYPE_INT
.builtin_unary_parse:
    ; the operand parser may clobber r12/r13, so keep kind/type on the stack
    push rdi
    push rsi
    cmp byte [current_token], TOKEN_LPAREN
    jne .builtin_unary_abort
    call next_token
    call parse_expression
    cmp qword [parse_error_flag], 0
    jne .builtin_unary_abort2
    cmp byte [current_token], TOKEN_RPAREN
    jne .builtin_unary_fail
    push rax
    call next_token
    pop rdi
    pop rdx
    pop rsi
    call create_unary_call_expr
    ret
.builtin_unary_fail:
    call parser_fail
.builtin_unary_abort2:
    pop rdx
    pop rsi
    pop rax
    mov rax, 0
    jmp .done
.builtin_unary_abort:
    pop rsi
    pop rdi
.not_builtin_unary:
    ; sizeof(T) / alignof(T) compile-time constants
    lea rdi, [stmt_ident]
    lea rsi, [builtin_sizeof_name]
    call str_eq_literal
    test rax, rax
    jnz .parse_sizeof
    lea rdi, [stmt_ident]
    lea rsi, [builtin_alignof_name]
    call str_eq_literal
    test rax, rax
    jnz .parse_alignof
    lea rdi, [stmt_ident]
    lea rsi, [builtin_va_count_name]
    call str_eq_literal
    test rax, rax
    jnz .parse_va_count
    lea rdi, [stmt_ident]
    lea rsi, [builtin_va_arg_name]
    call str_eq_literal
    test rax, rax
    jnz .parse_va_arg
    cmp byte [current_token], TOKEN_LPAREN
    je .call_direct
    jmp .after_sizeof_check
.parse_va_count:
    cmp byte [current_token], TOKEN_LPAREN
    jne .after_sizeof_check
    call next_token
    cmp byte [current_token], TOKEN_RPAREN
    jne parser_fail
    call next_token
    lea rdi, [va_sym_name]
    call find_symbol
    cmp rax, -1
    je parser_fail
    mov rdi, rax
    call create_variable_expr
    cmp qword [parse_error_flag], 0
    jne .done
    mov rdi, rax
    mov rsi, EXPR_LEN
    mov rdx, TYPE_INT
    call create_unary_call_expr
    ret
.parse_va_arg:
    cmp byte [current_token], TOKEN_LPAREN
    jne .after_sizeof_check
    call next_token
    call parse_expression
    cmp qword [parse_error_flag], 0
    jne .done
    push rax
    cmp byte [current_token], TOKEN_RPAREN
    jne .va_arg_pop_err
    call next_token
    lea rdi, [va_sym_name]
    call find_symbol
    cmp rax, -1
    je .va_arg_pop_err
    mov rdi, rax
    call create_variable_expr
    pop rsi
    cmp qword [parse_error_flag], 0
    jne .done
    mov rdi, rax
    call create_index_expr
    ret
.va_arg_pop_err:
    pop rax
    jmp parser_fail
.parse_sizeof:
    cmp byte [current_token], TOKEN_LPAREN
    jne .after_sizeof_check
    call next_token                       ; past '('
    call parse_type_annotation
    cmp qword [parse_error_flag], 0
    jne .done
    push rax                              ; type
    cmp byte [current_token], TOKEN_RPAREN
    jne .sizeof_pop_err
    call next_token                       ; past ')'
    pop rax
    mov rdi, 8
    cmp rax,TYPE_I8
    jb .sizeof_emit
    cmp rax,TYPE_CHAR
    ja .size_struct
    movzx edi,byte [integer_sizes+rax-TYPE_I8]
    jmp .sizeof_emit
.size_struct:
    cmp rax, TYPE_STRUCT_BASE
    jb .sizeof_emit
    cmp rax, TYPE_ENUM_BASE
    jae .sizeof_emit
    sub rax, TYPE_STRUCT_BASE
    cmp byte [struct_is_union + rax], 0
    jne .sizeof_min8
    lea rcx, [struct_field_count]
    mov rdi, [rcx + rax*8]
    test rdi, rdi
    jz .sizeof_min8
    shl rdi, 3
    jmp .sizeof_emit
.sizeof_min8:
    mov rdi, 8
.sizeof_emit:
    mov qword [token_number_decimals], 0
    call create_number_expr
    ret
.sizeof_pop_err:
    pop rax
    jmp parser_fail
.parse_alignof:
    cmp byte [current_token], TOKEN_LPAREN
    jne .after_sizeof_check
    call next_token
    call parse_type_annotation
    cmp qword [parse_error_flag], 0
    jne .done
    cmp byte [current_token], TOKEN_RPAREN
    jne parser_fail
    push rax
    call next_token
    pop rax
    mov edi,8
    cmp rax,TYPE_I8
    jb .sizeof_emit
    cmp rax,TYPE_CHAR
    ja .sizeof_emit
    movzx edi,byte [integer_sizes+rax-TYPE_I8]
    jmp .sizeof_emit
.after_sizeof_check:
    cmp byte [current_token], TOKEN_LPAREN
    je .call_direct
    cmp byte [current_token], TOKEN_LT
    je .maybe_generic_use
    cmp byte [current_token], TOKEN_LBRACE
    je .maybe_struct_lit
    cmp byte [current_token], TOKEN_DOT
    je .ident_dot_expr
    lea rdi, [stmt_ident]
    call find_symbol
    cmp rax, -1
    jne .ident_var_found
    ; Try capturing from enclosing function if inside a closure
    lea rdi, [stmt_ident]
    call resolve_captured_var
    cmp rax, -1
    jne .ident_post
    ; Try bare function reference (fn value)
    lea rdi, [stmt_ident]
    call find_function
    cmp rax, -1
    jne .bare_fn_found
    mov rdi, ERR_UNDEF_VAR
    jmp parser_fail_code
.bare_fn_found:
    push rax
    mov rdi, rax
    call check_function_visibility
    pop rax
    cmp qword [parse_error_flag], 0
    jne .done
    push rax
    call alloc_expr_node
    pop rdx
    cmp qword [parse_error_flag], 0
    jne .done
    mov rdi, rax
    push rax
    push rdx
    call get_expr_ptr
    pop rdx
    mov qword [rax], EXPR_FN_REF
    mov [rax+8], rdx
    pop rax
    mov rdi, rax
    mov rsi, TYPE_FN
    push rax
    call set_expr_type
    pop rax
    ret
.ident_var_found:
    mov rdi, rax
    call create_variable_expr
    cmp qword [parse_error_flag], 0
    jne .done
.ident_post:
    mov rdi, rax
    call maybe_index
    cmp qword [parse_error_flag], 0
    jne .done
    mov rdi, rax
    call maybe_try
    ret

.closure_lit:
    call parse_closure_expr
    ret

.maybe_struct_lit:
    ; StructName { field: expr, ... }
    lea rdi, [stmt_ident]
    call find_struct
    cmp rax, -1
    jne .parse_struct_lit
    ; Not a struct name: might be `if x { ... }` where x is a variable before `{`!
    lea rdi, [stmt_ident]
    call find_symbol
    cmp rax, -1
    jne .ident_var_found
    lea rdi, [stmt_ident]
    call resolve_captured_var
    cmp rax, -1
    jne .ident_post
    jmp parser_fail

.maybe_generic_use:
    ; Could be GenericStruct<T> { ... }, generic_fn<T>(...), OR normal `x < y` comparison!
    lea rdi, [stmt_ident]
    call find_generic_struct
    cmp rax, -1
    jne .use_generic_struct_lit
    lea rdi, [stmt_ident]
    call find_generic_fn
    cmp rax, -1
    jne .use_generic_fn_explicit
    ; Not a generic name -> normal variable followed by `<` operator!
    lea rdi, [stmt_ident]
    call find_symbol
    cmp rax, -1
    jne .ident_var_found
    lea rdi, [stmt_ident]
    call resolve_captured_var
    cmp rax, -1
    jne .ident_post
    jmp parser_fail
.use_generic_struct_lit:
    push rax
    call parse_generic_type_args          ; fills mono_arg_types, rax = count
    pop rdi                               ; gstruct idx
    cmp qword [parse_error_flag], 0
    jne .done
    mov rsi, rax
    call instantiate_generic_struct       ; returns rax = struct_idx
    cmp qword [parse_error_flag], 0
    jne .done
    cmp byte [current_token], TOKEN_LBRACE
    jne parser_fail
    jmp .parse_struct_lit
.use_generic_fn_explicit:
    push rax
    call parse_generic_type_args          ; fills mono_arg_types, rax = count
    mov [mono_explicit_count], rax
    pop rdi                               ; gfn idx
    cmp qword [parse_error_flag], 0
    jne .done
    cmp byte [current_token], TOKEN_LPAREN
    jne parser_fail
    mov rsi, 1                            ; has_explicit = 1
    call parse_generic_fn_call_expr
    cmp qword [parse_error_flag], 0
    jne .done
    mov rdi, rax
    call maybe_index
    ret

.parse_struct_lit:
    push rbx
    push r12
    push r13
    push r14
    mov r12, rax                          ; struct index
    lea rcx, [struct_field_count]
    mov r13, [rcx + r12*8]                ; field count
    cmp byte [struct_is_union + r12], 0
    je .slit_have_cnt
    mov r13, 1                            ; union occupies 1 slot (8 bytes)
.slit_have_cnt:
    ; Initialize struct_lit_vals[0..r13-1] = -1
    xor rcx, rcx
    lea rdx, [struct_lit_vals]
.slit_init:
    cmp rcx, r13
    jae .slit_init_done
    mov qword [rdx + rcx*8], -1
    inc rcx
    jmp .slit_init
.slit_init_done:
    call next_token                       ; past '{'
.slit_loop:
    cmp byte [current_token], TOKEN_RBRACE
    je .slit_build
    cmp byte [current_token], TOKEN_EOF
    je .slit_err
    cmp byte [current_token], TOKEN_IDENT
    jne .slit_err
    mov rdi, r12
    lea rsi, [token_text]
    call find_struct_field                ; rax = field_idx
    cmp rax, -1
    je .slit_err
    mov r14, rax
    call next_token                       ; past field name
    cmp byte [current_token], TOKEN_COLON
    jne .slit_err
    call next_token                       ; past ':'
    push r12
    push r13
    push r14
    call parse_expression
    pop r14
    pop r13
    pop r12
    cmp qword [parse_error_flag], 0
    jne .slit_done
    lea rdx, [struct_lit_vals]
    mov [rdx + r14*8], rax
    cmp byte [current_token], TOKEN_COMMA
    jne .slit_loop
    call next_token
    jmp .slit_loop
.slit_build:
    call next_token                       ; past '}'
    ; Copy struct_lit_vals[0..r13-1] into array_item_pool
    mov rbx, [array_item_count]
    xor r14, r14
.slit_copy:
    cmp r14, r13
    jae .slit_alloc
    lea rdx, [struct_lit_vals]
    mov rax, [rdx + r14*8]
    cmp rax, -1
    jne .slit_have_val
    mov qword [token_number_decimals], 0
    xor rdi, rdi
    push rbx
    push r12
    push r13
    push r14
    call create_number_expr
    pop r14
    pop r13
    pop r12
    pop rbx
    cmp qword [parse_error_flag], 0
    jne .slit_done
.slit_have_val:
    mov rcx, [array_item_count]
    cmp rcx, 8192
    jge .slit_err
    lea rdx, [array_item_pool]
    mov [rdx + rcx*8], rax
    inc qword [array_item_count]
    mov rax, [array_item_count]
    mov [checked_program_array_pool_count], rax
    inc r14
    jmp .slit_copy
.slit_alloc:
    call alloc_expr_node
    cmp qword [parse_error_flag], 0
    jne .slit_done
    mov rdi, rax
    push rax
    call get_expr_ptr
    mov qword [rax], EXPR_TUPLE
    mov [rax+8], rbx
    mov [rax+16], r13
    pop rax
    mov rdi, rax
    mov rsi, r12
    add rsi, TYPE_STRUCT_BASE
    call set_expr_type
    jmp .slit_done
.slit_err:
    call parser_fail
.slit_done:
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

.ident_dot_expr:
    ; Check EnumName.Variant[(args...)] first
    lea rdi, [stmt_ident]
    call find_enum
    cmp rax, -1
    je .ident_dot_not_enum
    push rbx
    push r12
    push r13
    push r14
    mov rbx, rax                          ; enum_idx
    call next_token                       ; past '.'
    cmp byte [current_token], TOKEN_IDENT
    jne .ident_dot_enum_err
    mov rdi, rbx
    lea rsi, [token_text]
    call find_enum_variant_idx            ; rax = vidx (or -1), rdx = tag_val
    cmp rax, -1
    je .ident_dot_enum_err
    mov r12, rax                          ; vidx
    mov r13, rdx                          ; tag_val
    call next_token                       ; past variant
    lea rcx, [enum_has_payload]
    cmp byte [rcx + rbx], 0
    jne .ident_dot_payload_enum
    mov qword [token_number_decimals], 0
    mov rdi, r13
    call create_number_expr
    jmp .ident_dot_enum_done
.ident_dot_payload_enum:
    ; Construct heap tuple [tag_val, payload0, payload1, ...]
    ; First collect payload args (if any) on call_arg_stack so nested exprs don't clobber array_item_pool
    mov r14, [call_arg_sp]                ; scratch base
    lea rcx, [enum_var_pcount]
    mov rax, [rcx + r12*8]                ; expected payload count
    test rax, rax
    jz .enum_build_tuple
    cmp byte [current_token], TOKEN_LPAREN
    jne .ident_dot_enum_err
    push rax                              ; save expected count BEFORE next_token
    call next_token                       ; past '('
    xor r12, r12                          ; actual arg count (reuse r12 after checking expected)
.enum_arg_loop:
    push r12
    call parse_expression
    pop r12
    cmp qword [parse_error_flag], 0
    jne .enum_arg_pop_err
    mov rcx, [call_arg_sp]
    cmp rcx, 1024
    jge .enum_arg_pop_err
    mov [call_arg_stack + rcx*8], rax
    inc qword [call_arg_sp]
    inc r12
    cmp byte [current_token], TOKEN_COMMA
    jne .enum_arg_close
    call next_token
    jmp .enum_arg_loop
.enum_arg_close:
    cmp byte [current_token], TOKEN_RPAREN
    jne .enum_arg_pop_err
    call next_token                       ; past ')'
    pop rax                               ; expected count
    cmp r12, rax
    jne .ident_dot_enum_err
    jmp .enum_build_tuple
.enum_arg_pop_err:
    pop rax
    mov [call_arg_sp], r14
    jmp .ident_dot_enum_err
.enum_build_tuple:
    ; Push tag_val expr then all payload exprs into array_item_pool
    mov qword [token_number_decimals], 0
    mov rdi, r13
    call create_number_expr
    cmp qword [parse_error_flag], 0
    jne .enum_tuple_abort
    mov r12, [array_item_count]           ; start index in array_item_pool
    lea rdx, [array_item_pool]
    mov [rdx + r12*8], rax
    inc qword [array_item_count]
    mov r13, [call_arg_sp]
    sub r13, r14                          ; payload count
    xor rcx, rcx
.enum_copy_args:
    cmp rcx, r13
    jae .enum_copy_done
    mov rax, r14
    add rax, rcx
    mov rax, [call_arg_stack + rax*8]
    mov rdi, [array_item_count]
    lea rdx, [array_item_pool]
    mov [rdx + rdi*8], rax
    inc qword [array_item_count]
    inc rcx
    jmp .enum_copy_args
.enum_copy_done:
    mov [call_arg_sp], r14
    mov rax, [array_item_count]
    mov [checked_program_array_pool_count], rax
    call alloc_expr_node
    cmp qword [parse_error_flag], 0
    jne .ident_dot_enum_done
    mov rdi, rax
    push rax
    call get_expr_ptr
    mov qword [rax], EXPR_TUPLE
    mov [rax+8], r12                      ; pool start
    mov rcx, r13
    inc rcx                               ; 1 (tag) + payload count
    mov [rax+16], rcx
    pop rax
    mov rdi, rax
    mov rsi, rbx
    add rsi, TYPE_ENUM_BASE
    push rax
    call set_expr_type
    pop rax
    jmp .ident_dot_enum_done
.enum_tuple_abort:
    mov [call_arg_sp], r14
    jmp .ident_dot_enum_done
.ident_dot_enum_err:
    call parser_fail
    xor rax, rax
.ident_dot_enum_done:
    pop r14
    pop r13
    pop r12
    pop rbx
    ret
.ident_dot_not_enum:
    ; Check mem.read(addr, size)
    lea rdi, [stmt_ident]
    lea rsi, [builtin_mem_name]
    call str_eq_literal
    test rax, rax
    jz .ident_dot_not_mem
    call next_token                       ; past '.'
    cmp byte [current_token], TOKEN_IDENT
    jne parser_fail
    lea rdi, [token_text]
    lea rsi, [builtin_read_name]
    call str_eq_literal
    test rax, rax
    jz parser_fail
    call next_token                       ; past 'read'
    cmp byte [current_token], TOKEN_LPAREN
    jne parser_fail
    call next_token                       ; past '('
    call parse_expression
    cmp qword [parse_error_flag], 0
    jne .done
    push rax                              ; addr expr
    cmp byte [current_token], TOKEN_COMMA
    jne .mem_read_pop_err
    call next_token
    call parse_expression
    cmp qword [parse_error_flag], 0
    jne .mem_read_pop_err
    push rax                              ; size expr
    cmp byte [current_token], TOKEN_RPAREN
    jne .mem_read_pop2_err
    call next_token                       ; past ')'
    call alloc_expr_node
    cmp qword [parse_error_flag], 0
    jne .mem_read_pop2_err
    mov rdi, rax
    push rax
    call get_expr_ptr
    pop rcx
    pop r8                                ; size expr
    pop r9                                ; addr expr
    mov qword [rax], EXPR_MEM_READ
    mov [rax+8], r9
    mov [rax+16], r8
    mov rdi, rcx
    mov rsi, TYPE_INT
    push rcx
    call set_expr_type
    pop rax
    ret
.mem_read_pop2_err:
    pop rax
.mem_read_pop_err:
    pop rax
    jmp parser_fail
.ident_dot_not_mem:
    ; Check DLL.load(path)
    lea rdi, [stmt_ident]
    lea rsi, [builtin_dll_name]
    call str_eq_literal
    test rax, rax
    jz .ident_dot_not_dll
    call next_token                       ; past '.'
    cmp byte [current_token], TOKEN_IDENT
    jne parser_fail
    lea rdi, [token_text]
    lea rsi, [builtin_load_name]
    call str_eq_literal
    test rax, rax
    jz parser_fail
    call next_token                       ; past 'load'
    cmp byte [current_token], TOKEN_LPAREN
    jne parser_fail
    call next_token                       ; past '('
    call parse_expression
    cmp qword [parse_error_flag], 0
    jne .done
    push rax                              ; path expr
    cmp byte [current_token], TOKEN_RPAREN
    jne .dll_load_pop_err
    call next_token                       ; past ')'
    call alloc_expr_node
    pop rdx
    cmp qword [parse_error_flag], 0
    jne .done
    mov rdi, rax
    push rax
    push rdx
    call get_expr_ptr
    pop rdx
    mov qword [rax], EXPR_DLL_LOAD
    mov [rax+8], rdx
    pop rax
    mov rdi, rax
    mov rsi, TYPE_DLL
    push rax
    call set_expr_type
    pop rax
    ret
.dll_load_pop_err:
    pop rax
    jmp parser_fail
.ident_dot_not_dll:
    ; Check variable.field (and chained .field / [idx])
    lea rdi, [stmt_ident]
    call find_symbol
    cmp rax, -1
    je .call_dotted
    mov rdi, rax
    call create_variable_expr
    cmp qword [parse_error_flag], 0
    jne .done
    mov rdi, rax
    call maybe_index
    cmp qword [parse_error_flag], 0
    jne .done
    mov rdi, rax
    call maybe_try
    ret

.write_file_stmt:
    ; write_file(<path>, <data>)  ->  statement
    push rbx
    push r12
    call next_token                       ; past '('
    call parse_expression
    cmp qword [parse_error_flag], 0
    jne .write_file_done
    mov rbx, rax
    cmp byte [current_token], TOKEN_COMMA
    jne .write_file_error
    call next_token
    call parse_expression
    cmp qword [parse_error_flag], 0
    jne .write_file_done
    mov r12, rax
    cmp byte [current_token], TOKEN_RPAREN
    jne .write_file_error
    call next_token
    call alloc_statement
    cmp qword [parse_error_flag], 0
    jne .write_file_done
    mov rdi, rax
    push rax
    call get_stmt_ptr
    mov qword [rax], STMT_WRITE_FILE
    mov [rax+8], rbx
    mov [rax+16], r12
    pop rax
    jmp .write_file_done
.write_bytes_stmt:
    ; write_bytes(<path>, <vec_of_bytes>) -> STMT_WRITE_BYTES
    push rbx
    push r12
    call next_token                       ; past '('
    call parse_expression
    cmp qword [parse_error_flag], 0
    jne .write_file_done
    mov rbx, rax
    cmp byte [current_token], TOKEN_COMMA
    jne .write_file_error
    call next_token
    call parse_expression
    cmp qword [parse_error_flag], 0
    jne .write_file_done
    mov r12, rax
    cmp byte [current_token], TOKEN_RPAREN
    jne .write_file_error
    call next_token
    call alloc_statement
    cmp qword [parse_error_flag], 0
    jne .write_file_done
    mov rdi, rax
    push rax
    call get_stmt_ptr
    mov qword [rax], STMT_WRITE_BYTES
    mov [rax+8], rbx
    mov [rax+16], r12
    pop rax
    jmp .write_file_done
.write_file_error:
    call parser_fail
.write_file_done:
    pop r12
    pop rbx
    ret

.push_stmt:
    push rbx
    push r12
    call next_token
    call parse_expression
    cmp qword [parse_error_flag], 0
    jne .push_stmt_done
    mov rbx, rax
    cmp byte [current_token], TOKEN_COMMA
    jne .push_stmt_err
    call next_token
    call parse_expression
    cmp qword [parse_error_flag], 0
    jne .push_stmt_done
    mov r12, rax
    cmp byte [current_token], TOKEN_RPAREN
    jne .push_stmt_err
    call next_token
    call record_vec_push
    call alloc_expr_node
    cmp qword [parse_error_flag], 0
    jne .push_stmt_done
    mov rdi, rax
    push rax
    call get_expr_ptr
    mov qword [rax], EXPR_VEC_PUSH
    mov [rax+8], rbx
    mov [rax+16], r12
    pop rbx
    call alloc_statement
    cmp qword [parse_error_flag], 0
    jne .push_stmt_done
    mov rdi, rax
    push rax
    call get_stmt_ptr
    mov qword [rax], STMT_EXPR
    mov [rax+8], rbx
    pop rax
    jmp .push_stmt_done
.push_stmt_err:
    call parser_fail
.push_stmt_done:
    pop r12
    pop rbx
    ret

.pop_stmt:
    push rbx
    call next_token
    call parse_expression
    cmp qword [parse_error_flag], 0
    jne .pop_stmt_done
    mov rbx, rax
    cmp byte [current_token], TOKEN_RPAREN
    jne .pop_stmt_err
    call next_token
    call alloc_expr_node
    cmp qword [parse_error_flag], 0
    jne .pop_stmt_done
    mov rdi, rax
    push rax
    call get_expr_ptr
    mov qword [rax], EXPR_VEC_POP
    mov [rax+8], rbx
    pop rbx
    call alloc_statement
    cmp qword [parse_error_flag], 0
    jne .pop_stmt_done
    mov rdi, rax
    push rax
    call get_stmt_ptr
    mov qword [rax], STMT_EXPR
    mov [rax+8], rbx
    pop rax
    jmp .pop_stmt_done
.pop_stmt_err:
    call parser_fail
.pop_stmt_done:
    pop rbx
    ret

.free_stmt:
    push rbx
    call next_token
    call parse_expression
    cmp qword [parse_error_flag], 0
    jne .pop_stmt_done
    mov rbx, rax
    cmp byte [current_token], TOKEN_RPAREN
    jne .pop_stmt_err
    call next_token
    call alloc_expr_node
    cmp qword [parse_error_flag], 0
    jne .pop_stmt_done
    mov rdi, rax
    push rax
    call get_expr_ptr
    mov qword [rax], EXPR_FREE
    mov [rax+8], rbx
    pop rbx
    mov rdi, rbx
    mov rsi, TYPE_INT
    push rbx
    call set_expr_type
    pop rbx
    call alloc_statement
    cmp qword [parse_error_flag], 0
    jne .pop_stmt_done
    mov rdi, rax
    push rax
    call get_stmt_ptr
    mov qword [rax], STMT_EXPR
    mov [rax+8], rbx
    pop rax
    jmp .pop_stmt_done

.index_assign:
    ; <ident>[<expr>] = <expr>
    push rbx
    push r12
    lea rdi, [stmt_ident]
    call find_symbol
    cmp rax, -1
    jne .have_array_symbol
    lea rdi, [stmt_ident]
    call declare_symbol
    cmp qword [parse_error_flag], 0
    jne .index_assign_done
.have_array_symbol:
    mov rdi, rax
    call create_variable_expr
    cmp qword [parse_error_flag], 0
    jne .index_assign_done
    mov rbx, rax
    cmp qword [legacy_depth],0
    jne .mutable
    mov rdi,rbx
    call get_expr_type
    cmp rax,TYPE_INT_ARRAY
    je .immutable
    cmp rax,TYPE_STR_ARRAY
    je .immutable
    cmp rax,TYPE_STRUCT_ARRAY_BASE
    jb .mutable
.immutable:
    mov edi,ERR_IMMUTABLE
    call parser_fail_code
    jmp .index_assign_done
.mutable:
    call next_token
    call parse_expression
    cmp qword [parse_error_flag], 0
    jne .index_assign_done
    mov r12, rax
    cmp byte [current_token], TOKEN_RBRACKET
    jne .index_assign_error
    call next_token
    cmp byte [current_token], TOKEN_ASSIGN
    jne .index_assign_error
    call next_token
    call parse_expression
    cmp qword [parse_error_flag], 0
    jne .index_assign_done
    mov rdx, rax
    mov rsi, r12
    mov rdi, rbx
    call create_index_assign_statement
    jmp .index_assign_done
.index_assign_error:
    call parser_fail
.index_assign_done:
    pop r12
    pop rbx
    ret

.call_direct:
    lea rdi, [stmt_ident]
    call find_function
    cmp rax, -1
    je .call_direct_try_generic
    push rax
    mov rdi, rax
    call check_function_visibility
    pop rax
    cmp qword [parse_error_flag], 0
    jne .done
    mov rdi, rax
    call parse_call_expr_after_lparen
    cmp qword [parse_error_flag], 0
    jne .done
    mov rdi, rax
    call maybe_index
    ret
.call_direct_try_generic:
    lea rdi, [stmt_ident]
    call find_generic_fn
    cmp rax, -1
    je .call_direct_indirect
    mov rdi, rax
    xor rsi, rsi                          ; has_explicit = 0 (infer from args)
    call parse_generic_fn_call_expr
    cmp qword [parse_error_flag], 0
    jne .done
    mov rdi, rax
    call maybe_index
    ret
.call_direct_indirect:
    ; Calling a function-valued variable or captured closure: f(args)
    lea rdi, [stmt_ident]
    call find_symbol
    cmp rax, -1
    jne .call_ind_sym
    lea rdi, [stmt_ident]
    call resolve_captured_var
    cmp rax, -1
    jne .call_ind_have_callee
    mov rdi, ERR_UNDEF_FN
    jmp parser_fail_code
.call_ind_sym:
    mov rdi, rax
    call create_variable_expr
    cmp qword [parse_error_flag], 0
    jne .done
.call_ind_have_callee:
    push rax                              ; callee expr
    call parse_indirect_call_args
    cmp qword [parse_error_flag], 0
    jne .call_ind_pop_err
    push rdx                              ; arg_start
    push rax                              ; arg_count
    call alloc_expr_node
    cmp qword [parse_error_flag], 0
    jne .call_ind_pop3_err
    mov rdi, rax
    push rax
    call get_expr_ptr
    pop rcx                               ; new expr idx
    pop r8                                ; arg_count
    pop r9                                ; arg_start
    pop r10                               ; callee expr
    mov qword [rax], EXPR_INDIRECT_CALL
    mov [rax+8], r10
    mov [rax+16], r9
    mov [rax+24], r8
    mov rax, rcx
    mov rdi, rax
    call maybe_index
    ret
.call_ind_pop3_err:
    pop rdx
    pop rdx
.call_ind_pop_err:
    pop rdx
    ret

.call_dotted:
    ; Check StructName.static_method(...) first
    lea rdi, [stmt_ident]
    call find_struct
    cmp rax, -1
    je .call_dotted_mod
    push rax
    call next_token                       ; past '.'
    cmp byte [current_token], TOKEN_IDENT
    jne .call_dotted_pop_err
    pop rdi
    lea rsi, [token_text]
    call build_method_name
    call next_token                       ; past method name
    cmp byte [current_token], TOKEN_LPAREN
    jne parser_fail
    lea rdi, [method_mangle_buf]
    call find_function
    cmp rax, -1
    je parser_fail
    push rax
    mov rdi, rax
    call check_function_visibility
    pop rax
    cmp qword [parse_error_flag], 0
    jne .done
    mov rdi, rax
    call parse_call_expr_after_lparen
    cmp qword [parse_error_flag], 0
    jne .done
    mov rdi, rax
    call maybe_index
    ret
.call_dotted_pop_err:
    pop rax
    jmp parser_fail
.call_dotted_mod:
    call next_token
    cmp byte [current_token], TOKEN_IDENT
    jne parser_fail
    call copy_current_ident
    call next_token
    cmp byte [current_token], TOKEN_LPAREN
    jne parser_fail
    lea rdi, [stmt_ident]
    call find_function
    cmp rax, -1
    je parser_fail
    push rax
    mov rdi, rax
    call check_function_visibility
    pop rax
    cmp qword [parse_error_flag], 0
    jne .done
    mov rdi, rax
    call parse_call_expr_after_lparen
    cmp qword [parse_error_flag], 0
    jne .done
    mov rdi, rax
    call maybe_index
    ret

.true_lit:
    mov qword [token_number_decimals], 0
    mov rdi, 1
    call create_number_expr
    cmp qword [parse_error_flag], 0
    jne .done
    push rax
    call next_token
    pop rax
    ret

.false_lit:
    mov qword [token_number_decimals], 0
    xor rdi, rdi
    call create_number_expr
    cmp qword [parse_error_flag], 0
    jne .done
    push rax
    call next_token
    pop rax
    ret

.paren:
    call next_token
    call parse_expression
    cmp qword [parse_error_flag], 0
    jne .done
    cmp byte [current_token], TOKEN_COMMA
    je .tuple
    cmp byte [current_token], TOKEN_RPAREN
    jne parser_fail
    push rax
    call next_token
    pop rax
    mov rdi, rax                      ; pass the grouped expression index
    call maybe_index
    ret
.tuple:
    ; (e1, e2, ...) -> fixed-length tuple stored like an array block
    push rbx
    push r12
    push r13
    mov rbx, [array_item_count]
    xor r12, r12
.tuple_item:
    mov rcx, [array_item_count]
    cmp rcx, 8192
    jge .tuple_error
    mov [array_item_pool + rcx*8], rax
    inc qword [array_item_count]
    inc r12
    cmp byte [current_token], TOKEN_COMMA
    jne .tuple_done
    call next_token
    call parse_expression
    cmp qword [parse_error_flag], 0
    jne .tuple_restore
    jmp .tuple_item
.tuple_done:
    cmp byte [current_token], TOKEN_RPAREN
    jne .tuple_error
    call next_token
    mov rdi, rbx
    mov rsi, r12
    call create_tuple_expr
    cmp qword [parse_error_flag], 0
    jne .tuple_restore
    mov rdi, rax
    call maybe_index
    jmp .tuple_restore
.tuple_error:
    call parser_fail
.tuple_restore:
    pop r13
    pop r12
    pop rbx
    ret

.array:
    ; [ e1, e2, ... ] -- collects on call_arg_stack so nested struct/array literals don't interleave
    push rbx
    push r12
    push r13
    call next_token
    mov r13, [call_arg_sp]                ; scratch base
    cmp byte [current_token], TOKEN_RBRACKET
    je .array_done
.array_item:
    call parse_expression
    cmp qword [parse_error_flag], 0
    jne .array_abort
    mov rcx, [call_arg_sp]
    cmp rcx, 1024
    jge .array_error
    mov [call_arg_stack + rcx*8], rax
    inc qword [call_arg_sp]
    cmp byte [current_token], TOKEN_COMMA
    jne .array_end
    call next_token
    jmp .array_item
.array_end:
    cmp byte [current_token], TOKEN_RBRACKET
    jne .array_error
.array_done:
    call next_token
    mov r12, [call_arg_sp]
    sub r12, r13                          ; count
    mov rbx, [array_item_count]           ; pool start
    lea rax, [rbx + r12]
    cmp rax, 8192
    ja .array_error
    xor rcx, rcx
.array_copy:
    cmp rcx, r12
    jae .array_copied
    mov rax, r13
    add rax, rcx
    mov rax, [call_arg_stack + rax*8]
    mov rdi, rbx
    add rdi, rcx
    lea rsi, [array_item_pool]
    mov [rsi + rdi*8], rax
    inc rcx
    jmp .array_copy
.array_copied:
    add [array_item_count], r12
    mov rax, [array_item_count]
    mov [checked_program_array_pool_count], rax
    mov [call_arg_sp], r13
    mov rdi, rbx
    mov rsi, r12
    call create_array_expr
    cmp qword [parse_error_flag], 0
    jne .array_restore
    mov rdi, rax
    call maybe_index
    jmp .array_restore
.array_error:
    mov [call_arg_sp], r13
    call parser_fail
    jmp .array_restore
.array_abort:
    mov [call_arg_sp], r13
.array_restore:
    pop r13
    pop r12
    pop rbx
    ret

.unary_bit_not:
    ; ~a  =>  a ^ (0 - 1)   (0-1 keeps the result signed; a raw -1 constant would
    ; be typed u64 by the width-aware literal rule)
    call next_token
    call parse_factor
    cmp qword [parse_error_flag], 0
    jne .done
    mov rbx, rax
    mov qword [token_number_decimals], 0
    xor rdi, rdi
    call create_number_expr
    cmp qword [parse_error_flag], 0
    jne .done
    mov r12, rax
    mov qword [token_number_decimals], 0
    mov rdi, 1
    call create_number_expr
    cmp qword [parse_error_flag], 0
    jne .done
    mov rdx, rax
    mov rdi, OP_SUB
    mov rsi, r12
    call create_binary_expr
    cmp qword [parse_error_flag], 0
    jne .done
    mov rdx, rax
    mov rdi, OP_BIT_XOR
    mov rsi, rbx
    call create_binary_expr
    ret

.await_primary:
    call parse_await_expr
    ret

.unary_not:
    ; !a  =>  a == 0
    call next_token
    call parse_factor
    cmp qword [parse_error_flag], 0
    jne .done
    mov rbx, rax
    call make_zero_expr
    mov rdx, rax
    mov rdi, OP_EQ
    mov rsi, rbx
    call create_binary_expr
    ret

.unary_minus:
    call next_token
    call parse_factor
    cmp qword [parse_error_flag], 0
    jne .done
    mov rdx, rax
    xor rdi, rdi
    call create_number_expr
    cmp qword [parse_error_flag], 0
    jne .done
    mov rsi, rax
    mov rdi, OP_SUB
    call create_binary_expr
    ret

parse_term:
    push rbx
    push r12
    call parse_factor
    cmp qword [parse_error_flag], 0
    jne .done
    ; Builtin primaries (len/abs/err_code/...) return from parse_factor directly,
    ; so apply a trailing 'as' cast here for every primary form.
    cmp byte [current_token], TOKEN_AS
    jne .no_as_cast
    mov rdi, rax
    call maybe_index
    cmp qword [parse_error_flag], 0
    jne .done
.no_as_cast:
    mov rdi, rax
    call maybe_try
    cmp qword [parse_error_flag], 0
    jne .done
    mov rbx, rax
.loop:
    mov r12b, [current_token]
    cmp r12b, TOKEN_MUL
    jne .not_newline_mul
    cmp qword [token_after_newline], 0
    jne .finish                        ; '*p = v' on a new line is a statement
.not_newline_mul:
    cmp r12b, TOKEN_MUL
    je .mul
    cmp r12b, TOKEN_DIV
    je .div
    cmp r12b, TOKEN_PERCENT
    je .mod
    jmp .finish
.mul:
    push rbx
    call next_token
    call parse_factor
    cmp qword [parse_error_flag], 0
    jne .mul_error
    mov rdx, rax
    pop rsi
    mov rdi, OP_MUL
    call create_binary_expr
    mov rbx, rax
    jmp .loop
.mul_error:
    pop rbx
    jmp .done
.div:
    push rbx
    call next_token
    call parse_factor
    cmp qword [parse_error_flag], 0
    jne .div_error
    mov rdx, rax
    pop rsi
    mov rdi, OP_DIV
    call create_binary_expr
    mov rbx, rax
    jmp .loop
.div_error:
    pop rbx
    jmp .done
.mod:
    push rbx
    call next_token
    call parse_factor
    cmp qword [parse_error_flag], 0
    jne .mod_error
    mov rdx, rax
    pop rsi
    mov rdi, OP_MOD
    call create_binary_expr
    mov rbx, rax
    jmp .loop
.mod_error:
    pop rbx
    jmp .done
.finish:
    mov rax, rbx
.done:
    pop r12
    pop rbx
    ret

parse_shift:
    push rbx
    push r12
    call parse_additive
    cmp qword [parse_error_flag], 0
    jne .done
    mov rbx, rax
.loop:
    mov al, [current_token]
    cmp al, TOKEN_SHL
    je .shl
    cmp al, TOKEN_SHR
    je .shr
    cmp al, TOKEN_USHR
    je .ushr
    jmp .finish
.shl:
    mov r12, OP_SHL
    jmp .consume
.shr:
    mov r12, OP_SHR
    jmp .consume
.ushr:
    mov r12, OP_USHR
.consume:
    call next_token
    call parse_additive
    cmp qword [parse_error_flag], 0
    jne .done
    mov rdx, rax
    mov rdi, r12
    mov rsi, rbx
    call create_binary_expr
    mov rbx, rax
    jmp .loop
.finish:
    mov rax, rbx
.done:
    pop r12
    pop rbx
    ret

parse_additive:
    push rbx
    push r12
    call parse_term
    cmp qword [parse_error_flag], 0
    jne .done
    mov rbx, rax
.loop:
    mov r12b, [current_token]
    cmp r12b, TOKEN_PLUS
    je .add
    cmp r12b, TOKEN_MINUS
    je .sub
    jmp .finish
.add:
    push rbx
    call next_token
    call parse_term
    cmp qword [parse_error_flag], 0
    jne .add_error
    mov rdx, rax
    pop rsi
    mov rdi, OP_ADD
    call create_binary_expr
    mov rbx, rax
    jmp .loop
.add_error:
    pop rbx
    jmp .done
.sub:
    push rbx
    call next_token
    call parse_term
    cmp qword [parse_error_flag], 0
    jne .sub_error
    mov rdx, rax
    pop rsi
    mov rdi, OP_SUB
    call create_binary_expr
    mov rbx, rax
    jmp .loop
.sub_error:
    pop rbx
    jmp .done
.finish:
    mov rax, rbx
.done:
    pop r12
    pop rbx
    ret

parse_comparison:
    push rbx
    push r12
    call parse_shift
    cmp qword [parse_error_flag], 0
    jne .done
    mov rbx, rax
.loop:
    movzx r12d, byte [current_token]
    cmp r12b, TOKEN_EQ
    je .eq
    cmp r12b, TOKEN_NE
    je .ne
    cmp r12b, TOKEN_LT
    je .lt
    cmp r12b, TOKEN_LE
    je .le
    cmp r12b, TOKEN_GT
    je .gt
    cmp r12b, TOKEN_GE
    je .ge
    jmp .finish
.eq:
    mov r12, OP_EQ
    jmp .consume
.ne:
    mov r12, OP_NE
    jmp .consume
.lt:
    mov r12, OP_LT
    jmp .consume
.le:
    mov r12, OP_LE
    jmp .consume
.gt:
    mov r12, OP_GT
    jmp .consume
.ge:
    mov r12, OP_GE
.consume:
    push rbx
    call next_token
    call parse_additive
    cmp qword [parse_error_flag], 0
    jne .compare_error
    mov rdx, rax
    pop rsi
    mov rdi, r12
    call create_binary_expr
    mov rbx, rax
    jmp .loop
.compare_error:
    pop rbx
    jmp .done
.finish:
    mov rax, rbx
.done:
    pop r12
    pop rbx
    ret

parse_expression:
    push rbx
    push r12
    call parse_pipe
    cmp qword [parse_error_flag], 0
    jne .done
    cmp byte [current_token], TOKEN_QUESTION
    jne .done
    mov rbx, rax                          ; cond expr
    call next_token                       ; past '?'
    call parse_expression
    cmp qword [parse_error_flag], 0
    jne .done
    mov r12, rax                          ; then expr
    cmp byte [current_token], TOKEN_COLON
    jne .tern_err
    call next_token                       ; past ':'
    call parse_expression
    cmp qword [parse_error_flag], 0
    jne .done
    mov rdx, rax                          ; else expr
    mov rdi, rbx
    mov rsi, r12
    call create_ternary_expr
    jmp .done
.tern_err:
    call parser_fail
    xor rax, rax
.done:
    pop r12
    pop rbx
    ret

; a |> f  or  a |> f(b, c)  =>  f(a)  or  f(a, b, c)
parse_pipe:
    push rbx
    push r12
    call parse_logical_or
    cmp qword [parse_error_flag], 0
    jne .pipe_done
    mov rbx, rax
.pipe_loop:
    cmp byte [current_token], TOKEN_PIPE
    jne .pipe_finish
    call next_token                       ; past '|>'
    cmp byte [current_token], TOKEN_IDENT
    jne .pipe_err
    call copy_current_ident
    call next_token                       ; past target ident
    ; Check unary builtins: len, sqrt, abs, to_int, to_float, int_to_str, read_file, is_ok, err_code, ok, err
    lea rdi, [stmt_ident]
    lea rsi, [builtin_len_name]
    call str_eq_literal
    test rax, rax
    jnz .pipe_len
    lea rdi, [stmt_ident]
    lea rsi, [builtin_sqrt_name]
    call str_eq_literal
    test rax, rax
    jnz .pipe_sqrt
    lea rdi, [stmt_ident]
    lea rsi, [builtin_abs_name]
    call str_eq_literal
    test rax, rax
    jnz .pipe_abs
    lea rdi, [stmt_ident]
    lea rsi, [builtin_to_int_name]
    call str_eq_literal
    test rax, rax
    jnz .pipe_to_int
    lea rdi, [stmt_ident]
    lea rsi, [builtin_to_float_name]
    call str_eq_literal
    test rax, rax
    jnz .pipe_to_float
    lea rdi, [stmt_ident]
    lea rsi, [builtin_int_to_str_name]
    call str_eq_literal
    test rax, rax
    jnz .pipe_int_to_str
    lea rdi, [stmt_ident]
    lea rsi, [builtin_read_file_name]
    call str_eq_literal
    test rax, rax
    jnz .pipe_read_file
    lea rdi, [stmt_ident]
    lea rsi, [builtin_is_ok_name]
    call str_eq_literal
    test rax, rax
    jnz .pipe_is_ok
    lea rdi, [stmt_ident]
    lea rsi, [builtin_err_code_name]
    call str_eq_literal
    test rax, rax
    jnz .pipe_err_code
    ; User function: find_function(stmt_ident)
    lea rdi, [stmt_ident]
    call find_function
    cmp rax, -1
    je .pipe_err
    mov r12, rax                          ; fn_idx
    cmp byte [current_token], TOKEN_LPAREN
    je .pipe_call_with_args
    ; Single-arg call: f(rbx)
    mov rdx, [call_arg_count]
    cmp rdx, 1024
    jge .pipe_err
    lea rcx, [call_arg_pool]
    mov [rcx + rdx*8], rbx
    inc qword [call_arg_count]
    mov rdi, r12
    mov rsi, rdx
    mov rdx, 1
    call create_call_expr
    cmp qword [parse_error_flag], 0
    jne .pipe_done
    mov rbx, rax
    jmp .pipe_loop
.pipe_call_with_args:
    mov rdi, r12
    mov rsi, rbx
    call parse_method_call_args
    cmp qword [parse_error_flag], 0
    jne .pipe_done
    mov rdi, r12
    mov rsi, rdx
    mov rdx, rax
    call create_call_expr
    cmp qword [parse_error_flag], 0
    jne .pipe_done
    mov rbx, rax
    jmp .pipe_loop
.pipe_len:
    mov rdi, rbx
    call create_len_expr
    jmp .pipe_builtin_next
.pipe_sqrt:
    mov rdi, rbx
    mov rsi, EXPR_SQRT
    mov rdx, TYPE_FLOAT
    call create_unary_call_expr
    jmp .pipe_builtin_next
.pipe_abs:
    mov rdi, rbx
    mov rsi, EXPR_ABS
    mov rdx, TYPE_INT
    call create_unary_call_expr
    jmp .pipe_builtin_next
.pipe_to_int:
    mov rdi, rbx
    mov rsi, EXPR_TO_INT
    mov rdx, TYPE_INT
    call create_unary_call_expr
    jmp .pipe_builtin_next
.pipe_to_float:
    mov rdi, rbx
    mov rsi, EXPR_TO_FLOAT
    mov rdx, TYPE_FLOAT
    call create_unary_call_expr
    jmp .pipe_builtin_next
.pipe_int_to_str:
    mov rdi, rbx
    mov rsi, EXPR_INT_TO_STR
    mov rdx, TYPE_STRING
    call create_unary_call_expr
    jmp .pipe_builtin_next
.pipe_read_file:
    mov rdi, rbx
    call create_read_file_expr
    jmp .pipe_builtin_next
.pipe_is_ok:
    mov rdi, rbx
    mov rsi, EXPR_IS_OK
    mov rdx, TYPE_INT
    call create_unary_call_expr
    jmp .pipe_builtin_next
.pipe_err_code:
    mov rdi, rbx
    mov rsi, EXPR_ERROR_STATUS
    mov rdx, TYPE_INT
    call create_unary_call_expr
.pipe_builtin_next:
    cmp qword [parse_error_flag], 0
    jne .pipe_done
    mov rbx, rax
    ; Allow optional empty parens: `x |> len()`
    cmp byte [current_token], TOKEN_LPAREN
    jne .pipe_loop
    call next_token
    cmp byte [current_token], TOKEN_RPAREN
    jne .pipe_err
    call next_token
    jmp .pipe_loop
.pipe_err:
    call parser_fail
    xor rax, rax
    jmp .pipe_done
.pipe_finish:
    mov rax, rbx
.pipe_done:
    pop r12
    pop rbx
    ret

; a || b  =>  short-circuit OP_LOGOR
parse_logical_or:
    push rbx
    push r12
    push r13
    call parse_logical_and
    cmp qword [parse_error_flag], 0
    jne .done
    mov rbx, rax
.loop:
    cmp byte [current_token], TOKEN_OR
    jne .finish
    call next_token
    call parse_logical_and
    cmp qword [parse_error_flag], 0
    jne .done
    mov r13, rax
    mov rdi, OP_LOGOR
    mov rsi, rbx
    mov rdx, r13
    call create_binary_expr
    mov rbx, rax
    jmp .loop
.finish:
    mov rax, rbx
.done:
    pop r13
    pop r12
    pop rbx
    ret

; a && b  =>  short-circuit OP_LOGAND
parse_logical_and:
    push rbx
    push r12
    push r13
    call parse_bit_or
    cmp qword [parse_error_flag], 0
    jne .done
    mov rbx, rax
.loop:
    cmp byte [current_token], TOKEN_AND
    jne .finish
    call next_token
    call parse_bit_or
    cmp qword [parse_error_flag], 0
    jne .done
    mov r13, rax
    mov rdi, OP_LOGAND
    mov rsi, rbx
    mov rdx, r13
    call create_binary_expr
    mov rbx, rax
    jmp .loop
.finish:
    mov rax, rbx
.done:
    pop r13
    pop r12
    pop rbx
    ret

; bitwise levels: | lowest, then ^, then &
parse_bit_or:
    push rbx
    push r12
    call parse_bit_xor
    cmp qword [parse_error_flag], 0
    jne .done
    mov rbx, rax
.loop:
    cmp byte [current_token], TOKEN_BIT_OR
    jne .finish
    call next_token
    call parse_bit_xor
    cmp qword [parse_error_flag], 0
    jne .done
    mov r12, rax
    mov rdi, OP_BIT_OR
    mov rsi, rbx
    mov rdx, r12
    call create_binary_expr
    mov rbx, rax
    jmp .loop
.finish:
    mov rax, rbx
.done:
    pop r12
    pop rbx
    ret

parse_bit_xor:
    push rbx
    push r12
    call parse_bit_and
    cmp qword [parse_error_flag], 0
    jne .done
    mov rbx, rax
.loop:
    cmp byte [current_token], TOKEN_BIT_XOR
    jne .finish
    call next_token
    call parse_bit_and
    cmp qword [parse_error_flag], 0
    jne .done
    mov r12, rax
    mov rdi, OP_BIT_XOR
    mov rsi, rbx
    mov rdx, r12
    call create_binary_expr
    mov rbx, rax
    jmp .loop
.finish:
    mov rax, rbx
.done:
    pop r12
    pop rbx
    ret

parse_bit_and:
    push rbx
    push r12
    call parse_comparison
    cmp qword [parse_error_flag], 0
    jne .done
    mov rbx, rax
.loop:
    cmp byte [current_token], TOKEN_BIT_AND
    jne .finish
    call next_token
    call parse_comparison
    cmp qword [parse_error_flag], 0
    jne .done
    mov r12, rax
    mov rdi, OP_BIT_AND
    mov rsi, rbx
    mov rdx, r12
    call create_binary_expr
    mov rbx, rax
    jmp .loop
.finish:
    mov rax, rbx
.done:
    pop r12
    pop rbx
    ret

; rdi = 0 -> a fresh integer literal 0
make_zero_expr:
    push rbx
    mov qword [token_number_decimals], 0
    xor rdi, rdi
    call create_number_expr
    pop rbx
    ret

; ==================== Statement Parser ====================

; Parse a type annotation starting at current_token.
; Advances past the type tokens (including optional <...> or [T]).
; Returns rax = TYPE_* constant (or sets parse_error_flag).
parse_type_annotation:
    push rbx
    mov qword [annotation_extent],0
    cmp byte [current_token], TOKEN_LBRACKET
    jne .not_array_type
    inc qword [in_array_type]
    call next_token
    call parse_type_annotation
    dec qword [in_array_type]
    cmp qword [parse_error_flag],0
    jne .done
    mov ebx,TYPE_INT_ARRAY
    cmp rax,TYPE_INT
    je .element_ready
    mov ebx,TYPE_STR_ARRAY
    cmp rax,TYPE_STRING
    je .element_ready
    cmp rax,TYPE_STRUCT_BASE
    jb .type_syntax_err
    cmp rax,TYPE_ENUM_BASE
    jae .type_syntax_err
    lea rbx,[rax+TYPE_STRUCT_ARRAY_BASE-TYPE_STRUCT_BASE]
.element_ready:
    cmp byte [current_token],TOKEN_SEMICOLON
    jne .array_type_done
    call next_token
    cmp byte [current_token],TOKEN_NUMBER
    jne .type_syntax_err
    cmp qword [token_number_decimals],0
    jne .type_syntax_err
    mov rax,[token_number]
    cmp rax,8192
    ja .type_syntax_err
    inc rax
    mov [annotation_extent],rax
    call next_token
.array_type_done:
    cmp byte [current_token],TOKEN_RBRACKET
    jne .type_syntax_err
    call next_token
    mov rax,rbx
    jmp .done
.not_array_type:
    cmp byte [current_token], TOKEN_LBRACE
    jne .not_map_type
    ; {KeyType: ValType}
    call next_token                       ; past '{'
    call parse_type_annotation
    cmp qword [parse_error_flag], 0
    jne .done
    push rax                              ; key type
    cmp byte [current_token], TOKEN_COLON
    jne .map_type_pop_err
    call next_token                       ; past ':'
    call parse_type_annotation
    cmp qword [parse_error_flag], 0
    jne .map_type_pop_done
    cmp byte [current_token], TOKEN_RBRACE
    jne .map_type_pop_err
    mov rbx, rax                          ; value type
    call next_token                       ; past '}'
    pop rcx                               ; key type
    mov eax, TYPE_MAP
    mov edx, TYPE_MAP_STR
    cmp rcx, TYPE_INT
    je .map_value
    cmp rcx, TYPE_STRING
    jne .type_syntax_err
    mov eax, TYPE_SMAP
    mov edx, TYPE_SMAP_STR
.map_value:
    cmp rbx, TYPE_INT
    je .done
    cmp rbx, TYPE_STRING
    jne .type_syntax_err
    mov eax, edx
    jmp .done
.map_type_pop_err:
    pop rax
    jmp .type_syntax_err
.map_type_pop_done:
    pop rax
    jmp .done
.not_map_type:
    cmp byte [current_token], TOKEN_FN
    jne .not_fn_type
    ; fn(T1, T2, ...) [-> RetT]
    call next_token                       ; past 'fn'
    cmp byte [current_token], TOKEN_LPAREN
    jne .type_syntax_err
    call next_token                       ; past '('
    cmp byte [current_token], TOKEN_RPAREN
    je .fn_type_close
.fn_type_param_loop:
    call parse_type_annotation
    cmp qword [parse_error_flag], 0
    jne .done
    cmp byte [current_token], TOKEN_COMMA
    jne .fn_type_close
    call next_token
    jmp .fn_type_param_loop
.fn_type_close:
    cmp byte [current_token], TOKEN_RPAREN
    jne .type_syntax_err
    call next_token                       ; past ')'
    cmp byte [current_token], TOKEN_MINUS
    jne .fn_type_ret_done
    call next_token
    cmp byte [current_token], TOKEN_GT
    jne .type_syntax_err
    call next_token
    call parse_type_annotation
    cmp qword [parse_error_flag], 0
    jne .done
.fn_type_ret_done:
    mov rax, TYPE_FN
    jmp .done
.not_fn_type:
    ; Tuple type: (T1, T2, ...)
    cmp byte [current_token], TOKEN_LPAREN
    jne .not_tuple_type
    call next_token
.tuple_type_loop:
    call parse_type_annotation
    cmp qword [parse_error_flag], 0
    jne .done
    cmp byte [current_token], TOKEN_COMMA
    jne .tuple_type_close
    call next_token
    jmp .tuple_type_loop
.tuple_type_close:
    cmp byte [current_token], TOKEN_RPAREN
    jne .type_syntax_err
    call next_token
    mov rax, TYPE_TUPLE
    jmp .done
.not_tuple_type:
    cmp byte [current_token], TOKEN_IDENT
    jne .type_syntax_err
    xor rbx, rbx
    lea rdi, [token_text]
    lea rsi, [typename_int]
    call str_eq_literal
    test rax, rax
    jnz .is_int
    lea rbx,[integer_names]
.width_name:
    lea rdi,[token_text]
    mov rsi,rbx
    call str_eq_literal
.width_skip:
    inc rbx
    cmp byte [rbx-1],0
    jne .width_skip
    test rax,rax
    jnz .width_found
    inc rbx
    cmp byte [rbx],0
    jne .width_name
    xor ebx,ebx
    jmp .other_type
.width_found:
    movzx ebx,byte [rbx]
    jmp .consume_ident
.other_type:
    lea rdi, [token_text]
    lea rsi, [typename_bool]
    call str_eq_literal
    test rax, rax
    jnz .is_int
    lea rdi, [token_text]
    lea rsi, [typename_char]
    call str_eq_literal
    test rax, rax
    jz .not_char
    mov ebx,TYPE_CHAR
    jmp .consume_ident
.not_char:
    lea rdi, [token_text]
    lea rsi, [typename_string]
    call str_eq_literal
    test rax, rax
    jnz .is_string
    lea rdi, [token_text]
    lea rsi, [typename_str]
    call str_eq_literal
    test rax, rax
    jnz .is_string
    lea rdi, [token_text]
    lea rsi, [typename_float]
    call str_eq_literal
    test rax, rax
    jnz .is_float
    lea rdi, [token_text]
    lea rsi, [typename_f64]
    call str_eq_literal
    test rax, rax
    jnz .is_float
    lea rdi, [token_text]
    lea rsi, [typename_f32]
    call str_eq_literal
    test rax, rax
    jnz .is_float
    lea rdi, [token_text]
    lea rsi, [typename_result]
    call str_eq_literal
    test rax, rax
    jnz .is_result
    lea rdi, [token_text]
    lea rsi, [typename_map]
    call str_eq_literal
    test rax, rax
    jnz .is_map
    lea rdi, [token_text]
    lea rsi, [typename_tuple]
    call str_eq_literal
    test rax, rax
    jnz .is_tuple
    lea rdi,[token_text]
    lea rsi,[typename_list]
    call str_eq_literal
    test eax,eax
    jnz .is_vec
    lea rdi, [token_text]
    lea rsi, [typename_vec]
    call str_eq_literal
    test rax, rax
    jnz .is_vec
    lea rdi, [token_text]
    lea rsi, [typename_void]
    call str_eq_literal
    test rax, rax
    jnz .is_void
    lea rdi, [token_text]
    call find_struct
    cmp rax, -1
    jne .is_struct_type
    lea rdi, [token_text]
    call find_generic_struct
    cmp rax, -1
    jne .is_generic_struct_type
    lea rdi, [token_text]
    call find_active_tparam
    cmp rax, -1
    jne .is_alias_type
    lea rdi, [token_text]
    call find_enum
    cmp rax, -1
    jne .is_enum_type
    lea rdi, [token_text]
    call find_type_alias
    cmp rax, -1
    jne .is_alias_type
    mov rdi, ERR_UNKNOWN_TYPE
    call parser_fail_code
    xor rax, rax
    jmp .done
.is_enum_type:
    lea rcx, [enum_has_payload]
    cmp byte [rcx + rax], 0
    je .is_int
    mov rbx, rax
    add rbx, TYPE_ENUM_BASE
    jmp .consume_ident
.is_generic_struct_type:
    push rax
    call next_token                       ; past generic struct name
    cmp byte [current_token], TOKEN_LT
    jne .gen_type_pop_err
    call parse_generic_type_args
    pop rdi                               ; gstruct idx
    cmp qword [parse_error_flag], 0
    jne .done
    mov rsi, rax
    call instantiate_generic_struct
    cmp qword [parse_error_flag], 0
    jne .done
    add rax, TYPE_STRUCT_BASE
    jmp .done
.gen_type_pop_err:
    pop rax
    jmp .type_syntax_err
.is_alias_type:
    mov rbx, rax
    jmp .consume_ident
.is_struct_type:
    mov rbx, rax
    add rbx, TYPE_STRUCT_BASE
    jmp .consume_ident
.is_int:
    mov rbx, TYPE_INT
    jmp .consume_ident
.is_string:
    mov rbx, TYPE_STRING
    jmp .consume_ident
.is_float:
    mov rbx, TYPE_FLOAT
    jmp .consume_ident
.is_result:
    mov rbx, TYPE_RESULT
    jmp .consume_ident
.is_map:
    mov rbx, TYPE_MAP
    jmp .consume_ident
.is_tuple:
    mov rbx, TYPE_TUPLE
    jmp .consume_ident
.is_vec:
    mov rbx, TYPE_VEC
    jmp .consume_ident
.is_void:
    mov rbx, TYPE_UNKNOWN
.consume_ident:
    call next_token
    ; Skip optional generic arguments <...>
    cmp byte [current_token], TOKEN_LT
    jne .ret_rbx
    mov rcx, 1
    push rcx
    call next_token
.skip_generics:
    pop rcx
    cmp byte [current_token], TOKEN_EOF
    je .type_syntax_err
    cmp byte [current_token], TOKEN_LT
    jne .gen_not_lt
    inc rcx
    push rcx
    call next_token
    jmp .skip_generics
.gen_not_lt:
    cmp byte [current_token], TOKEN_GT
    jne .gen_next
    dec rcx
    push rcx
    call next_token
    pop rcx
    test rcx, rcx
    jz .ret_rbx
    push rcx
    jmp .skip_generics
.gen_next:
    push rcx
    call next_token
    jmp .skip_generics
.ret_rbx:
    mov rax, rbx
    jmp .done
.type_syntax_err:
    call parser_fail
    xor rax, rax
.done:
    pop rbx
    ret

parse_assignment_core:
    push rbx
    push r12
    mov r12, rdi
    call next_token
    cmp byte [current_token], TOKEN_COLON
    jne .no_annot
    call next_token
    call parse_type_annotation
    cmp qword [parse_error_flag], 0
    jne .done
    test rax, rax
    jz .no_annot
    mov rcx,[annotation_extent]
    mov [symbol_extent+r12*8],rcx
    lea rcx, [symbol_type]
    mov [rcx + r12*8], rax
    lea rcx, [symbol_annotated]
    mov byte [rcx + r12], 1
.no_annot:
    cmp byte [symbol_annotated+r12],0
    jne .decl_ok
    cmp qword [legacy_depth],0
    jne .decl_ok
    cmp byte [allow_infer],0
    jne .decl_ok
    mov edi,ERR_ANNOTATION
    call parser_fail_code
    jmp .done
.decl_ok:
    cmp byte [current_token], TOKEN_ASSIGN
    jne .error
    call next_token
    call parse_expression
    cmp qword [parse_error_flag], 0
    jne .done
    mov rbx, rax
    mov rsi, rbx
    mov rdi, r12
    call create_assign_statement
    jmp .done
.error:
    call parser_fail
.done:
    pop r12
    pop rbx
    ret

parse_assignment_after_assign:
    push rbx
    push r12
    push r13
    push r14
    mov r12, rdi
    xor r13, r13
    cmp byte [current_token], TOKEN_ASSIGN
    je .plain
    cmp byte [current_token], TOKEN_PLUS_ASSIGN
    jne .try_minus_assign
    mov r13, OP_ADD
    jmp .compound
.try_minus_assign:
    cmp byte [current_token], TOKEN_MINUS_ASSIGN
    jne .try_mul_assign
    mov r13, OP_SUB
    jmp .compound
.try_mul_assign:
    cmp byte [current_token], TOKEN_MUL_ASSIGN
    jne .try_div_assign
    mov r13, OP_MUL
    jmp .compound
.try_div_assign:
    cmp byte [current_token], TOKEN_DIV_ASSIGN
    jne .try_mod_assign
    mov r13, OP_DIV
    jmp .compound
.try_mod_assign:
    cmp byte [current_token], TOKEN_MOD_ASSIGN
    jne .try_and_assign
    mov r13, OP_MOD
    jmp .compound
.try_and_assign:
    cmp byte [current_token], TOKEN_AND_ASSIGN
    jne .try_or_assign
    mov r13, OP_BIT_AND
    jmp .compound
.try_or_assign:
    cmp byte [current_token], TOKEN_OR_ASSIGN
    jne .try_xor_assign
    mov r13, OP_BIT_OR
    jmp .compound
.try_xor_assign:
    cmp byte [current_token], TOKEN_XOR_ASSIGN
    jne .try_shl_assign
    mov r13, OP_BIT_XOR
    jmp .compound
.try_shl_assign:
    cmp byte [current_token], TOKEN_SHL_ASSIGN
    jne .try_shr_assign
    mov r13, OP_SHL
    jmp .compound
.try_shr_assign:
    cmp byte [current_token], TOKEN_SHR_ASSIGN
    jne .try_inc_dec
    mov r13, OP_SHR
    jmp .compound
.try_inc_dec:
    cmp byte [current_token], TOKEN_PLUS_PLUS
    je .do_inc
    cmp byte [current_token], TOKEN_MINUS_MINUS
    jne .error
    mov r13, OP_SUB
    jmp .do_inc_dec
.do_inc:
    mov r13, OP_ADD
.do_inc_dec:
    call next_token
    mov qword [token_number_decimals], 0
    mov rdi, 1
    call create_number_expr
    cmp qword [parse_error_flag], 0
    jne .done
    mov r14, rax
    mov rdi, r12
    call create_variable_expr
    mov rbx, rax
    mov rdi, r13
    mov rsi, rbx
    mov rdx, r14
    call create_binary_expr
    mov rsi, rax
    mov rdi, r12
    call create_assign_statement
    jmp .done
.compound:
    call next_token
    call parse_expression
    cmp qword [parse_error_flag], 0
    jne .done
    mov r14, rax                     ; right-hand side
    mov rdi, r12
    call create_variable_expr        ; left-hand side: x
    mov rbx, rax
    mov rdi, r13
    mov rsi, rbx
    mov rdx, r14
    call create_binary_expr
    mov rsi, rax
    mov rdi, r12
    call create_assign_statement
    jmp .done
.plain:
    call next_token
    cmp byte [current_token], TOKEN_MATCH
    jne .plain_expr
    mov rdi, 2
    mov rsi, r12
    call parse_match_with_target
    jmp .done
.plain_expr:
    call parse_expression
    cmp qword [parse_error_flag], 0
    jne .done
    mov rbx, rax
    mov rsi, rbx
    mov rdi, r12
    call create_assign_statement
    jmp .done
.error:
    call parser_fail
.done:
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

parse_let_statement:
    call next_token
    cmp byte [current_token], TOKEN_IDENT
    jne parser_fail
    call copy_current_ident
    lea rdi, [stmt_ident]
    call declare_symbol
    cmp qword [parse_error_flag], 0
    jne .done
    mov rdi, rax
    call parse_assignment_core
.done:
    ret

parse_ident_statement:
    call copy_current_ident
    call next_token
    ; builtin statement: write_file(path, data)
    lea rdi, [stmt_ident]
    lea rsi, [builtin_write_file_name]
    call str_eq_literal
    test rax, rax
    jz .not_write_file
    cmp byte [current_token], TOKEN_LPAREN
    jne .not_write_file
    jmp .write_file_stmt
.not_write_file:
    lea rdi, [stmt_ident]
    lea rsi, [builtin_write_bytes_name]
    call str_eq_literal
    test rax, rax
    jz .not_write_bytes
    cmp byte [current_token], TOKEN_LPAREN
    jne .not_write_bytes
    jmp .write_bytes_stmt
.not_write_bytes:
    ; builtin statements: push(v, x) and pop(v)
    lea rdi, [stmt_ident]
    lea rsi, [builtin_push_name]
    call str_eq_literal
    test rax, rax
    jz .not_push_stmt
    cmp byte [current_token], TOKEN_LPAREN
    jne .not_push_stmt
    jmp .push_stmt
.not_push_stmt:
    lea rdi, [stmt_ident]
    lea rsi, [builtin_pop_name]
    call str_eq_literal
    test rax, rax
    jz .not_pop_stmt
    cmp byte [current_token], TOKEN_LPAREN
    jne .not_pop_stmt
    jmp .pop_stmt
.not_pop_stmt:
    lea rdi, [stmt_ident]
    lea rsi, [builtin_free_name]
    call str_eq_literal
    test rax, rax
    jz .not_free_stmt
    cmp byte [current_token], TOKEN_LPAREN
    jne .not_free_stmt
    jmp .free_stmt
.not_free_stmt:
    cmp byte [current_token], TOKEN_LBRACKET
    je .index_assign
    cmp byte [current_token], TOKEN_COLON
    je .typed_assign
    cmp byte [current_token], TOKEN_ASSIGN
    je .assign
    cmp byte [current_token], TOKEN_PLUS_ASSIGN
    je .assign
    cmp byte [current_token], TOKEN_MINUS_ASSIGN
    je .assign
    cmp byte [current_token], TOKEN_MUL_ASSIGN
    je .assign
    cmp byte [current_token], TOKEN_DIV_ASSIGN
    je .assign
    cmp byte [current_token], TOKEN_MOD_ASSIGN
    je .assign
    cmp byte [current_token], TOKEN_AND_ASSIGN
    je .assign
    cmp byte [current_token], TOKEN_OR_ASSIGN
    je .assign
    cmp byte [current_token], TOKEN_XOR_ASSIGN
    je .assign
    cmp byte [current_token], TOKEN_SHL_ASSIGN
    je .assign
    cmp byte [current_token], TOKEN_SHR_ASSIGN
    je .assign
    cmp byte [current_token], TOKEN_PLUS_PLUS
    je .assign
    cmp byte [current_token], TOKEN_MINUS_MINUS
    je .assign
    cmp byte [current_token], TOKEN_LPAREN
    je .call_direct
    cmp byte [current_token], TOKEN_DOT
    je .call_dotted
    call parser_fail
    jmp .done
.typed_assign:
    ; Check labeled loop: `outer: for ...` / `outer: while ...` / `outer: loop ...`
    call next_token                       ; past ':'
    cmp byte [current_token], TOKEN_FOR
    je .labeled_for
    cmp byte [current_token], TOKEN_WHILE
    je .labeled_while
    cmp byte [current_token], TOKEN_LOOP
    je .labeled_loop
    push r12
    lea rdi, [stmt_ident]
    call find_symbol
    cmp rax, -1
    jne .typed_have_sym
    lea rdi, [stmt_ident]
    call declare_symbol
    cmp qword [parse_error_flag], 0
    jne .typed_done
.typed_have_sym:
    mov r12, rax
    call parse_type_annotation
    jmp .typed_after_parse_annot
.labeled_for:
    lea rdi, [pending_loop_label]
    lea rsi, [stmt_ident]
    call strcpy
    call parse_for_statement
    jmp .done
.labeled_while:
    lea rdi, [pending_loop_label]
    lea rsi, [stmt_ident]
    call strcpy
    call parse_while_statement
    jmp .done
.labeled_loop:
    lea rdi, [pending_loop_label]
    lea rsi, [stmt_ident]
    call strcpy
    call parse_loop_statement
    jmp .done
.typed_after_parse_annot:
    cmp qword [parse_error_flag], 0
    jne .typed_done
    test rax, rax
    jz .typed_after_annot
    lea rcx, [symbol_type]
    mov rdx, [rcx + r12*8]
    test rdx, rdx
    jz .typed_set_sym
    cmp rdx, rax
    je .typed_after_annot
    mov rdi, ERR_TYPE_CONFLICT
    call parser_fail_code
    jmp .typed_done
.typed_set_sym:
    mov rdx,[annotation_extent]
    mov [symbol_extent+r12*8],rdx
    mov [rcx + r12*8], rax
    lea rcx, [symbol_annotated]
    mov byte [rcx + r12], 1
.typed_after_annot:
    mov rdi, r12
    call parse_assignment_after_assign
.typed_done:
    pop r12
    jmp .done

.assign:
    lea rdi, [stmt_ident]
    call find_symbol
    cmp rax, -1
    jne .have_symbol_check_const
    lea rdi,[stmt_ident]
    call check_binding_name
    cmp qword [parse_error_flag],0
    jne .done
    cmp qword [legacy_depth],0
    jne .infer
    cmp byte [allow_infer],0
    jne .infer
    mov edi,ERR_ANNOTATION
    call parser_fail_code
    jmp .done
.infer:
    lea rdi, [stmt_ident]
    call declare_symbol
    jmp .have_symbol
.have_symbol_check_const:
    lea rcx, [symbol_is_const]
    cmp byte [rcx + rax], 0
    je .have_symbol
    mov rdi, ERR_CONST_REASSIGN
    call parser_fail_code
    jmp .done
    cmp qword [parse_error_flag], 0
    jne .done
.have_symbol:
    mov rdi, rax
    call parse_assignment_after_assign
    jmp .done
.write_file_stmt:
    ; write_file(<path>, <data>)  ->  statement
    push rbx
    push r12
    call next_token                       ; past '('
    call parse_expression
    cmp qword [parse_error_flag], 0
    jne .write_file_done
    mov rbx, rax
    cmp byte [current_token], TOKEN_COMMA
    jne .write_file_error
    call next_token
    call parse_expression
    cmp qword [parse_error_flag], 0
    jne .write_file_done
    mov r12, rax
    cmp byte [current_token], TOKEN_RPAREN
    jne .write_file_error
    call next_token
    call alloc_statement
    cmp qword [parse_error_flag], 0
    jne .write_file_done
    mov rdi, rax
    push rax
    call get_stmt_ptr
    mov qword [rax], STMT_WRITE_FILE
    mov [rax+8], rbx
    mov [rax+16], r12
    pop rax
    jmp .write_file_done
.write_bytes_stmt:
    ; write_bytes(<path>, <vec_of_bytes>) -> STMT_WRITE_BYTES
    push rbx
    push r12
    call next_token                       ; past '('
    call parse_expression
    cmp qword [parse_error_flag], 0
    jne .write_file_done
    mov rbx, rax
    cmp byte [current_token], TOKEN_COMMA
    jne .write_file_error
    call next_token
    call parse_expression
    cmp qword [parse_error_flag], 0
    jne .write_file_done
    mov r12, rax
    cmp byte [current_token], TOKEN_RPAREN
    jne .write_file_error
    call next_token
    call alloc_statement
    cmp qword [parse_error_flag], 0
    jne .write_file_done
    mov rdi, rax
    push rax
    call get_stmt_ptr
    mov qword [rax], STMT_WRITE_BYTES
    mov [rax+8], rbx
    mov [rax+16], r12
    pop rax
    jmp .write_file_done
.write_file_error:
    call parser_fail
.write_file_done:
    pop r12
    pop rbx
    ret

.push_stmt:
    push rbx
    push r12
    call next_token
    call parse_expression
    cmp qword [parse_error_flag], 0
    jne .push_stmt_done
    mov rbx, rax
    cmp byte [current_token], TOKEN_COMMA
    jne .push_stmt_err
    call next_token
    call parse_expression
    cmp qword [parse_error_flag], 0
    jne .push_stmt_done
    mov r12, rax
    cmp byte [current_token], TOKEN_RPAREN
    jne .push_stmt_err
    call next_token
    call record_vec_push
    call alloc_expr_node
    cmp qword [parse_error_flag], 0
    jne .push_stmt_done
    mov rdi, rax
    push rax
    call get_expr_ptr
    mov qword [rax], EXPR_VEC_PUSH
    mov [rax+8], rbx
    mov [rax+16], r12
    pop rbx
    call alloc_statement
    cmp qword [parse_error_flag], 0
    jne .push_stmt_done
    mov rdi, rax
    push rax
    call get_stmt_ptr
    mov qword [rax], STMT_EXPR
    mov [rax+8], rbx
    pop rax
    jmp .push_stmt_done
.push_stmt_err:
    call parser_fail
.push_stmt_done:
    pop r12
    pop rbx
    ret

.pop_stmt:
    push rbx
    call next_token
    call parse_expression
    cmp qword [parse_error_flag], 0
    jne .pop_stmt_done
    mov rbx, rax
    cmp byte [current_token], TOKEN_RPAREN
    jne .pop_stmt_err
    call next_token
    call alloc_expr_node
    cmp qword [parse_error_flag], 0
    jne .pop_stmt_done
    mov rdi, rax
    push rax
    call get_expr_ptr
    mov qword [rax], EXPR_VEC_POP
    mov [rax+8], rbx
    pop rbx
    call alloc_statement
    cmp qword [parse_error_flag], 0
    jne .pop_stmt_done
    mov rdi, rax
    push rax
    call get_stmt_ptr
    mov qword [rax], STMT_EXPR
    mov [rax+8], rbx
    pop rax
    jmp .pop_stmt_done
.pop_stmt_err:
    call parser_fail
.pop_stmt_done:
    pop rbx
    ret

.free_stmt:
    push rbx
    call next_token
    call parse_expression
    cmp qword [parse_error_flag], 0
    jne .pop_stmt_done
    mov rbx, rax
    cmp byte [current_token], TOKEN_RPAREN
    jne .pop_stmt_err
    call next_token
    call alloc_expr_node
    cmp qword [parse_error_flag], 0
    jne .pop_stmt_done
    mov rdi, rax
    push rax
    call get_expr_ptr
    mov qword [rax], EXPR_FREE
    mov [rax+8], rbx
    pop rbx
    mov rdi, rbx
    mov rsi, TYPE_INT
    push rbx
    call set_expr_type
    pop rbx
    call alloc_statement
    cmp qword [parse_error_flag], 0
    jne .pop_stmt_done
    mov rdi, rax
    push rax
    call get_stmt_ptr
    mov qword [rax], STMT_EXPR
    mov [rax+8], rbx
    pop rax
    jmp .pop_stmt_done

.index_assign:
    ; <ident>[<expr>] = <expr>
    push rbx
    push r12
    lea rdi, [stmt_ident]
    call find_symbol
    cmp rax, -1
    jne .have_array_symbol
    lea rdi, [stmt_ident]
    call declare_symbol
    cmp qword [parse_error_flag], 0
    jne .index_assign_done
.have_array_symbol:
    mov rdi, rax
    call create_variable_expr
    cmp qword [parse_error_flag], 0
    jne .index_assign_done
    mov rbx, rax
    cmp qword [legacy_depth],0
    jne .mutable
    mov rdi,rbx
    call get_expr_type
    cmp rax,TYPE_INT_ARRAY
    je .immutable
    cmp rax,TYPE_STR_ARRAY
    je .immutable
    cmp rax,TYPE_STRUCT_ARRAY_BASE
    jb .mutable
.immutable:
    mov edi,ERR_IMMUTABLE
    call parser_fail_code
    jmp .index_assign_done
.mutable:
    call next_token
    call parse_expression
    cmp qword [parse_error_flag], 0
    jne .index_assign_done
    mov r12, rax
    cmp byte [current_token], TOKEN_RBRACKET
    jne .index_assign_error
    call next_token
    cmp byte [current_token], TOKEN_DOT
    jne .index_assign_check_eq
    ; <ident>[<expr>].field = <expr> / <ident>[<expr>].method(...)
    mov rdi, rbx
    mov rsi, r12
    call create_index_expr
    cmp qword [parse_error_flag], 0
    jne .index_assign_done
    mov rbx, rax
    push r13
    jmp .field_assign_loop
.index_assign_check_eq:
    movzx eax, byte [current_token]
    cmp al, TOKEN_ASSIGN
    je .index_assign_plain
    cmp al, TOKEN_PLUS_ASSIGN
    je .idx_comp_add
    cmp al, TOKEN_MINUS_ASSIGN
    je .idx_comp_sub
    cmp al, TOKEN_MUL_ASSIGN
    je .idx_comp_mul
    cmp al, TOKEN_DIV_ASSIGN
    je .idx_comp_div
    cmp al, TOKEN_MOD_ASSIGN
    je .idx_comp_mod
    cmp al, TOKEN_AND_ASSIGN
    je .idx_comp_and
    cmp al, TOKEN_OR_ASSIGN
    je .idx_comp_or
    cmp al, TOKEN_XOR_ASSIGN
    je .idx_comp_xor
    cmp al, TOKEN_SHL_ASSIGN
    je .idx_comp_shl
    cmp al, TOKEN_SHR_ASSIGN
    je .idx_comp_shr
    cmp al, TOKEN_PLUS_PLUS
    je .idx_inc
    cmp al, TOKEN_MINUS_MINUS
    je .idx_dec
    jmp .index_assign_error
.idx_comp_add:
    mov rax, OP_ADD
    jmp .idx_comp_do
.idx_comp_sub:
    mov rax, OP_SUB
    jmp .idx_comp_do
.idx_comp_mul:
    mov rax, OP_MUL
    jmp .idx_comp_do
.idx_comp_div:
    mov rax, OP_DIV
    jmp .idx_comp_do
.idx_comp_mod:
    mov rax, OP_MOD
    jmp .idx_comp_do
.idx_comp_and:
    mov rax, OP_BIT_AND
    jmp .idx_comp_do
.idx_comp_or:
    mov rax, OP_BIT_OR
    jmp .idx_comp_do
.idx_comp_xor:
    mov rax, OP_BIT_XOR
    jmp .idx_comp_do
.idx_comp_shl:
    mov rax, OP_SHL
    jmp .idx_comp_do
.idx_comp_shr:
    mov rax, OP_SHR
.idx_comp_do:
    push rax
    call next_token
    call parse_expression
    jmp .make_compound
.idx_inc:
    mov eax,OP_ADD
    jmp .idx_incdec_do
.idx_dec:
    mov eax,OP_SUB
.idx_incdec_do:
    push rax
    call next_token
    mov qword [token_number_decimals],0
    mov edi,1
    call create_number_expr
.make_compound:
    pop rcx
    cmp qword [parse_error_flag],0
    jne .index_assign_done
    mov rdx,rax
    mov rsi,r12
    mov rdi,rbx
    call compound_index
    jmp .index_assign_done
.index_assign_plain:
    call next_token
    call parse_expression
    cmp qword [parse_error_flag], 0
    jne .index_assign_done
    mov rdx, rax
    mov rsi, r12
    mov rdi, rbx
    call create_index_assign_statement
    jmp .index_assign_done
.index_assign_error:
    call parser_fail
.index_assign_done:
    pop r12
    pop rbx
    ret

.call_direct:
    lea rdi, [stmt_ident]
    call find_function
    cmp rax, -1
    je .check_indirect_stmt_call
    push rax
    mov rdi, rax
    call check_function_visibility
    pop rax
    cmp qword [parse_error_flag], 0
    jne .done
    mov rdi, rax
    call parse_call_after_lparen
    jmp .done
.check_indirect_stmt_call:
    lea rdi, [stmt_ident]
    call find_symbol
    cmp rax, -1
    je .declare_from_ident
    mov rdi, rax
    call create_variable_expr
    cmp qword [parse_error_flag], 0
    jne .done
    push rax                              ; callee expr
    call parse_indirect_call_args
    cmp qword [parse_error_flag], 0
    jne .ind_stmt_pop_err
    push rdx                              ; arg_start
    push rax                              ; arg_count
    call alloc_expr_node
    cmp qword [parse_error_flag], 0
    jne .ind_stmt_pop3_err
    mov rdi, rax
    push rax
    call get_expr_ptr
    pop rcx                               ; new expr idx
    pop r8                                ; arg_count
    pop r9                                ; arg_start
    pop r10                               ; callee expr
    mov qword [rax], EXPR_INDIRECT_CALL
    mov [rax+8], r10
    mov [rax+16], r9
    mov [rax+24], r8
    push rcx
    call alloc_statement
    pop rcx
    cmp qword [parse_error_flag], 0
    jne .done
    mov rdi, rax
    push rax
    push rcx
    call get_stmt_ptr
    pop rcx
    mov qword [rax], STMT_EXPR
    mov [rax+8], rcx
    pop rax
    jmp .done
.ind_stmt_pop3_err:
    pop rdx
    pop rdx
.ind_stmt_pop_err:
    pop rdx
    jmp .done
.declare_from_ident:
    ; Spec form without the `fn` keyword:  add(a, b) => a + b
    ; An unknown name followed by "(" is a function declaration.
    lea rdi, [stmt_ident]
    call parse_function_after_name
    ; A declaration produces no statement, so tell the caller there is none.
    mov rax, -1
    jmp .done
.call_dotted:
    ; Check mem.write(addr, val)
    lea rdi, [stmt_ident]
    lea rsi, [builtin_mem_name]
    call str_eq_literal
    test rax, rax
    jz .call_dotted_not_mem
    call next_token                       ; past '.'
    cmp byte [current_token], TOKEN_WRITE
    je .mem_write_ok
    cmp byte [current_token], TOKEN_IDENT
    jne .call_error
    lea rdi, [token_text]
    lea rsi, [builtin_write_name]
    call str_eq_literal
    test rax, rax
    jz .call_error
.mem_write_ok:
    call next_token                       ; past 'write'
    cmp byte [current_token], TOKEN_LPAREN
    jne .call_error
    call next_token                       ; past '('
    call parse_expression
    cmp qword [parse_error_flag], 0
    jne .done
    push rax                              ; addr expr
    cmp byte [current_token], TOKEN_COMMA
    jne .mem_write_pop_err
    call next_token
    call parse_expression
    cmp qword [parse_error_flag], 0
    jne .mem_write_pop_err
    push rax                              ; val expr
    cmp byte [current_token], TOKEN_RPAREN
    jne .mem_write_pop2_err
    call next_token                       ; past ')'
    call alloc_statement
    cmp qword [parse_error_flag], 0
    jne .mem_write_pop2_err
    mov rdi, rax
    push rax
    call get_stmt_ptr
    pop rcx
    pop r8                                ; val
    pop r9                                ; addr
    mov qword [rax], STMT_MEM_WRITE
    mov [rax+8], r9
    mov [rax+16], r8
    mov rax, rcx
    jmp .done
.mem_write_pop2_err:
    pop rax
.mem_write_pop_err:
    pop rax
    jmp .call_error
.call_dotted_not_mem:
    ; Check if stmt_ident is a struct variable (p.x = val or r.origin.x = val)
    lea rdi, [stmt_ident]
    call find_symbol
    cmp rax, -1
    je .call_dotted_fn
    push rbx
    push r12
    push r13
    mov rdi, rax
    call create_variable_expr
    cmp qword [parse_error_flag], 0
    jne .field_assign_done
    mov rbx, rax                          ; current receiver expr
.field_assign_loop:
    mov rdi, rbx
    call get_expr_type
    cmp rax, TYPE_DLL
    je .field_dll_call_stmt
    cmp rax, TYPE_STRUCT_BASE
    jb .field_assign_err
    sub rax, TYPE_STRUCT_BASE
    jmp .field_struct_dot
.field_dll_call_stmt:
    call next_token                       ; past '.'
    cmp byte [current_token], TOKEN_IDENT
    jne .field_assign_err
    lea rdi, [token_text]
    call alloc_string_literal
    cmp qword [parse_error_flag], 0
    jne .field_assign_done
    mov rdi, rax
    call create_string_expr
    cmp qword [parse_error_flag], 0
    jne .field_assign_done
    mov r12, rax                          ; proc_name expr
    call next_token                       ; past ProcName
    cmp byte [current_token], TOKEN_LPAREN
    jne .field_assign_err
    mov rdi, r12
    call parse_dll_call_args
    cmp qword [parse_error_flag], 0
    jne .field_assign_done
    mov r12, rdx
    mov r13, rax
    call alloc_expr_node
    cmp qword [parse_error_flag], 0
    jne .field_assign_done
    mov rdi, rax
    push rax
    call get_expr_ptr
    mov qword [rax], EXPR_DLL_CALL
    mov [rax+8], rbx
    mov [rax+16], r12
    mov [rax+24], r13
    pop rbx
    call alloc_statement
    cmp qword [parse_error_flag], 0
    jne .field_assign_done
    mov rdi, rax
    push rax
    call get_stmt_ptr
    mov qword [rax], STMT_EXPR
    mov [rax+8], rbx
    pop rax
    jmp .field_assign_done
.field_struct_dot:
    mov r12, rax                          ; struct_idx
    call next_token                       ; past '.'
    cmp byte [current_token], TOKEN_IDENT
    jne .field_assign_err
    mov rdi, r12
    lea rsi, [token_text]
    call find_struct_field                ; rax = field_idx, rdx = field_type
    cmp rax, -1
    je .field_try_method
    mov r12, rax                          ; field_idx
    mov r13, rdx                          ; field_type
    call next_token                       ; past field name
    cmp byte [current_token], TOKEN_DOT
    jne .field_assign_store
    ; Intermediate field in chain: wrap rbx = rbx[field_idx]
    mov qword [token_number_decimals], 0
    mov rdi, r12
    call create_number_expr
    cmp qword [parse_error_flag], 0
    jne .field_assign_done
    mov rsi, rax
    mov rdi, rbx
    call create_index_expr
    cmp qword [parse_error_flag], 0
    jne .field_assign_done
    mov rbx, rax
    mov rdi, rax
    mov rsi, r13
    call set_expr_type
    jmp .field_assign_loop
.field_try_method:
    mov rdi, r12
    lea rsi, [token_text]
    call build_method_name
    lea rdi, [method_mangle_buf]
    call find_function
    cmp rax, -1
    je .field_assign_err
    mov r12, rax
    mov rdi, r12
    call check_function_visibility
    cmp qword [parse_error_flag], 0
    jne .field_assign_done
    call next_token                       ; past method name
    cmp byte [current_token], TOKEN_LPAREN
    jne .field_assign_err
    mov rdi, r12
    mov rsi, rbx
    call parse_method_call_args
    cmp qword [parse_error_flag], 0
    jne .field_assign_done
    mov rdi, r12
    mov rsi, rdx
    mov rdx, rax
    call create_call_statement
    jmp .field_assign_done
.field_assign_store:
    movzx eax, byte [current_token]
    cmp al, TOKEN_ASSIGN
    je .field_plain_assign
    cmp al, TOKEN_PLUS_ASSIGN
    je .field_comp_add
    cmp al, TOKEN_MINUS_ASSIGN
    je .field_comp_sub
    cmp al, TOKEN_MUL_ASSIGN
    je .field_comp_mul
    cmp al, TOKEN_DIV_ASSIGN
    je .field_comp_div
    jmp .field_assign_err
.field_comp_add:
    mov r13, OP_ADD
    jmp .field_comp_do
.field_comp_sub:
    mov r13, OP_SUB
    jmp .field_comp_do
.field_comp_mul:
    mov r13, OP_MUL
    jmp .field_comp_do
.field_comp_div:
    mov r13, OP_DIV
.field_comp_do:
    call next_token                       ; past op=
    push r13
    call parse_expression
    pop r13
    cmp qword [parse_error_flag], 0
    jne .field_assign_done
    push rax                              ; rhs expr
    mov qword [token_number_decimals], 0
    mov rdi, r12
    call create_number_expr
    cmp qword [parse_error_flag], 0
    jne .field_comp_pop_err
    push rax                              ; field idx expr
    mov rsi, rax
    mov rdi, rbx
    call create_index_expr                ; lhs = rbx[field_idx]
    cmp qword [parse_error_flag], 0
    jne .field_comp_pop2_err
    pop rcx                               ; idx expr
    pop rdx                               ; rhs expr
    push rcx
    mov rdi, r13                          ; op
    mov rsi, rax                          ; lhs
    call create_binary_expr               ; rax = lhs op rhs
    pop rsi                               ; idx expr
    cmp qword [parse_error_flag], 0
    jne .field_assign_done
    mov rdx, rax
    mov rdi, rbx
    call create_index_assign_statement
    jmp .field_assign_done
.field_comp_pop2_err:
    pop rcx
.field_comp_pop_err:
    pop rcx
    jmp .field_assign_done
.field_plain_assign:
    call next_token                       ; past '='
    call parse_expression
    cmp qword [parse_error_flag], 0
    jne .field_assign_done
    mov r13, rax                          ; value expr
    mov qword [token_number_decimals], 0
    mov rdi, r12
    call create_number_expr
    cmp qword [parse_error_flag], 0
    jne .field_assign_done
    mov rdx, r13
    mov rsi, rax
    mov rdi, rbx
    call create_index_assign_statement
    jmp .field_assign_done
.field_assign_err:
    call parser_fail
.field_assign_done:
    pop r13
    pop r12
    pop rbx
    jmp .done

.call_dotted_fn:
    ; Check StructName.static_method(...) first
    lea rdi, [stmt_ident]
    call find_struct
    cmp rax, -1
    je .call_dotted_fn_mod
    push rax
    call next_token
    cmp byte [current_token], TOKEN_IDENT
    jne .call_dotted_fn_pop_err
    pop rdi
    lea rsi, [token_text]
    call build_method_name
    call next_token
    cmp byte [current_token], TOKEN_LPAREN
    jne .call_error
    lea rdi, [method_mangle_buf]
    call find_function
    cmp rax, -1
    je .call_error
    push rax
    mov rdi, rax
    call check_function_visibility
    pop rax
    cmp qword [parse_error_flag], 0
    jne .done
    mov rdi, rax
    call parse_call_expr_after_lparen
    cmp qword [parse_error_flag], 0
    jne .done
    push rax
    call alloc_statement
    pop rcx
    cmp qword [parse_error_flag], 0
    jne .done
    mov rdi, rax
    push rax
    push rcx
    call get_stmt_ptr
    pop rcx
    mov qword [rax], STMT_EXPR
    mov [rax+8], rcx
    pop rax
    jmp .done
.call_dotted_fn_pop_err:
    pop rax
    jmp .call_error
.call_dotted_fn_mod:
    call next_token
    cmp byte [current_token], TOKEN_IDENT
    jne .call_error
    call copy_current_ident
    call next_token
    cmp byte [current_token], TOKEN_LPAREN
    jne .call_error
    lea rdi, [stmt_ident]
    call find_function
    cmp rax, -1
    je .call_error
    push rax
    mov rdi, rax
    call check_function_visibility
    pop rax
    cmp qword [parse_error_flag], 0
    jne .done
    mov rdi, rax
    call parse_call_after_lparen
    jmp .done
.call_error:
    call parser_fail
.done:
    ret

; ==================== Call Arguments ====================

; Collects a parenthesised argument list into the persistent call argument pool.
; Supports positional args, named args (name: expr or name=expr), default args, and varargs (...).
; rdi = callee function index, current token must be TOKEN_LPAREN.
; Returns: rax = argument count, rdx = start index into call_arg_pool.
parse_call_args:
    push rbx
    push r12
    push r13
    push r14
    push r15
    push rdi                              ; [rsp+96] after sub rsp,96
    sub rsp, 96                           ; 12 resolved arg slots [rsp .. rsp+88], init to -1
    xor rcx, rcx
.init_slots:
    cmp rcx, 12
    jae .init_done
    mov qword [rsp + rcx*8], -1
    inc rcx
    jmp .init_slots
.init_done:
    mov r14, [call_arg_sp]                ; scratch base for varargs trailing items
    xor r13, r13                          ; next positional index

    cmp byte [current_token], TOKEN_LPAREN
    jne .error
    call next_token                       ; consume "("
    cmp byte [current_token], TOKEN_RPAREN
    je .close

.arg_loop:
    ; Check for named argument: TOKEN_IDENT followed by ':' or '=' (not '==' or '=>')
    cmp byte [current_token], TOKEN_IDENT
    jne .positional_arg
    mov rsi, [source_ptr]
.peek_ws:
    cmp rsi, [source_size]
    jae .positional_arg
    mov al, [rsi]
    cmp al, ' '
    je .peek_ws_inc
    cmp al, 9
    je .peek_ws_inc
    jmp .peek_check
.peek_ws_inc:
    inc rsi
    jmp .peek_ws
.peek_check:
    cmp al, ':'
    je .is_named
    cmp al, '='
    jne .positional_arg
    lea rcx, [rsi + 1]
    cmp rcx, [source_size]
    jae .is_named
    mov dl, [rcx]
    cmp dl, '='
    je .positional_arg
    cmp dl, '>'
    je .positional_arg
.is_named:
    ; Look up token_text in callee's parameter names
    mov rbx, [rsp + 96]                   ; fn_idx
    mov r12, [function_param_starts + rbx*8]
    mov r15, [function_param_counts + rbx*8]
    xor rbx, rbx
.find_param_name:
    cmp rbx, r15
    jae .error
    mov rax, r12
    add rax, rbx
    shl rax, 5                            ; * 32
    lea rdi, [function_param_names]
    add rdi, rax
    lea rsi, [token_text]
    call strcmp
    test rax, rax
    jz .named_found
    inc rbx
    jmp .find_param_name
.named_found:
    push rbx                              ; target param slot
    call next_token                       ; past param name -> at ':' or '='
    call next_token                       ; past ':' or '=' -> at value expr
    call parse_expression
    pop rbx
    cmp qword [parse_error_flag], 0
    jne .abort
    cmp rbx, 12
    jae .error
    mov [rsp + rbx*8], rax
    jmp .after_one_arg

.positional_arg:
    call parse_expression
    cmp qword [parse_error_flag], 0
    jne .abort
    mov rbx, [rsp + 96]                   ; fn_idx
    lea rcx, [function_is_varargs]
    cmp byte [rcx + rbx], 0
    je .store_normal_pos
    ; Varargs function: fixed_count = param_counts - 1
    mov r12, [function_param_counts + rbx*8]
    dec r12
    cmp r13, r12
    jb .store_normal_pos
    ; Trailing vararg: push onto call_arg_stack
    mov rcx, [call_arg_sp]
    cmp rcx, 1024
    jge .error
    mov [call_arg_stack + rcx*8], rax
    inc qword [call_arg_sp]
    inc r13
    jmp .after_one_arg
.store_normal_pos:
    cmp r13, 12
    jae .arity_error
    mov [rsp + r13*8], rax
    inc r13
.after_one_arg:
    cmp byte [current_token], TOKEN_COMMA
    jne .expect_close
    call next_token
    jmp .arg_loop
.expect_close:
    cmp byte [current_token], TOKEN_RPAREN
    jne .error
.close:
    call next_token                       ; consume ")"
    mov rbx, [rsp + 96]                   ; callee fn_idx
    cmp rbx, [function_count]
    jae .error
    mov r15, [function_param_counts + rbx*8]  ; expected param count
    mov r12, [function_param_starts + rbx*8]

    ; If varargs, pack call_arg_stack[r14..call_arg_sp] into EXPR_TUPLE at slot (r15-1)
    lea rcx, [function_is_varargs]
    cmp byte [rcx + rbx], 0
    je .fill_defaults
    mov rcx, [call_arg_sp]
    sub rcx, r14                          ; va_count
    push rcx
    mov rdi, [array_item_count]           ; pool start
    push rdi
    xor rdx, rdx
.va_copy:
    cmp rdx, [rsp+8]
    jae .va_make_node
    mov rax, r14
    add rax, rdx
    mov rax, [call_arg_stack + rax*8]
    mov rbx, [array_item_count]
    cmp rbx, 8192
    jge .va_pop2_err
    lea rsi, [array_item_pool]
    mov [rsi + rbx*8], rax
    inc qword [array_item_count]
    inc rdx
    jmp .va_copy
.va_pop2_err:
    pop rdi
    pop rcx
    jmp .error
.va_make_node:
    mov rax, [array_item_count]
    mov [checked_program_array_pool_count], rax
    call alloc_expr_node
    cmp qword [parse_error_flag], 0
    jne .va_pop2_abort
    mov rdi, rax
    push rax
    call get_expr_ptr
    pop rcx                               ; expr idx
    pop rdi                               ; pool start
    pop rdx                               ; va_count
    mov qword [rax], EXPR_TUPLE
    mov [rax+8], rdi
    mov [rax+16], rdx
    mov rdi, rcx
    mov rsi, TYPE_INT_ARRAY
    push rcx
    call set_expr_type
    pop rcx
    mov rax, r15
    dec rax
    mov [rsp + rax*8], rcx
    jmp .fill_defaults
.va_pop2_abort:
    pop rdi
    pop rcx
    jmp .abort

.fill_defaults:
    ; Fill missing slots from function_param_defaults[r12 + k]; fail with ERR_ARITY if required
    xor rcx, rcx
.def_loop:
    cmp rcx, r15
    jae .check_extra
    cmp qword [rsp + rcx*8], -1
    jne .def_next
    mov rax, r12
    add rax, rcx
    lea rdx, [function_param_defaults]
    mov rax, [rdx + rax*8]
    cmp rax, -1
    je .arity_error
    mov [rsp + rcx*8], rax
.def_next:
    inc rcx
    jmp .def_loop
.check_extra:
    ; Non-varargs: reject if more positional args were given than param count
    mov rbx, [rsp + 96]
    lea rcx, [function_is_varargs]
    cmp byte [rcx + rbx], 0
    jne .copy_to_pool
    cmp r13, r15
    ja .arity_error

.copy_to_pool:
    mov r12, [call_arg_count]             ; persistent start index
    lea rax, [r12 + r15]
    cmp rax, 32768
    ja .error
    xor rbx, rbx
.copy_loop:
    cmp rbx, r15
    jae .copied
    mov rax, [rsp + rbx*8]
    mov rcx, r12
    add rcx, rbx
    mov [call_arg_pool + rcx*8], rax
    inc rbx
    jmp .copy_loop
.copied:
    add [call_arg_count], r15
    mov rax, [call_arg_count]
    mov [checked_program_call_arg_count], rax
    mov [call_arg_sp], r14
    mov rax, r15
    mov rdx, r12
    jmp .done
.abort:
    mov [call_arg_sp], r14
    jmp .done
.arity_error:
    mov [call_arg_sp], r14
    mov rdi, ERR_ARITY
    call parser_fail_code
    jmp .done
.error:
    mov [call_arg_sp], r14
    call parser_fail
.done:
    add rsp, 96
    pop rdi
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

parse_call_after_lparen:
    ; rdi = function index, current token = TOKEN_LPAREN
    call parse_call_args
    cmp qword [parse_error_flag], 0
    jne .done
    mov rsi, rdx
    mov rdx, rax
    call create_call_statement
.done:
    ret

; Same as parse_call_args, but prepends rsi (receiver expr) as slot 0 (supports named & default args).
; rdi = function index, rsi = receiver expr index, current token = TOKEN_LPAREN.
; Returns: rax = total arg count, rdx = start index into call_arg_pool.
parse_method_call_args:
    push rbx
    push r12
    push r13
    push r14
    push r15
    push rdi                              ; [rsp+96] after sub rsp,96
    sub rsp, 96
    xor rcx, rcx
.m_init:
    cmp rcx, 12
    jae .m_init_done
    mov qword [rsp + rcx*8], -1
    inc rcx
    jmp .m_init
.m_init_done:
    mov [rsp], rsi                        ; slot 0 = self receiver
    mov r13, 1                            ; next positional index = 1

    cmp byte [current_token], TOKEN_LPAREN
    jne .m_error
    call next_token                       ; consume "("
    cmp byte [current_token], TOKEN_RPAREN
    je .m_close
.m_arg_loop:
    cmp byte [current_token], TOKEN_IDENT
    jne .m_pos_arg
    mov rsi, [source_ptr]
.m_peek_ws:
    cmp rsi, [source_size]
    jae .m_pos_arg
    mov al, [rsi]
    cmp al, ' '
    je .m_peek_inc
    cmp al, 9
    je .m_peek_inc
    jmp .m_peek_chk
.m_peek_inc:
    inc rsi
    jmp .m_peek_ws
.m_peek_chk:
    cmp al, ':'
    je .m_is_named
    cmp al, '='
    jne .m_pos_arg
    lea rcx, [rsi + 1]
    cmp rcx, [source_size]
    jae .m_is_named
    mov dl, [rcx]
    cmp dl, '='
    je .m_pos_arg
    cmp dl, '>'
    je .m_pos_arg
.m_is_named:
    mov rbx, [rsp + 96]
    mov r12, [function_param_starts + rbx*8]
    mov r15, [function_param_counts + rbx*8]
    xor rbx, rbx
.m_find_name:
    cmp rbx, r15
    jae .m_error
    mov rax, r12
    add rax, rbx
    shl rax, 5
    lea rdi, [function_param_names]
    add rdi, rax
    lea rsi, [token_text]
    call strcmp
    test rax, rax
    jz .m_named_ok
    inc rbx
    jmp .m_find_name
.m_named_ok:
    push rbx
    call next_token
    call next_token
    call parse_expression
    pop rbx
    cmp qword [parse_error_flag], 0
    jne .m_done
    cmp rbx, 12
    jae .m_error
    mov [rsp + rbx*8], rax
    jmp .m_after_arg
.m_pos_arg:
    call parse_expression
    cmp qword [parse_error_flag], 0
    jne .m_done
    cmp r13, 12
    jae .m_arity_error
    mov [rsp + r13*8], rax
    inc r13
.m_after_arg:
    cmp byte [current_token], TOKEN_COMMA
    jne .m_expect_close
    call next_token
    jmp .m_arg_loop
.m_expect_close:
    cmp byte [current_token], TOKEN_RPAREN
    jne .m_error
.m_close:
    call next_token
    mov rbx, [rsp + 96]
    cmp rbx, [function_count]
    jae .m_error
    mov r15, [function_param_counts + rbx*8]
    mov r12, [function_param_starts + rbx*8]
    xor rcx, rcx
.m_def_loop:
    cmp rcx, r15
    jae .m_chk_extra
    cmp qword [rsp + rcx*8], -1
    jne .m_def_next
    mov rax, r12
    add rax, rcx
    lea rdx, [function_param_defaults]
    mov rax, [rdx + rax*8]
    cmp rax, -1
    je .m_arity_error
    mov [rsp + rcx*8], rax
.m_def_next:
    inc rcx
    jmp .m_def_loop
.m_chk_extra:
    cmp r13, r15
    ja .m_arity_error
    mov r12, [call_arg_count]
    lea rax, [r12 + r15]
    cmp rax, 32768
    ja .m_error
    xor rbx, rbx
.m_copy_loop:
    cmp rbx, r15
    jae .m_copied
    mov rax, [rsp + rbx*8]
    mov rcx, r12
    add rcx, rbx
    mov [call_arg_pool + rcx*8], rax
    inc rbx
    jmp .m_copy_loop
.m_copied:
    add [call_arg_count], r15
    mov rax, [call_arg_count]
    mov [checked_program_call_arg_count], rax
    mov rax, r15
    mov rdx, r12
    jmp .m_done
.m_arity_error:
    mov rdi, ERR_ARITY
    call parser_fail_code
    jmp .m_done
.m_error:
    call parser_fail
.m_done:
    add rsp, 96
    pop rdi
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

parse_call_expr_after_lparen:
    ; rdi = function index, current token = TOKEN_LPAREN
    call parse_call_args
    cmp qword [parse_error_flag], 0
    jne .done
    mov rsi, rdx
    mov rdx, rax
    call create_call_expr
    cmp qword [parse_error_flag], 0
    jne .done
    mov rdi, rax
    call maybe_index                   ; f()[i] indexes the returned block
    cmp qword [parse_error_flag], 0
    jne .done
    mov rdi, rax
    call maybe_try                     ; f()? propagates a Result
.done:
    ret

parse_print_statement:
    push rbx
    push r12
    push r13
    xor r13, r13
    mov r12, [print_item_count]

    call next_token
    cmp byte [current_token], TOKEN_LPAREN
    jne .parse_first
    mov r13, 1
    call next_token

.parse_first:
    call parse_expression
    cmp qword [parse_error_flag], 0
    jne .done
    mov rdi, rax
    call store_print_item
    cmp qword [parse_error_flag], 0
    jne .done

.item_loop:
    cmp byte [current_token], TOKEN_COMMA
    jne .after_items
    call next_token
    call parse_expression
    cmp qword [parse_error_flag], 0
    jne .done
    mov rdi, rax
    call store_print_item
    cmp qword [parse_error_flag], 0
    jne .done
    jmp .item_loop

.after_items:
    cmp r13, 0
    je .emit
    cmp byte [current_token], TOKEN_RPAREN
    jne .error
    call next_token

.emit:
    mov rax, [print_item_count]
    sub rax, r12
    mov rdi, r12
    mov rsi, rax
    call create_print_statement
    jmp .done

.error:
    call parser_fail
.done:
    pop r13
    pop r12
    pop rbx
    ret

parse_block:
    push rbx
    push r12
    push r13
    mov rbx, -1
    mov r12, -1

    cmp byte [current_token], TOKEN_LBRACE
    jne .error
    call next_token

.loop:
    cmp byte [current_token], TOKEN_RBRACE
    je .close
    cmp byte [current_token], TOKEN_EOF
    je .error
    call parse_statement
    cmp qword [parse_error_flag], 0
    jne .done
    mov r13, rax
    cmp r13, -1
    je .loop
    cmp rbx, -1
    jne .append
    mov rbx, r13
    mov r12, r13
    jmp .loop
.append:
    mov rdi, r12
    mov rsi, r13
    call link_statements
    mov r12, r13
    jmp .loop

.close:
    call next_token
    mov rax, rbx
    jmp .done

.error:
    call parser_fail
.done:
    pop r13
    pop r12
    pop rbx
    ret

parse_import_statement:
    ; Supported forms:
    ;   import "path" [as alias]
    ;   import std.io [as alias]
    call next_token
    cmp byte [current_token], TOKEN_STRING
    je .after_path
    cmp byte [current_token], TOKEN_IDENT
    jne .error
.dotted_mod:
    call next_token
    cmp byte [current_token], TOKEN_DOT
    jne .check_alias
    call next_token
    cmp byte [current_token], TOKEN_IDENT
    jne .error
    jmp .dotted_mod
.after_path:
    call next_token
.check_alias:
    cmp byte [current_token], TOKEN_AS
    jne .done
    call next_token
    cmp byte [current_token], TOKEN_IDENT
    jne .error
    call next_token
    ret

.done:
    ret

.error:
    jmp parser_fail

parse_main_block:
    call next_token
    cmp byte [current_token], TOKEN_LBRACE
    jne .error
    call parse_block
    ret

.error:
    jmp parser_fail

; A foreign declaration carries a link name and a fixed scalar arity.
parse_external_function:
    push rbx
    call next_token
    cmp byte [current_token],TOKEN_FN
    jne .bad
    call next_token
    cmp byte [current_token],TOKEN_IDENT
    jne .bad
    lea rdi,[token_text]
    call find_function
    cmp rax,-1
    jne .bad
    lea rdi,[token_text]
    call declare_function
    cmp qword [parse_error_flag],0
    jne .end
    mov rbx,rax
    mov byte [function_external+rbx],1
    inc qword [external_count]
    mov qword [function_param_counts+rbx*8],0
    call next_token
    cmp byte [current_token],TOKEN_LPAREN
    jne .bad
    call next_token
    cmp byte [current_token],TOKEN_RPAREN
    je .close
.param:
    cmp byte [current_token],TOKEN_IDENT
    jne .bad
    inc qword [function_param_counts+rbx*8]
    cmp qword [function_param_counts+rbx*8],12
    ja .bad
    call next_token
    cmp byte [current_token],TOKEN_COLON
    jne .next
    call next_token
    call parse_type_annotation
    imul rcx,rbx,12
    add rcx,[function_param_counts+rbx*8]
    mov [foreign_types+rcx-1],al
.next:
    cmp byte [current_token],TOKEN_COMMA
    jne .close
    call next_token
    jmp .param
.close:
    cmp byte [current_token],TOKEN_RPAREN
    jne .bad
    call next_token
    cmp byte [current_token],TOKEN_MINUS
    jne .end
    call next_token
    cmp byte [current_token],TOKEN_GT
    jne .bad
    call next_token
    call parse_type_annotation
    mov [function_return_type+rbx*8],rax
    jmp .end
.bad:
    call parser_fail
.end:
    pop rbx
    ret

parse_fn_definition:
    ; Supported forms:
    ;   fn name(a, b) { ... }
    ;   fn name(a, b) -> T { ... }
    ;   fn name(a, b) => expr
    ;   fn name(a, b) => { ... }
    ; The bare `name(a, b) => ...` form is handled from parse_ident_statement.
    call next_token
    cmp byte [current_token], TOKEN_IDENT
    je .have_name
    cmp byte [current_token], TOKEN_MAIN
    jne .error
.have_name:
    call copy_current_ident
    call next_token
    cmp byte [current_token], TOKEN_LT
    je .generic_fn_def
    lea rdi, [stmt_ident]
    call parse_function_after_name
    ret
.generic_fn_def:
    call parse_generic_fn_definition
    ret
.error:
    jmp parser_fail

; Declares and parses one function. rdi = name string, current token is the
; token right after the name (normally TOKEN_LPAREN).
parse_function_after_name:
    push rbx
    push r13
    push r14
    push r15

    call declare_function
    cmp qword [parse_error_flag], 0
    jne .done
    mov rbx, rax
    cmp byte [function_external+rbx],0
    jne .error
    mov [declaring_function_index], rbx
    mov qword [function_body_indices + rbx*8], -1

    mov qword [in_function_scope], 1
    mov r13, [function_param_pool_count]
    mov [function_param_starts + rbx*8], r13
    mov qword [function_param_counts + rbx*8], 0

    ; The function named "main" becomes the implicit entry point.
    lea rdi, [stmt_ident]
    lea rsi, [keyword_main]
    call str_eq_literal
    test rax, rax
    jz .not_main
    mov [checked_program_main_function], rbx
.not_main:

    cmp byte [current_token], TOKEN_LPAREN
    jne .error
    xor r14, r14                 ; parameter count
    call next_token
    cmp byte [current_token], TOKEN_RPAREN
    je .params_done

.param_loop:
    ; Check varargs `...`
    cmp byte [current_token], TOKEN_DOT
    je .param_varargs
    cmp byte [current_token], TOKEN_IDENT
    jne .error
    call copy_current_ident
    lea rdi, [stmt_ident]
    call declare_symbol
    cmp qword [parse_error_flag], 0
    jne .done
    mov r15, rax                ; save parameter symbol index
    mov rcx, [function_param_pool_count]
    cmp rcx, 2048
    jge .error
    mov [function_param_slot_pool + rcx*8], rax
    ; Record parameter name and default=-1
    push rcx
    lea rdx, [function_param_defaults]
    mov qword [rdx + rcx*8], -1
    mov rax, rcx
    shl rax, 5
    lea rdi, [function_param_names]
    add rdi, rax
    lea rsi, [stmt_ident]
    call strcpy
    pop rcx
    inc qword [function_param_pool_count]
    inc r14
    cmp r14, 12                 ; 4 register slots + 8 stack slots
    jg .error
    push rcx                    ; save param pool index for optional default value
    call next_token

    ; Optional type annotation `: T` is parsed and enforced on calls.
    cmp byte [current_token], TOKEN_COLON
    jne .maybe_auto_self
    call next_token
    call parse_type_annotation
    cmp qword [parse_error_flag], 0
    jne .param_pop_done
    test rax, rax
    jz .after_type
    mov rcx,[annotation_extent]
    mov [symbol_extent+r15*8],rcx
    lea rcx, [symbol_type]
    mov [rcx + r15*8], rax
    lea rcx, [symbol_annotated]
    mov byte [rcx + r15], 1
    jmp .after_type
.maybe_auto_self:
    cmp qword [current_impl_struct], -1
    je .after_type
    cmp r14, 1
    jne .after_type
    lea rdi, [stmt_ident]
    lea rsi, [keyword_self]
    call str_eq_literal
    test rax, rax
    jz .after_type
    mov rax, [current_impl_struct]
    add rax, TYPE_STRUCT_BASE
    lea rcx, [symbol_type]
    mov [rcx + r15*8], rax
    lea rcx, [symbol_annotated]
    mov byte [rcx + r15], 1
.after_type:
    ; Optional default value: `= expr`
    pop rcx                     ; param pool index
    cmp byte [symbol_annotated+r15],0
    jne .typed_parameter
    cmp qword [legacy_depth],0
    jne .typed_parameter
    cmp byte [allow_infer],0
    jne .typed_parameter
    mov edi,ERR_ANNOTATION
    call parser_fail_code
    jmp .done
.typed_parameter:
    cmp byte [current_token], TOKEN_ASSIGN
    jne .after_default
    push rcx
    call next_token
    call parse_expression
    pop rcx
    cmp qword [parse_error_flag], 0
    jne .done
    lea rdx, [function_param_defaults]
    mov [rdx + rcx*8], rax
.after_default:
    cmp byte [current_token], TOKEN_COMMA
    jne .params_done
    call next_token
    jmp .param_loop
.param_pop_done:
    pop rcx
    jmp .done
.param_varargs:
    ; Consume `...` and add hidden `__va` array parameter
    call next_token
    cmp byte [current_token], TOKEN_DOT
    jne .error
    call next_token
    cmp byte [current_token], TOKEN_DOT
    jne .error
    call next_token
    lea rcx, [function_is_varargs]
    mov byte [rcx + rbx], 1
    lea rdi, [va_sym_name]
    call declare_symbol
    cmp qword [parse_error_flag], 0
    jne .done
    mov r15, rax
    lea rcx, [symbol_type]
    mov qword [rcx + r15*8], TYPE_INT_ARRAY
    mov rcx, [function_param_pool_count]
    cmp rcx, 2048
    jge .error
    mov [function_param_slot_pool + rcx*8], r15
    lea rdx, [function_param_defaults]
    mov qword [rdx + rcx*8], -1
    inc qword [function_param_pool_count]
    inc r14
    jmp .params_done

.params_done:
    cmp byte [current_token], TOKEN_RPAREN
    jne .error
    mov [function_param_counts + rbx*8], r14
    call next_token

    ; Optional `-> ReturnType` annotation is parsed and enforced on returns.
    cmp byte [current_token], TOKEN_MINUS
    jne .check_arrow
    call next_token
    cmp byte [current_token], TOKEN_GT
    jne .error
    call next_token
    call parse_type_annotation
    cmp qword [parse_error_flag], 0
    jne .done
    test rax, rax
    jz .check_arrow
    lea rcx, [function_return_type]
    mov [rcx + rbx*8], rax
    lea rcx, [function_return_annotated]
    mov byte [rcx + rbx], 1

.check_arrow:
    cmp qword [legacy_depth],0
    je .body_mode
    mov byte [function_return_annotated+rbx],2
.body_mode:
    ; "=>" is lexed as TOKEN_ASSIGN followed by TOKEN_GT.
    ; Also support `add(a, b) = a + b` (single-line expression body without `>`).
    cmp byte [current_token], TOKEN_ASSIGN
    jne .plain_body
    call next_token
    cmp byte [current_token], TOKEN_GT
    jne .expr_body_parse
    call next_token
    cmp byte [current_token], TOKEN_LBRACE
    je .body
.expr_body_parse:
    ; Expression-bodied function: the body is a single return node.
    mov [current_function_index], rbx
    call parse_expression
    cmp qword [parse_error_flag], 0
    jne .expr_body_fail
    mov rdi, rax
    call create_return_statement
    mov qword [current_function_index], -1
    cmp qword [parse_error_flag], 0
    jne .done
    mov [function_body_indices + rbx*8], rax
    jmp .done
.expr_body_fail:
    mov qword [current_function_index], -1
    jmp .done

.plain_body:
    cmp byte [current_token], TOKEN_LBRACE
    jne .error

.body:
    push qword [defer_count]
    mov qword [defer_count], 0
    mov [current_function_index], rbx
    call parse_block
    mov qword [current_function_index], -1
    cmp qword [parse_error_flag], 0
    jne .body_defer_err
    ; Append any deferred statements in reverse order at function exit
    cmp qword [defer_count], 0
    je .body_no_defer
    mov rdi, rax
    call append_defers_reverse
.body_no_defer:
    pop qword [defer_count]
    mov [function_body_indices + rbx*8], rax
    jmp .done
.body_defer_err:
    pop qword [defer_count]
    jmp .done

.error:
    mov qword [current_function_index], -1
    call parser_fail
.done:
    mov qword [declaring_function_index], -1
    mov qword [in_function_scope], 0
    mov qword [parser_loop_depth], 0
    pop r15
    pop r14
    pop r13
    pop rbx
    ret

parse_for_statement:
    ; Supports:
    ;   for i in start..end { body }
    ;   for x in collection { body }
    ;   for i, x in collection { body }
    push rbx
    push r12
    push r13
    push r14
    push r15

    mov qword [for_val_sym], -1
    call next_token
    cmp byte [current_token], TOKEN_IDENT
    jne .error
    call copy_current_ident
    lea rdi, [stmt_ident]
    call declare_symbol
    cmp qword [parse_error_flag], 0
    jne .done
    mov r12, rax                  ; first variable symbol

    call next_token
    cmp byte [current_token], TOKEN_COMMA
    jne .expect_in
    call next_token
    cmp byte [current_token], TOKEN_IDENT
    jne .error
    call copy_current_ident
    lea rdi, [stmt_ident]
    call declare_symbol
    cmp qword [parse_error_flag], 0
    jne .done
    mov [for_val_sym], rax        ; second variable symbol (value)
    call next_token

.expect_in:
    cmp byte [current_token], TOKEN_IN
    jne .error
    call next_token
    call parse_expression
    cmp qword [parse_error_flag], 0
    jne .done
    mov r13, rax                  ; start expression OR collection expression

    cmp byte [current_token], TOKEN_DOT
    jne .for_collection
    mov qword [symbol_type+r12*8], TYPE_INT
    ; Range loop: must not have had a comma variable
    cmp qword [for_val_sym], -1
    jne .error
    call next_token
    cmp byte [current_token], TOKEN_DOT
    jne .error
    call next_token
    call parse_expression
    cmp qword [parse_error_flag], 0
    jne .done
    mov r14, rax                  ; end expression

    mov rax, [loop_info_count]
    cmp rax, 1024
    jge .error
    mov r15, rax
    shl rax, 4
    lea rdi, [loop_info_pool + rax]
    mov [rdi], r13
    mov [rdi+8], r14
    inc qword [loop_info_count]
    mov rax, [loop_info_count]
    mov [checked_program_loop_info_count], rax

    call push_loop_label
    call parse_block
    dec qword [parser_loop_depth]
    cmp qword [parse_error_flag], 0
    jne .done
    mov rdx, r15
    mov rsi, rax
    mov rdi, r12
    call create_for_statement
    jmp .done

.for_collection:
    ; Check if collection is a typed map ({int:int}, {int:string}, {string:int}, {string:string}).
    mov rdi, r13
    call get_expr_type
    cmp rax, TYPE_MAP
    je .for_map
    cmp rax, TYPE_MAP_STR
    je .for_map
    cmp rax, TYPE_SMAP
    je .for_map
    cmp rax, TYPE_SMAP_STR
    je .for_map

    ; Desugar `for x in coll { body }` or `for i, x in coll { body }`:
    ;   __fcN = coll
    ;   for idx in 0..len(__fcN) { x = __fcN[idx]; body }
    push qword [for_val_sym]      ; save across nested for-loops!
    mov rbx, [for_iter_count]
    inc qword [for_iter_count]
    ; Create synthetic __fcN for collection
    lea rdi, [loop_synthetic_name]
    mov byte [rdi], '_'
    mov byte [rdi+1], '_'
    mov byte [rdi+2], 'f'
    mov byte [rdi+3], 'c'
    mov rdi, rbx
    lea rsi, [runtime_number_buffer]
    call int_to_str
    lea rdi, [loop_synthetic_name + 4]
    mov rsi, rax
    call strcpy
    lea rdi, [loop_synthetic_name]
    call declare_symbol
    cmp qword [parse_error_flag], 0
    jne .coll_pop_done
    mov r14, rax                  ; r14 = __fcN symbol
    ; Assign __fcN = r13 (inherits collection type!)
    mov rdi, r14
    mov rsi, r13
    call create_assign_statement
    cmp qword [parse_error_flag], 0
    jne .coll_pop_done
    push rax                      ; [rsp] = c_assign_stmt, [rsp+8] = saved for_val_sym

    ; Determine idx_sym (r12) and val_sym (r13)
    mov rax, [rsp+8]
    cmp rax, -1
    jne .coll_two_vars
    ; Single variable: val_sym = r12, idx_sym = synthetic __fiN
    mov r13, r12
    lea rdi, [loop_synthetic_name]
    mov byte [rdi], '_'
    mov byte [rdi+1], '_'
    mov byte [rdi+2], 'f'
    mov byte [rdi+3], 'i'
    mov rdi, rbx
    lea rsi, [runtime_number_buffer]
    call int_to_str
    lea rdi, [loop_synthetic_name + 4]
    mov rsi, rax
    call strcpy
    lea rdi, [loop_synthetic_name]
    call declare_symbol
    cmp qword [parse_error_flag], 0
    jne .coll_pop2_done
    mov r12, rax                  ; idx_sym = __fiN
    jmp .coll_have_vars
.coll_two_vars:
    mov r13, rax                  ; val_sym = second ident, r12 = idx_sym
.coll_have_vars:
    ; start = 0, end = len(__fcN)
    mov qword [token_number_decimals], 0
    xor rdi, rdi
    call create_number_expr
    cmp qword [parse_error_flag], 0
    jne .coll_pop2_done
    push rax                      ; start_expr = 0
    mov rdi, r14
    call create_variable_expr
    cmp qword [parse_error_flag], 0
    jne .coll_pop3_done
    mov rdi, rax
    call create_len_expr
    cmp qword [parse_error_flag], 0
    jne .coll_pop3_done
    mov rbx, rax                  ; end_expr = len(__fcN)
    pop rax                       ; start_expr = 0

    mov r15, [loop_info_count]
    cmp r15, 1024
    jge .coll_pop2_err
    mov rcx, r15
    shl rcx, 4
    lea rdi, [loop_info_pool + rcx]
    mov [rdi], rax
    mov [rdi+8], rbx
    inc qword [loop_info_count]
    mov rax, [loop_info_count]
    mov [checked_program_loop_info_count], rax

    ; Create `val_sym = __fcN[idx_sym]`
    mov rdi, r14
    call create_variable_expr
    cmp qword [parse_error_flag], 0
    jne .coll_pop2_done
    push rax
    mov rdi, r12
    call create_variable_expr
    cmp qword [parse_error_flag], 0
    jne .coll_pop3_done
    mov rsi, rax
    pop rdi
    call create_index_expr
    cmp qword [parse_error_flag], 0
    jne .coll_pop2_done
    mov rsi, rax
    mov rdi, r13
    call create_assign_statement
    cmp qword [parse_error_flag], 0
    jne .coll_pop2_done
    mov rbx, rax                  ; elem_assign stmt

    call push_loop_label
    call parse_block
    dec qword [parser_loop_depth]
    cmp qword [parse_error_flag], 0
    jne .coll_pop2_done
    ; Link elem_assign -> body
    cmp rax, -1
    je .coll_no_body
    mov rdi, rbx
    mov rsi, rax
    call link_statements
.coll_no_body:
    mov rdx, r15
    mov rsi, rbx
    mov rdi, r12
    call create_for_statement
    cmp qword [parse_error_flag], 0
    jne .coll_pop2_done
    ; Link c_assign -> for_stmt
    pop rdi                       ; c_assign
    pop rcx                       ; discard saved for_val_sym
    push rdi
    mov rsi, rax
    call link_statements
    pop rax                       ; return c_assign
    jmp .done
.coll_pop3_done:
    pop rcx
.coll_pop2_done:
    pop rcx
.coll_pop_done:
    pop rcx
    jmp .done
.coll_pop2_err:
    pop rcx
    pop rcx
    jmp .error

.for_map:
    ; Desugar `for k, v in m { body }` or `for k in m { body }`:
    ;   __fcN = m
    ;   for __fsN in 0..SLOTS {
    ;       if (*(__fcN + BASE + __fsN*16)) != EMPTY {
    ;           k = *(__fcN + BASE + __fsN*16)
    ;           [v = *(__fcN + BASE + 8 + __fsN*16)]
    ;           body
    ;       }
    ;   }
    ; rax = map_type, r12 = k_sym, [for_val_sym] = v_sym (-1 if single), r13 = coll_expr
    push rbp
    mov rbp, rsp
    sub rsp, 64
    ; [rbp-8]  = map_type
    ; [rbp-16] = k_sym
    ; [rbp-24] = v_sym
    ; [rbp-32] = fc_sym
    ; [rbp-40] = fs_sym
    ; [rbp-48] = c_assign_stmt
    ; [rbp-56] = base_off (16 for int-map, 8 for smap)
    ; [rbp-64] = slots (64 for int-map, 1024 for smap)
    mov [rbp-8], rax
    mov [rbp-16], r12
    mov rcx, [for_val_sym]
    mov [rbp-24], rcx

    ; Determine key_type (r8), val_type (r9), base_off, slots
    mov r8, TYPE_INT
    mov r9, TYPE_INT
    mov qword [rbp-56], 16
    mov qword [rbp-64], 64
    cmp rax, TYPE_MAP
    je .fm_types_ready
    cmp rax, TYPE_MAP_STR
    jne .fm_check_smap
    mov r9, TYPE_STRING
    jmp .fm_types_ready
.fm_check_smap:
    mov r8, TYPE_STRING
    mov qword [rbp-56], 8
    mov qword [rbp-64], 1024
    cmp rax, TYPE_SMAP
    je .fm_types_ready
    mov r9, TYPE_STRING
.fm_types_ready:
    ; Set k_sym / v_sym types if not yet typed
    cmp qword [symbol_type + r12*8], TYPE_UNKNOWN
    jne .fm_k_typed
    mov [symbol_type + r12*8], r8
.fm_k_typed:
    mov rcx, [rbp-24]
    cmp rcx, -1
    je .fm_v_typed
    cmp qword [symbol_type + rcx*8], TYPE_UNKNOWN
    jne .fm_v_typed
    mov [symbol_type + rcx*8], r9
.fm_v_typed:
    push r8
    push r9

    ; Create synthetic __fcN = coll_expr
    mov rbx, [for_iter_count]
    inc qword [for_iter_count]
    lea rdi, [loop_synthetic_name]
    mov byte [rdi], '_'
    mov byte [rdi+1], '_'
    mov byte [rdi+2], 'f'
    mov byte [rdi+3], 'c'
    mov rdi, rbx
    lea rsi, [runtime_number_buffer]
    call int_to_str
    lea rdi, [loop_synthetic_name + 4]
    mov rsi, rax
    call strcpy
    lea rdi, [loop_synthetic_name]
    call declare_symbol
    cmp qword [parse_error_flag], 0
    jne .fm_fail
    mov [rbp-32], rax
    mov rdi, rax
    mov rsi, r13
    call create_assign_statement
    cmp qword [parse_error_flag], 0
    jne .fm_fail
    mov [rbp-48], rax

    ; Create synthetic __fsN (slot index, TYPE_INT)
    lea rdi, [loop_synthetic_name]
    mov byte [rdi], '_'
    mov byte [rdi+1], '_'
    mov byte [rdi+2], 'f'
    mov byte [rdi+3], 's'
    mov rdi, rbx
    lea rsi, [runtime_number_buffer]
    call int_to_str
    lea rdi, [loop_synthetic_name + 4]
    mov rsi, rax
    call strcpy
    lea rdi, [loop_synthetic_name]
    call declare_symbol
    cmp qword [parse_error_flag], 0
    jne .fm_fail
    mov [rbp-40], rax
    mov qword [symbol_type + rax*8], TYPE_INT

    ; Allocate loop_info: 0..slots
    mov qword [token_number_decimals], 0
    xor rdi, rdi
    call create_number_expr
    cmp qword [parse_error_flag], 0
    jne .fm_fail
    mov r12, rax                          ; start = 0
    mov qword [token_number_decimals], 0
    mov rdi, [rbp-64]
    call create_number_expr
    cmp qword [parse_error_flag], 0
    jne .fm_fail
    mov r13, rax                          ; end = slots
    mov r15, [loop_info_count]
    cmp r15, 1024
    jge .fm_err
    mov rcx, r15
    shl rcx, 4
    lea rdi, [loop_info_pool + rcx]
    mov [rdi], r12
    mov [rdi+8], r13
    inc qword [loop_info_count]
    mov rax, [loop_info_count]
    mov [checked_program_loop_info_count], rax

    ; Build cond: for int-map: ((*slot) + 1) != 0; for smap: (*slot) != 0
    mov rdi, [rbp-32]
    mov rsi, [rbp-40]
    mov rdx, [rbp-56]
    mov rcx, TYPE_INT
    call make_map_slot_deref
    cmp qword [parse_error_flag], 0
    jne .fm_fail
    mov r12, rax
    cmp qword [rbp-56], 16
    jne .fm_cond_cmp
    mov qword [token_number_decimals], 0
    mov rdi, 1
    call create_number_expr
    cmp qword [parse_error_flag], 0
    jne .fm_fail
    mov rdi, OP_ADD
    mov rsi, r12
    mov rdx, rax
    call create_binary_expr
    cmp qword [parse_error_flag], 0
    jne .fm_fail
    mov r12, rax
.fm_cond_cmp:
    mov qword [token_number_decimals], 0
    xor rdi, rdi
    call create_number_expr
    cmp qword [parse_error_flag], 0
    jne .fm_fail
    mov rdi, OP_NE
    mov rsi, r12
    mov rdx, rax
    call create_binary_expr
    cmp qword [parse_error_flag], 0
    jne .fm_fail
    mov r14, rax                          ; r14 = cond

    ; Build k = *(__fcN + base_off + __fsN*16)
    pop r9                                ; val_type
    pop r8                                ; key_type
    push r9
    mov rdi, [rbp-32]
    mov rsi, [rbp-40]
    mov rdx, [rbp-56]
    mov rcx, r8
    call make_map_slot_deref
    cmp qword [parse_error_flag], 0
    jne .fm_fail1
    mov rdi, [rbp-16]
    mov rsi, rax
    call create_assign_statement
    cmp qword [parse_error_flag], 0
    jne .fm_fail1
    mov r12, rax                          ; r12 = k_assign (head of inner body)
    mov r13, rax                          ; r13 = tail of inner header
    pop r9                                ; val_type

    ; If v_sym != -1, build v = *(__fcN + base_off + 8 + __fsN*16)
    cmp qword [rbp-24], -1
    je .fm_parse_body
    mov rdi, [rbp-32]
    mov rsi, [rbp-40]
    mov rdx, [rbp-56]
    add rdx, 8
    mov rcx, r9
    call make_map_slot_deref
    cmp qword [parse_error_flag], 0
    jne .fm_fail0
    mov rdi, [rbp-24]
    mov rsi, rax
    call create_assign_statement
    cmp qword [parse_error_flag], 0
    jne .fm_fail0
    mov r13, rax
    mov rdi, r12
    mov rsi, r13
    call link_statements

.fm_parse_body:
    push r12
    push r13
    push r14
    push r15
    call push_loop_label
    call parse_block
    dec qword [parser_loop_depth]
    pop r15
    pop r14
    pop r13
    pop r12
    cmp qword [parse_error_flag], 0
    jne .fm_fail0
    cmp rax, -1
    je .fm_no_body
    mov rdi, r13
    mov rsi, rax
    call link_statements
.fm_no_body:
    ; if cond { k = ...; [v = ...;] body }
    mov rdi, r14
    mov rsi, r12
    mov rdx, -1
    call create_if_statement
    cmp qword [parse_error_flag], 0
    jne .fm_fail0
    ; for __fsN in 0..slots { if_stmt }
    mov rdi, [rbp-40]
    mov rsi, rax
    mov rdx, r15
    call create_for_statement
    cmp qword [parse_error_flag], 0
    jne .fm_fail0
    ; link c_assign -> for_stmt
    mov rdi, [rbp-48]
    mov rsi, rax
    call link_statements
    mov rax, [rbp-48]
    leave
    jmp .done
.fm_fail:
    pop r9
.fm_fail1:
    pop r8
.fm_fail0:
    leave
    jmp .done
.fm_err:
    pop r9
    pop r8
    leave
    jmp .error
.error:
    call parser_fail
.done:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

make_map_slot_deref:
    ; rdi = fc_sym, rsi = fs_sym, rdx = byte_offset, rcx = result_type
    ; returns rax = EXPR_DEREF(*((fc_sym as int + byte_offset) + fs_sym * 16))
    push rbx
    push r12
    push r13
    push r14
    mov rbx, rdi
    mov r12, rsi
    mov r13, rdx
    mov r14, rcx
    ; v_fc = var(fc_sym), typed as TYPE_INT for pointer arithmetic
    mov rdi, rbx
    call create_variable_expr
    cmp qword [parse_error_flag], 0
    jne .done
    mov rdi, rax
    mov rsi, TYPE_INT
    push rax
    call set_expr_type
    pop rbx                               ; v_fc
    ; c_off = num(byte_offset)
    mov qword [token_number_decimals], 0
    mov rdi, r13
    call create_number_expr
    cmp qword [parse_error_flag], 0
    jne .done
    mov rdi, OP_ADD
    mov rsi, rbx
    mov rdx, rax
    call create_binary_expr
    cmp qword [parse_error_flag], 0
    jne .done
    mov rbx, rax                          ; v_fc + byte_offset
    ; v_fs * 16
    mov rdi, r12
    call create_variable_expr
    cmp qword [parse_error_flag], 0
    jne .done
    mov r12, rax
    mov qword [token_number_decimals], 0
    mov rdi, 16
    call create_number_expr
    cmp qword [parse_error_flag], 0
    jne .done
    mov rdi, OP_MUL
    mov rsi, r12
    mov rdx, rax
    call create_binary_expr
    cmp qword [parse_error_flag], 0
    jne .done
    ; addr = (v_fc + byte_offset) + (v_fs * 16)
    mov rdi, OP_ADD
    mov rsi, rbx
    mov rdx, rax
    call create_binary_expr
    cmp qword [parse_error_flag], 0
    jne .done
    mov rbx, rax                          ; addr
    call alloc_expr_node
    cmp qword [parse_error_flag], 0
    jne .done
    mov r12, rax
    mov rdi, rax
    call get_expr_ptr
    mov qword [rax], EXPR_DEREF
    mov [rax+8], rbx
    mov rdi, r12
    mov rsi, r14
    call set_expr_type
    mov rax, r12
.done:
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

parse_match_statement:
    xor rdi, rdi
    xor rsi, rsi
; rdi = target_mode (0=stmt, 1=return expr, 2=assign expr to rsi)
parse_match_with_target:
    ; match <expr> { pat => body, ... }
    ; Desugars into: __mN = expr  then a chain of if (...) {...} else ...
    push rbx
    push r12
    push r13
    push r14
    push r15

    mov [match_target_mode], rdi
    mov [match_target_sym], rsi
    mov qword [match_is_payload], 0
    mov qword [match_enum_idx], -1
    mov qword [match_has_wild], 0
    push rdi
    push rcx
    xor rax, rax
    lea rdi, [match_covered]
    mov rcx, 512
    rep stosb
    pop rcx
    pop rdi

    call next_token
    call parse_expression
    cmp qword [parse_error_flag], 0
    jne .done
    mov r14, rax                        ; matched value

    ; Check if matched value is a payload enum
    mov rdi, r14
    call get_expr_type
    mov qword [match_result],0
    mov qword [match_result_seen],0
    cmp rax,TYPE_RESULT
    sete byte [match_result]
    cmp rax, TYPE_ENUM_BASE
    jb .not_payload_match
    sub rax, TYPE_ENUM_BASE
    mov [match_enum_idx], rax
    mov qword [match_is_payload], 1
.not_payload_match:

    lea rdi, [loop_synthetic_name]
    mov byte [rdi], '_'
    mov byte [rdi+1], '_'
    mov byte [rdi+2], 'm'
    mov rdi, [match_count]
    lea rsi, [runtime_number_buffer]
    call int_to_str
    lea rdi, [loop_synthetic_name + 3]
    mov rsi, rax
    call strcpy
    lea rdi, [loop_synthetic_name]
    call declare_symbol
    cmp qword [parse_error_flag], 0
    jne .done
    mov r15, rax                        ; synthetic symbol

    mov rdi, r15
    mov rsi, r14
    call create_assign_statement
    cmp qword [parse_error_flag], 0
    jne .done
    mov r14, rax                        ; the assignment statement

    cmp byte [current_token], TOKEN_LBRACE
    jne .error
    call next_token

    xor r12, r12                        ; arm count
.arm_loop:
    cmp byte [current_token], TOKEN_RBRACE
    je .arms_done
    cmp byte [current_token], TOKEN_EOF
    je .error
    cmp r12, 32
    jge .error

    mov rbx, -1                         ; optional binding prelude stmt chain for this arm
    mov qword [match_arm_kind + r12*8], 0
    mov qword [match_arm_aux + r12*8], 0
    mov qword [match_arm_preludes + r12*8], -1
    ; pattern: string literal, integer/range, Enum.Variant[(b0, b1)], guard `x if cond`, or '_' wildcard
    cmp byte [current_token], TOKEN_STRING
    je .arm_string
    cmp byte [current_token], TOKEN_IDENT
    jne .arm_number
    call copy_current_ident
    cmp byte [stmt_ident], '_'
    jne .arm_try_enum
    cmp byte [stmt_ident+1], 0
    jne .arm_try_enum
    mov qword [match_pats + r12*8], -1
    mov qword [match_arm_kind + r12*8], 1
    mov qword [match_has_wild], 1
    call next_token
    jmp .arm_body
.arm_try_enum:
    ; A packed Result is tested exactly once. Decode the payload only
    ; inside its selected arm, after the discriminator check.
    cmp qword [match_result],0
    je .regular_enum
    mov eax,[stmt_ident]
    or eax,0x202020
    cmp eax,0x727265                 ; err/Err
    je .result_err
    and eax,0xffff
    cmp eax,0x6b6f                   ; ok/Ok
    jne .error
    cmp byte [stmt_ident+2],0
    jne .error
    mov r13d,1
    jmp .result_arm
.result_err:
    xor r13d,r13d
.result_arm:
    bts qword [match_result_seen],r13
    jc .error
    mov [match_pats+r12*8],r13
    mov qword [match_arm_kind+r12*8],5
    call next_token
    cmp byte [current_token],TOKEN_LPAREN
    jne .arm_body
    call next_token
    cmp byte [current_token],TOKEN_IDENT
    jne .error
    cmp word [token_text],'_'
    je .ignore_payload
    lea rdi,[token_text]
    call declare_symbol
    cmp qword [parse_error_flag],0
    jne .done
    mov r13,rax
    mov rdi,r15
    call create_variable_expr
    mov rdi,rax
    mov esi,EXPR_ERR_CODE
    mov edx,TYPE_INT
    call create_unary_call_expr
    mov rsi,rax
    mov rdi,r13
    call create_assign_statement
    cmp qword [parse_error_flag],0
    jne .done
    mov rbx,rax
.ignore_payload:
    call next_token
    cmp byte [current_token],TOKEN_RPAREN
    jne .error
    call next_token
    jmp .arm_body
.regular_enum:
    lea rdi, [stmt_ident]
    call find_enum
    cmp rax, -1
    je .arm_bind_or_guard
    cmp qword [match_enum_idx], -1
    jne .arm_enum_set_ok
    mov [match_enum_idx], rax
.arm_enum_set_ok:
    push rax                            ; enum_idx
    call next_token
    cmp byte [current_token], TOKEN_DOT
    jne .arm_enum_pop_err
    call next_token
    cmp byte [current_token], TOKEN_IDENT
    jne .arm_enum_pop_err
    pop rdi                             ; enum_idx
    lea rsi, [token_text]
    call find_enum_variant_idx          ; rax = vidx, rdx = tag_val
    cmp rax, -1
    je .error
    mov r13, rax                        ; vidx
    mov [match_pats + r12*8], rdx
    lea rcx, [match_covered]
    mov byte [rcx + r13], 1
    call next_token
    ; Optional destructuring bindings: Shape.Circle(r) or Shape.Rect(w, h)
    cmp byte [current_token], TOKEN_LPAREN
    jne .arm_body
    call next_token                     ; past '('
    xor rcx, rcx                        ; binding index 0..3
.bind_loop:
    cmp byte [current_token], TOKEN_RPAREN
    je .bind_done
    cmp byte [current_token], TOKEN_IDENT
    jne .error
    push rcx
    call copy_current_ident
    lea rdi, [stmt_ident]
    call declare_symbol
    pop rcx
    cmp qword [parse_error_flag], 0
    jne .done
    push rcx
    push rax                            ; bound_sym
    ; Set bound_sym type from enum_var_ptypes[r13*4 + rcx]
    mov rdx, r13
    shl rdx, 2
    add rdx, rcx
    lea rsi, [enum_var_ptypes]
    mov rsi, [rsi + rdx*8]
    test rsi, rsi
    jz .bind_no_type
    lea rdx, [symbol_type]
    mov [rdx + rax*8], rsi
.bind_no_type:
    ; Emit bound_sym = __mN[1 + rcx]
    mov rdi, r15
    call create_variable_expr           ; __mN
    cmp qword [parse_error_flag], 0
    jne .bind_pop2_err
    push rax                            ; __mN expr
    mov qword [token_number_decimals], 0
    mov rdi, [rsp+16]                   ; rcx
    inc rdi                             ; 1 + rcx
    call create_number_expr
    cmp qword [parse_error_flag], 0
    jne .bind_pop3_err
    pop rdi                             ; __mN expr
    mov rsi, rax                        ; index expr
    call create_index_expr
    cmp qword [parse_error_flag], 0
    jne .bind_pop2_err
    ; Copy field type onto indexed expr
    mov rdx, r13
    shl rdx, 2
    add rdx, [rsp+8]                    ; rcx
    lea rsi, [enum_var_ptypes]
    mov rsi, [rsi + rdx*8]
    test rsi, rsi
    jz .bind_assign
    push rax
    mov rdi, rax
    call set_expr_type
    pop rax
.bind_assign:
    pop rdi                             ; bound_sym
    mov rsi, rax
    call create_assign_statement
    pop rcx
    cmp qword [parse_error_flag], 0
    jne .done
    ; Link into binding prelude rbx
    cmp rbx, -1
    jne .bind_link
    mov rbx, rax
    jmp .bind_next
.bind_link:
    push rcx
    mov rdi, rbx
    mov rsi, rax
    call link_statements
    pop rcx
.bind_next:
    inc rcx
    push rcx
    call next_token
    pop rcx
    cmp byte [current_token], TOKEN_COMMA
    jne .bind_loop
    push rcx
    call next_token
    pop rcx
    jmp .bind_loop
.bind_pop3_err:
    pop rax
.bind_pop2_err:
    pop rax
    pop rcx
    jmp .done
.bind_done:
    call next_token                     ; past ')'
    jmp .arm_body
.arm_enum_pop_err:
    pop rax
    jmp .error
.arm_bind_or_guard:
    ; Binding pattern: `x if cond => body` or `x => body`
    lea rdi, [stmt_ident]
    call declare_symbol
    cmp qword [parse_error_flag], 0
    jne .done
    mov r13, rax                        ; bound_sym
    ; Copy matched temp's type to bound_sym
    lea rcx, [symbol_type]
    mov rax, [rcx + r15*8]
    test rax, rax
    jz .arm_bind_assign
    mov [rcx + r13*8], rax
.arm_bind_assign:
    mov rdi, r15
    call create_variable_expr
    cmp qword [parse_error_flag], 0
    jne .done
    mov rdi, r13
    mov rsi, rax
    call create_assign_statement
    cmp qword [parse_error_flag], 0
    jne .done
    mov r13, rax                        ; `x = __mN` stmt
    call next_token                     ; past ident
    cmp byte [current_token], TOKEN_IF
    jne .arm_bind_wild
    call next_token                     ; past 'if'
    call parse_expression
    cmp qword [parse_error_flag], 0
    jne .done
    mov qword [match_arm_kind + r12*8], 4
    mov [match_arm_aux + r12*8], rax    ; guard cond expr
    mov [match_arm_preludes + r12*8], r13
    jmp .arm_body
.arm_bind_wild:
    mov rbx, r13                        ; attach as arm prelude
    mov qword [match_pats + r12*8], -1
    mov qword [match_arm_kind + r12*8], 1
    mov qword [match_has_wild], 1
    jmp .arm_body
.arm_string:
    lea rdi, [token_text]
    call alloc_string_literal
    cmp qword [parse_error_flag], 0
    jne .done
    mov rdi, rax
    call create_string_expr
    cmp qword [parse_error_flag], 0
    jne .done
    mov [match_pats + r12*8], rax
    mov qword [match_arm_kind + r12*8], 2
    call next_token
    jmp .arm_body
.arm_number:
    cmp byte [current_token], TOKEN_NUMBER
    jne .error
    mov rax, [token_number]
    mov [match_pats + r12*8], rax
    call next_token
    ; Optional range pattern `lo..hi`
    cmp byte [current_token], TOKEN_DOT
    jne .arm_body
    call next_token
    cmp byte [current_token], TOKEN_DOT
    jne .error
    call next_token
    cmp byte [current_token], TOKEN_NUMBER
    jne .error
    mov rax, [token_number]
    mov [match_arm_aux + r12*8], rax
    mov qword [match_arm_kind + r12*8], 3
    call next_token
.arm_body:
    ; Optional `=>` arrow before block or single statement/expression
    cmp byte [current_token], TOKEN_ASSIGN
    jne .arm_check_brace
    call next_token
    cmp byte [current_token], TOKEN_GT
    jne .error
    call next_token
    cmp byte [current_token], TOKEN_LBRACE
    je .arm_parse_block
    cmp qword [match_target_mode], 0
    jne .arm_parse_val_expr
    call parse_statement
    cmp qword [parse_error_flag], 0
    jne .done
    jmp .arm_attach_body
.arm_parse_val_expr:
    call parse_expression
    cmp qword [parse_error_flag], 0
    jne .done
    cmp qword [match_target_mode], 1
    je .arm_wrap_ret
    mov rdi, [match_target_sym]
    mov rsi, rax
    call create_assign_statement
    jmp .arm_attach_body
.arm_wrap_ret:
    mov rdi, rax
    call create_return_statement
    jmp .arm_attach_body
.arm_check_brace:
    cmp byte [current_token], TOKEN_LBRACE
    jne .error
.arm_parse_block:
    call parse_block
    cmp qword [parse_error_flag], 0
    jne .done
.arm_attach_body:
    ; Prepend binding prelude rbx (if any) before arm body rax
    cmp rbx, -1
    je .arm_store_body
    cmp rax, -1
    je .arm_use_prelude
    push rbx
    mov rdi, rbx
    mov rsi, rax
    call link_statements
    pop rax
    jmp .arm_store_body
.arm_use_prelude:
    mov rax, rbx
.arm_store_body:
    mov [match_bodies + r12*8], rax
    cmp byte [current_token], TOKEN_COMMA
    jne .arm_next_inc
    call next_token
.arm_next_inc:
    inc r12
    jmp .arm_loop
.arms_done:
    call next_token                       ; past '}'

    cmp qword [match_result],0
    je .enum_check
    cmp qword [match_has_wild],0
    jne .exhaust_ok
    cmp qword [match_result_seen],3
    je .exhaust_ok
    mov edi,ERR_NON_EXHAUSTIVE
    call parser_fail_code
    jmp .done
.enum_check:
    ; Exhaustiveness check on enum matches without '_' wildcard
    cmp qword [match_enum_idx], -1
    je .exhaust_ok
    cmp qword [match_has_wild], 0
    jne .exhaust_ok
    xor rcx, rcx
    mov rdx, [enum_var_count]
.exhaust_loop:
    cmp rcx, rdx
    jae .exhaust_ok
    lea rsi, [enum_var_owner]
    mov rax, [rsi + rcx*8]
    cmp rax, [match_enum_idx]
    jne .exhaust_next
    lea rsi, [match_covered]
    cmp byte [rsi + rcx], 0
    jne .exhaust_next
    mov rdi, ERR_NON_EXHAUSTIVE
    call parser_fail_code
    jmp .done
.exhaust_next:
    inc rcx
    jmp .exhaust_loop
.exhaust_ok:

    ; build the if-chain from the last arm backwards
    mov r13, -1                           ; accumulator
    test r12, r12
    jz .chain_done
    dec r12
.chain_loop:
    mov rax, [match_arm_kind + r12*8]
    cmp rax, 1
    je .chain_wild
    cmp rax, 2
    je .chain_string
    cmp rax, 3
    je .chain_range
    cmp rax, 4
    je .chain_guard
    mov rax, [match_pats + r12*8]
    cmp rax, -1
    jne .chain_cond
.chain_wild:
    mov r13, [match_bodies + r12*8]       ; wildcard arm: becomes the final else
    jmp .chain_next
.chain_string:
    mov rbx, [match_pats + r12*8]         ; string literal expr
    mov rdi, r15
    call create_variable_expr
    cmp qword [parse_error_flag], 0
    jne .done
    mov rdx, rbx
    mov rsi, rax
    mov rdi, OP_EQ
    call create_binary_expr
    cmp qword [parse_error_flag], 0
    jne .done
    mov rdi, rax
    mov rsi, [match_bodies + r12*8]
    mov rdx, r13
    call create_if_statement
    cmp qword [parse_error_flag], 0
    jne .done
    mov r13, rax
    jmp .chain_next
.chain_range:
    ; (__mN >= lo) && (__mN < hi)
    mov qword [token_number_decimals], 0
    mov rdi, [match_pats + r12*8]
    call create_number_expr
    cmp qword [parse_error_flag], 0
    jne .done
    mov rbx, rax                          ; lo expr
    mov rdi, r15
    call create_variable_expr
    cmp qword [parse_error_flag], 0
    jne .done
    mov rdx, rbx
    mov rsi, rax
    mov rdi, OP_GE
    call create_binary_expr
    cmp qword [parse_error_flag], 0
    jne .done
    push rax                              ; cond1: __mN >= lo
    mov qword [token_number_decimals], 0
    mov rdi, [match_arm_aux + r12*8]
    call create_number_expr
    cmp qword [parse_error_flag], 0
    jne .chain_pop_err
    mov rbx, rax                          ; hi expr
    mov rdi, r15
    call create_variable_expr
    cmp qword [parse_error_flag], 0
    jne .chain_pop_err
    mov rdx, rbx
    mov rsi, rax
    mov rdi, OP_LT
    call create_binary_expr
    cmp qword [parse_error_flag], 0
    jne .chain_pop_err
    pop rsi                               ; cond1
    mov rdx, rax                          ; cond2
    mov rdi, OP_LOGAND
    call create_binary_expr
    cmp qword [parse_error_flag], 0
    jne .done
    mov rdi, rax
    mov rsi, [match_bodies + r12*8]
    mov rdx, r13
    call create_if_statement
    cmp qword [parse_error_flag], 0
    jne .done
    mov r13, rax
    jmp .chain_next
.chain_guard:
    ; Wrap `if 1 { x = __mN; if (guard) { body } else { r13 } }`
    mov rdi, [match_arm_aux + r12*8]
    mov rsi, [match_bodies + r12*8]
    mov rdx, r13
    call create_if_statement
    cmp qword [parse_error_flag], 0
    jne .done
    mov rbx, [match_arm_preludes + r12*8]
    mov rdi, rbx
    mov rsi, rax
    call link_statements
    mov qword [token_number_decimals], 0
    mov rdi, 1
    call create_number_expr
    mov rdi, rax
    mov rsi, rbx
    mov rdx, -1
    call create_if_statement
    cmp qword [parse_error_flag], 0
    jne .done
    mov r13, rax
    jmp .chain_next
.chain_cond:
    mov qword [token_number_decimals], 0
    mov rdi, rax
    call create_number_expr
    cmp qword [parse_error_flag], 0
    jne .done
    mov rbx, rax                          ; pattern expression
    mov rdi, r15
    call create_variable_expr
    cmp qword [parse_error_flag], 0
    jne .done
    cmp qword [match_arm_kind+r12*8],5
    jne .check_payload_enum
    mov rdi,rax
    mov esi,EXPR_IS_OK
    mov edx,TYPE_INT
    call create_unary_call_expr
    jmp .chain_cmp_direct
.check_payload_enum:
    cmp qword [match_is_payload], 0
    je .chain_cmp_direct
    ; Payload enum: compare __mN[0] == tag
    push rax
    mov qword [token_number_decimals], 0
    xor rdi, rdi
    call create_number_expr
    cmp qword [parse_error_flag], 0
    jne .chain_pop_err
    pop rdi
    mov rsi, rax
    call create_index_expr
    cmp qword [parse_error_flag], 0
    jne .done
    jmp .chain_cmp_direct
.chain_pop_err:
    pop rax
    jmp .done
.chain_cmp_direct:
    mov rdx, rbx
    mov rsi, rax
    mov rdi, OP_EQ
    call create_binary_expr
    cmp qword [parse_error_flag], 0
    jne .done
    mov rdi, rax
    mov rsi, [match_bodies + r12*8]
    mov rdx, r13
    call create_if_statement
    cmp qword [parse_error_flag], 0
    jne .done
    mov r13, rax
.chain_next:
    test r12, r12
    jz .chain_done
    dec r12
    jmp .chain_loop
.chain_done:
    inc qword [match_count]
    cmp r13, -1
    je .no_arms
    mov rdi, r14                          ; the assignment statement
    mov rsi, r13
    call link_statements
.no_arms:
    ; Wrap the pair in `if 1 { ... }` so the desugaring is a *single* statement:
    ; the outer chain links through this statement's `next`, which would otherwise
    ; overwrite the internal link between the assignment and the if-chain.
    mov qword [token_number_decimals], 0
    mov rdi, 1
    call create_number_expr
    cmp qword [parse_error_flag], 0
    jne .done
    mov rsi, r14
    mov rdi, rax
    mov rdx, -1
    call create_if_statement
    cmp qword [parse_error_flag], 0
    jne .done
    jmp .done
.error:
    call parser_fail
.done:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

parse_loop_statement:
    ; loop { body }  desugars to  while 1 { body }
    ; loop <count> { body }  desugars to  for __lN in 0 .. <count> { body }
    push rbx
    push r12
    push r13
    push r14

    call next_token
    cmp byte [current_token], TOKEN_LBRACE
    jne .counted_loop
    mov qword [token_number_decimals], 0
    mov rdi, 1
    call create_number_expr
    cmp qword [parse_error_flag], 0
    jne .done
    mov rbx, rax
    call push_loop_label
    call parse_block
    dec qword [parser_loop_depth]
    cmp qword [parse_error_flag], 0
    jne .done
    mov rdi, rbx
    mov rsi, rax
    call create_while_statement
    jmp .done
.counted_loop:
    call parse_expression
    cmp qword [parse_error_flag], 0
    jne .done
    mov r14, rax                  ; repetition count expression

    ; synthetic loop variable name: "__l" + loop_info_count
    lea rdi, [loop_synthetic_name]
    mov byte [rdi], '_'
    mov byte [rdi+1], '_'
    mov byte [rdi+2], 'l'
    mov rdi, [loop_info_count]
    lea rsi, [runtime_number_buffer]
    call int_to_str
    lea rdi, [loop_synthetic_name + 3]
    mov rsi, rax
    call strcpy
    lea rdi, [loop_synthetic_name]
    call declare_symbol
    cmp qword [parse_error_flag], 0
    jne .done
    mov r12, rax                  ; synthetic counter symbol

    xor rdi, rdi
    call create_number_expr
    cmp qword [parse_error_flag], 0
    jne .done
    mov r13, rax                  ; start = 0

    mov rax, [loop_info_count]
    cmp rax, 1024
    jge .error
    mov rbx, rax
    shl rax, 4
    lea rdi, [loop_info_pool + rax]
    mov [rdi], r13
    mov [rdi+8], r14
    inc qword [loop_info_count]
    mov rax, [loop_info_count]
    mov [checked_program_loop_info_count], rax

    call push_loop_label
    call parse_block
    dec qword [parser_loop_depth]
    cmp qword [parse_error_flag], 0
    jne .done
    mov rdx, rbx
    mov rsi, rax
    mov rdi, r12
    call create_for_statement
    jmp .done
.error:
    call parser_fail
.done:
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; Pushes pending_loop_label into loop_labels[parser_loop_depth] and increments depth.
push_loop_label:
    push rax
    push rdi
    push rsi
    mov rax, [parser_loop_depth]
    cmp rax, 32
    jge .done
    shl rax, 5
    lea rdi, [loop_labels]
    add rdi, rax
    lea rsi, [pending_loop_label]
    call strcpy
    mov byte [pending_loop_label], 0
.done:
    inc qword [parser_loop_depth]
    pop rsi
    pop rdi
    pop rax
    ret

; Searches loop_labels from parser_loop_depth-1 down to 0 for rdi.
; Returns rax = relative depth (0 = innermost, 1 = parent, ...), or -1 if not found.
find_loop_label_depth:
    push rbx
    push r12
    push r13
    mov r12, rdi
    mov r13, [parser_loop_depth]
    test r13, r13
    jz .none
    dec r13
    mov rbx, r13                          ; scan index from innermost down
.loop:
    cmp rbx, 0
    jl .none
    mov rax, rbx
    shl rax, 5
    lea rdi, [loop_labels]
    add rdi, rax
    mov rsi, r12
    call strcmp
    test rax, rax
    jz .found
    dec rbx
    jmp .loop
.found:
    mov rax, r13
    sub rax, rbx                          ; relative depth
    pop r13
    pop r12
    pop rbx
    ret
.none:
    mov rax, -1
    pop r13
    pop r12
    pop rbx
    ret

; Appends defer_stmts[defer_count-1 .. 0] in reverse order onto statement chain rdi.
; Returns head statement in rax.
append_defers_reverse:
    push rbx
    push r12
    push r13
    mov rbx, rdi                          ; head (may be -1)
    mov r12, [defer_count]
.loop:
    test r12, r12
    jz .done
    dec r12
    lea rcx, [defer_stmts]
    mov r13, [rcx + r12*8]
    cmp r13, -1
    je .loop
    cmp rbx, -1
    jne .link
    mov rbx, r13
    jmp .loop
.link:
    mov rdi, rbx
    mov rsi, r13
    call link_statements
    jmp .loop
.done:
    mov rax, rbx
    pop r13
    pop r12
    pop rbx
    ret

parse_defer_statement:
    call next_token                       ; past 'defer'
    cmp byte [current_token], TOKEN_LBRACE
    je .blk
    call parse_statement
    jmp .store
.blk:
    call parse_block
.store:
    cmp qword [parse_error_flag], 0
    jne .done
    mov rcx, [defer_count]
    cmp rcx, 32
    jge .err
    lea rdx, [defer_stmts]
    mov [rdx + rcx*8], rax
    inc qword [defer_count]
    mov rax, -1
    ret
.err:
    call parser_fail
.done:
    mov rax, -1
    ret

parse_unsafe_statement:
    call next_token                       ; past 'unsafe'
    cmp byte [current_token], TOKEN_LBRACE
    jne .err
    call parse_block
    ret
.err:
    jmp parser_fail

parse_deref_assign_statement:
    ; *ptr = val
    push rbx
    push r12
    call next_token                       ; past '*'
    call parse_factor
    cmp qword [parse_error_flag], 0
    jne .done
    mov rbx, rax                          ; ptr expr
    cmp byte [current_token], TOKEN_ASSIGN
    jne .err
    call next_token                       ; past '='
    call parse_expression
    cmp qword [parse_error_flag], 0
    jne .done
    mov r12, rax                          ; val expr
    call alloc_statement
    cmp qword [parse_error_flag], 0
    jne .done
    mov rdi, rax
    push rax
    call get_stmt_ptr
    mov qword [rax], STMT_DEREF_ASSIGN
    mov [rax+8], rbx
    mov [rax+16], r12
    pop rax
    jmp .done
.err:
    call parser_fail
.done:
    pop r12
    pop rbx
    ret

parse_break_statement:
    push rbx
    cmp qword [parser_loop_depth], 0
    je .error
    call next_token
    xor rbx, rbx                          ; relative depth = 0 (innermost)
    cmp byte [current_token], TOKEN_IDENT
    jne .emit
    lea rdi, [token_text]
    call find_loop_label_depth
    cmp rax, -1
    je .emit
    mov rbx, rax
    call next_token                       ; consume label
.emit:
    push rbx
    call create_break_statement
    pop rdx
    cmp qword [parse_error_flag], 0
    jne .done
    push rax
    mov rdi, rax
    call get_stmt_ptr
    mov [rax+8], rdx
    pop rax
.done:
    pop rbx
    ret
.error:
    pop rbx
    jmp parser_fail

parse_continue_statement:
    push rbx
    cmp qword [parser_loop_depth], 0
    je .error
    call next_token
    xor rbx, rbx
    cmp byte [current_token], TOKEN_IDENT
    jne .emit
    lea rdi, [token_text]
    call find_loop_label_depth
    cmp rax, -1
    je .emit
    mov rbx, rax
    call next_token
.emit:
    push rbx
    call create_continue_statement
    pop rdx
    cmp qword [parse_error_flag], 0
    jne .done
    push rax
    mov rdi, rax
    call get_stmt_ptr
    mov [rax+8], rdx
    pop rax
.done:
    pop rbx
    ret
.error:
    pop rbx
    jmp parser_fail

parse_return_statement:
    cmp qword [current_function_index], -1
    je .error
    call next_token
    cmp byte [current_token], TOKEN_MATCH
    jne .ret_expr
    mov rdi, 1
    xor rsi, rsi
    call parse_match_with_target
    ret
.ret_expr:
    call parse_expression
    cmp qword [parse_error_flag], 0
    jne .done
    cmp qword [defer_count], 0
    je .ret_direct
    ; Evaluate return value into temp __drN, run defers in reverse, then return __drN
    push rbx
    push r12
    mov rbx, rax                          ; ret expr
    lea rdi, [loop_synthetic_name]
    mov byte [rdi], '_'
    mov byte [rdi+1], 'd'
    mov byte [rdi+2], 'r'
    mov rdi, [defer_ret_count]
    inc qword [defer_ret_count]
    lea rsi, [runtime_number_buffer]
    call int_to_str
    lea rdi, [loop_synthetic_name + 3]
    mov rsi, rax
    call strcpy
    lea rdi, [loop_synthetic_name]
    call declare_symbol
    cmp qword [parse_error_flag], 0
    jne .ret_defer_done
    mov r12, rax                          ; temp sym
    mov rdi, r12
    mov rsi, rbx
    call create_assign_statement
    cmp qword [parse_error_flag], 0
    jne .ret_defer_done
    mov rdi, rax
    call append_defers_reverse
    mov rbx, rax                          ; chain: __drN = expr -> defers
    mov rdi, r12
    call create_variable_expr
    cmp qword [parse_error_flag], 0
    jne .ret_defer_done
    mov rdi, rax
    call create_return_statement
    cmp qword [parse_error_flag], 0
    jne .ret_defer_done
    mov rdi, rbx
    mov rsi, rax
    call link_statements
    ; Wrap in `if 1 { ... }` so it is a single statement node
    mov qword [token_number_decimals], 0
    mov rdi, 1
    call create_number_expr
    mov rdi, rax
    mov rsi, rbx
    mov rdx, -1
    call create_if_statement
.ret_defer_done:
    pop r12
    pop rbx
    ret
.ret_direct:
    mov rdi, rax
    call create_return_statement
    ret
.error:
    call parser_fail
.done:
    ret

parse_while_statement:
    push rbx
    push r12
    call next_token
    call parse_expression
    cmp qword [parse_error_flag], 0
    jne .done
    mov rbx, rax
    mov rdi, rax
    call check_int_condition
    cmp qword [parse_error_flag], 0
    jne .done
    cmp byte [current_token], TOKEN_LBRACE
    jne .error
    call push_loop_label
    call parse_block
    dec qword [parser_loop_depth]
    cmp qword [parse_error_flag], 0
    jne .done
    mov r12, rax
    mov rdi, rbx
    mov rsi, r12
    call create_while_statement
    jmp .done
.error:
    call parser_fail
.done:
    pop r12
    pop rbx
    ret

parse_if_statement:
    push rbx
    push r12
    push r13
    call next_token
    call parse_expression
    cmp qword [parse_error_flag], 0
    jne .done
    mov rbx, rax
    mov rdi, rax
    call check_int_condition
    cmp qword [parse_error_flag], 0
    jne .done
    cmp byte [current_token], TOKEN_COLON
    je .then_colon
    cmp byte [current_token], TOKEN_LBRACE
    jne .error
    call parse_block
    jmp .after_then
.then_colon:
    call next_token
    call parse_statement
.after_then:
    cmp qword [parse_error_flag], 0
    jne .done
    mov r12, rax
    mov r13, -1
    cmp byte [current_token], TOKEN_ELIF
    je .else_if
    cmp byte [current_token], TOKEN_ELSE
    jne .emit
    call next_token
    ; support "else if": the else body is itself an if statement
    cmp byte [current_token], TOKEN_IF
    je .else_if
    cmp byte [current_token], TOKEN_COLON
    je .else_colon
    cmp byte [current_token], TOKEN_LBRACE
    jne .error
    call parse_block
    jmp .after_else
.else_colon:
    call next_token
    call parse_statement
.after_else:
    cmp qword [parse_error_flag], 0
    jne .done
    mov r13, rax
    jmp .emit
.else_if:
    call parse_if_statement
    cmp qword [parse_error_flag], 0
    jne .done
    mov r13, rax
.emit:
    mov rdi, rbx
    mov rsi, r12
    mov rdx, r13
    call create_if_statement
    jmp .done
.error:
    call parser_fail
.done:
    pop r13
    pop r12
    pop rbx
    ret

parse_statement:
    mov al, [current_token]
    cmp al, TOKEN_LET
    je .let_stmt
    cmp al, TOKEN_IDENT
    je .ident_stmt
    cmp al, TOKEN_PRINT
    je .print_stmt
    cmp al, TOKEN_WRITE
    je .write_stmt
    cmp al, TOKEN_WHILE
    je .while_stmt
    cmp al, TOKEN_IF
    je .if_stmt
    cmp al, TOKEN_RETURN
    je .return_stmt
    cmp al, TOKEN_FOR
    je .for_stmt
    cmp al, TOKEN_LOOP
    je .loop_stmt
    cmp al, TOKEN_MATCH
    je .match_stmt
    cmp al, TOKEN_BREAK
    je .break_stmt
    cmp al, TOKEN_CONTINUE
    je .continue_stmt
    cmp al, TOKEN_DEFER
    je .defer_stmt
    cmp al, TOKEN_UNSAFE
    je .unsafe_stmt
    cmp al, TOKEN_MUL
    je .deref_assign_stmt
    cmp al, TOKEN_MOUNT
    je .mount_stmt
    jmp parser_fail
.mount_stmt:
    jmp parse_mount_statement
.defer_stmt:
    jmp parse_defer_statement
.unsafe_stmt:
    jmp parse_unsafe_statement
.deref_assign_stmt:
    jmp parse_deref_assign_statement
.let_stmt:
    jmp parse_let_statement
.ident_stmt:
    jmp parse_ident_statement
.print_stmt:
    jmp parse_print_statement
.write_stmt:
    call parse_print_statement
    cmp qword [parse_error_flag], 0
    jne .write_ret
    push rax
    mov rdi, rax
    call get_stmt_ptr
    cmp qword [rax+16],1
    je .write_one
    mov edi,ERR_WRITE_ARITY
    call parser_fail_code
    pop rax
    ret
.write_one:
    mov qword [rax+24], 1                 ; suppress trailing newline
    pop rax
.write_ret:
    ret
.while_stmt:
    jmp parse_while_statement
.if_stmt:
    jmp parse_if_statement
.return_stmt:
    jmp parse_return_statement
.for_stmt:
    jmp parse_for_statement
.loop_stmt:
    jmp parse_loop_statement

.match_stmt:
    jmp parse_match_statement
.break_stmt:
    jmp parse_break_statement
.continue_stmt:
    jmp parse_continue_statement

; ==================== Struct & Enum Helpers ====================

; rdi = name -> rax = enum index (0..enum_count-1) or -1
find_enum:
    push rbx
    push r12
    mov r12, rdi
    xor rbx, rbx
.loop:
    cmp rbx, [enum_count]
    jge .not_found
    lea rsi, [enum_names]
    mov rax, rbx
    shl rax, 6
    add rsi, rax
    mov rdi, r12
    call strcmp
    test rax, rax
    jz .found
    inc rbx
    jmp .loop
.found:
    mov rax, rbx
    pop r12
    pop rbx
    ret
.not_found:
    mov rax, -1
    pop r12
    pop rbx
    ret

; rdi = enum_idx, rsi = variant_name -> rax = value, rdx = 1 if found else 0
find_enum_variant:
    push rbx
    push r12
    push r13
    mov r12, rdi
    mov r13, rsi
    xor rbx, rbx
.loop:
    cmp rbx, [enum_var_count]
    jge .not_found
    lea rax, [enum_var_owner]
    cmp [rax + rbx*8], r12
    jne .next
    lea rsi, [enum_var_names]
    mov rax, rbx
    shl rax, 6
    add rsi, rax
    mov rdi, r13
    call strcmp
    test rax, rax
    jz .found
.next:
    inc rbx
    jmp .loop
.found:
    lea rcx, [enum_var_values]
    mov rax, [rcx + rbx*8]
    mov rdx, 1
    pop r13
    pop r12
    pop rbx
    ret
.not_found:
    xor rax, rax
    xor rdx, rdx
    pop r13
    pop r12
    pop rbx
    ret

; rdi = name -> rax = struct index (0..struct_count-1) or -1
find_struct:
    push rbx
    push r12
    mov r12, rdi
    xor rbx, rbx
.loop:
    cmp rbx, [struct_count]
    jge .not_found
    lea rsi, [struct_names]
    mov rax, rbx
    shl rax, 6
    add rsi, rax
    mov rdi, r12
    call strcmp
    test rax, rax
    jz .found
    inc rbx
    jmp .loop
.found:
    mov rax, rbx
    pop r12
    pop rbx
    ret
.not_found:
    mov rax, -1
    pop r12
    pop rbx
    ret

; rdi = struct_idx, rsi = field_name -> rax = field_offset (or -1), rdx = field_type
find_struct_field:
    push rbx
    push r12
    push r13
    push r14
    push rdi
    mov r13, rsi
    lea rax, [struct_field_start]
    mov r12, [rax + rdi*8]
    lea rax, [struct_field_count]
    mov r14, [rax + rdi*8]
    xor rbx, rbx
.loop:
    cmp rbx, r14
    jge .not_found
    mov rax, r12
    add rax, rbx
    shl rax, 6
    lea rsi, [struct_field_names]
    add rsi, rax
    mov rdi, r13
    call strcmp
    test rax, rax
    jz .found
    inc rbx
    jmp .loop
.found:
    mov rax, r12
    add rax, rbx
    lea rcx, [struct_field_types]
    mov rdx, [rcx + rax*8]
    mov rax, rbx
    pop rcx                               ; struct_id
    cmp byte [struct_is_union + rcx], 0
    je .ret_field
    xor rax, rax                          ; union fields all live at slot 0
.ret_field:
    pop r14
    pop r13
    pop r12
    pop rbx
    ret
.not_found:
    pop rcx
    mov rax, -1
    xor rdx, rdx
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; Finds enum variant global index. rdi = enum_idx, rsi = variant name.
; Returns rax = vidx (or -1), rdx = tag value.
find_enum_variant_idx:
    push rbx
    push r12
    push r13
    mov r12, rdi
    mov r13, rsi
    xor rbx, rbx
.loop:
    cmp rbx, [enum_var_count]
    jge .none
    lea rcx, [enum_var_owner]
    cmp [rcx + rbx*8], r12
    jne .next
    lea rdi, [enum_var_names]
    mov rax, rbx
    shl rax, 6
    add rdi, rax
    mov rsi, r13
    call strcmp
    test rax, rax
    jz .found
.next:
    inc rbx
    jmp .loop
.found:
    mov rax, rbx
    lea rcx, [enum_var_values]
    mov rdx, [rcx + rbx*8]
    pop r13
    pop r12
    pop rbx
    ret
.none:
    mov rax, -1
    xor rdx, rdx
    pop r13
    pop r12
    pop rbx
    ret

; enum Name { A, B = 10, C(float, float) }
parse_enum_definition:
    push rbx
    push r12
    push r13
    push r14
    call next_token                       ; past 'enum'
    cmp byte [current_token], TOKEN_IDENT
    jne .err
    mov rbx, [enum_count]
    cmp rbx, 64
    jge .err
    lea rdi, [enum_names]
    mov rax, rbx
    shl rax, 6
    add rdi, rax
    lea rsi, [token_text]
    call strcpy
    inc qword [enum_count]
    call next_token
    cmp byte [current_token], TOKEN_LBRACE
    jne .err
    call next_token
    xor r12, r12                          ; next auto value = 0
.loop:
    cmp byte [current_token], TOKEN_RBRACE
    je .finish
    cmp byte [current_token], TOKEN_EOF
    je .err
    cmp byte [current_token], TOKEN_IDENT
    jne .err
    mov r13, [enum_var_count]
    cmp r13, 2048
    jge .err
    lea rdi, [enum_var_names]
    mov rax, r13
    shl rax, 6
    add rdi, rax
    lea rsi, [token_text]
    call strcpy
    lea rcx, [enum_var_owner]
    mov [rcx + r13*8], rbx
    lea rcx, [enum_var_pcount]
    mov qword [rcx + r13*8], 0
    call next_token
    ; Optional payload types: Variant(T1, T2)
    cmp byte [current_token], TOKEN_LPAREN
    jne .check_eq
    lea rcx, [enum_has_payload]
    mov byte [rcx + rbx], 1
    call next_token                       ; past '('
    xor r14, r14                          ; payload field count
.payload_loop:
    cmp byte [current_token], TOKEN_RPAREN
    je .payload_done
    cmp r14, 4
    jge .err
    call parse_type_annotation
    cmp qword [parse_error_flag], 0
    jne .done
    mov rdx, r13
    shl rdx, 2
    add rdx, r14
    lea rcx, [enum_var_ptypes]
    mov [rcx + rdx*8], rax
    inc r14
    cmp byte [current_token], TOKEN_COMMA
    jne .payload_loop
    call next_token
    jmp .payload_loop
.payload_done:
    lea rcx, [enum_var_pcount]
    mov [rcx + r13*8], r14
    call next_token                       ; past ')'
    jmp .use_auto
.check_eq:
    cmp byte [current_token], TOKEN_ASSIGN
    jne .use_auto
    call next_token
    cmp byte [current_token], TOKEN_NUMBER
    jne .err
    mov r12, [token_number]
    call next_token
.use_auto:
    lea rcx, [enum_var_values]
    mov [rcx + r13*8], r12
    inc r12
    inc qword [enum_var_count]
    cmp byte [current_token], TOKEN_COMMA
    jne .loop
    call next_token
    jmp .loop
.finish:
    call next_token                       ; past '}'
    jmp .done
.err:
    call parser_fail
.done:
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; struct Name { x: int, y: int }
parse_struct_definition:
    push rbx
    push r12
    push r13
    call next_token                       ; past 'struct'
    cmp byte [current_token], TOKEN_IDENT
    jne .err
    call copy_current_ident
    call next_token
    cmp byte [current_token], TOKEN_LT
    je .generic_struct_def
    mov rbx, [struct_count]
    cmp rbx, 64
    jge .err
    lea rdi, [struct_names]
    mov rax, rbx
    shl rax, 6
    add rdi, rax
    lea rsi, [stmt_ident]
    call strcpy
    mov rax, [struct_total_fields]
    lea rcx, [struct_field_start]
    mov [rcx + rbx*8], rax
    mov al, [pending_is_union]
    mov [struct_is_union + rbx], al
    mov byte [pending_is_union], 0
    inc qword [struct_count]
    jmp .check_lbrace
.generic_struct_def:
    pop r13
    pop r12
    pop rbx
    jmp parse_generic_struct_definition
.check_lbrace:
    cmp byte [current_token], TOKEN_LBRACE
    jne .err
    call next_token
    xor r12, r12                          ; field count for this struct
.loop:
    cmp byte [current_token], TOKEN_RBRACE
    je .finish
    cmp byte [current_token], TOKEN_EOF
    je .err
    cmp byte [current_token], TOKEN_IDENT
    jne .err
    mov r13, [struct_total_fields]
    cmp r13, 2048
    jge .err
    lea rdi, [struct_field_names]
    mov rax, r13
    shl rax, 6
    add rdi, rax
    lea rsi, [token_text]
    call strcpy
    call next_token
    mov rax, TYPE_INT                     ; default field type if omitted
    cmp byte [current_token], TOKEN_COLON
    jne .store_field
    call next_token
    call parse_type_annotation
    cmp qword [parse_error_flag], 0
    jne .done
.store_field:
    lea rcx, [struct_field_types]
    mov [rcx + r13*8], rax
    inc qword [struct_total_fields]
    inc r12
    cmp byte [current_token], TOKEN_COMMA
    jne .loop
    call next_token
    jmp .loop
.finish:
    lea rcx, [struct_field_count]
    mov [rcx + rbx*8], r12
    call next_token                       ; past '}'
    jmp .done
.err:
    call parser_fail
.done:
    pop r13
    pop r12
    pop rbx
    ret

; Parses `(arg0, arg1, ...)` for a DLL call, prepending rdi (proc_name string expr) as slot 0.
; Returns rax = total_count (1 + nargs), rdx = pool_start.
parse_dll_call_args:
    push rbx
    push r12
    push r14
    push r15
    mov r14, [call_arg_sp]
    cmp r14, 1024
    jge .err
    mov [call_arg_stack + r14*8], rdi     ; slot 0 = proc_name string expr
    inc qword [call_arg_sp]
    cmp byte [current_token], TOKEN_LPAREN
    jne .err
    call next_token
    cmp byte [current_token], TOKEN_RPAREN
    je .close
.loop:
    call parse_expression
    cmp qword [parse_error_flag], 0
    jne .abort
    mov rcx, [call_arg_sp]
    cmp rcx, 1024
    jge .err
    mov [call_arg_stack + rcx*8], rax
    inc qword [call_arg_sp]
    cmp byte [current_token], TOKEN_COMMA
    jne .expect_close
    call next_token
    jmp .loop
.expect_close:
    cmp byte [current_token], TOKEN_RPAREN
    jne .err
.close:
    call next_token
    mov r15, [call_arg_sp]
    sub r15, r14
    cmp r15, 13
    jg .err
    mov r12, [call_arg_count]
    lea rax, [r12 + r15]
    cmp rax, 32768
    ja .err
    xor rbx, rbx
.copy:
    cmp rbx, r15
    jae .copied
    mov rcx, r14
    add rcx, rbx
    mov rax, [call_arg_stack + rcx*8]
    mov rcx, r12
    add rcx, rbx
    mov [call_arg_pool + rcx*8], rax
    inc rbx
    jmp .copy
.copied:
    add [call_arg_count], r15
    mov rax, [call_arg_count]
    mov [checked_program_call_arg_count], rax
    mov [call_arg_sp], r14
    mov rax, r15
    mov rdx, r12
    jmp .done
.abort:
    mov [call_arg_sp], r14
    jmp .done
.err:
    mov [call_arg_sp], r14
    call parser_fail
.done:
    pop r15
    pop r14
    pop r12
    pop rbx
    ret

; Parses `(arg0, arg1, ...)` into call_arg_pool without fixed arity check.
; Returns rax = arg_count, rdx = start_idx.
parse_indirect_call_args:
    push rbx
    push r12
    push r14
    push r15
    mov r14, [call_arg_sp]
    cmp byte [current_token], TOKEN_LPAREN
    jne .err
    call next_token
    cmp byte [current_token], TOKEN_RPAREN
    je .close
.loop:
    call parse_expression
    cmp qword [parse_error_flag], 0
    jne .abort
    mov rcx, [call_arg_sp]
    cmp rcx, 1024
    jge .err
    mov [call_arg_stack + rcx*8], rax
    inc qword [call_arg_sp]
    cmp byte [current_token], TOKEN_COMMA
    jne .expect_close
    call next_token
    jmp .loop
.expect_close:
    cmp byte [current_token], TOKEN_RPAREN
    jne .err
.close:
    call next_token
    mov r15, [call_arg_sp]
    sub r15, r14
    cmp r15, 12
    jg .err
    mov r12, [call_arg_count]
    lea rax, [r12+r15]
    cmp rax, 32768
    ja .err
    xor rbx, rbx
.copy:
    cmp rbx, r15
    jae .copied
    mov rcx, r14
    add rcx, rbx
    mov rax, [call_arg_stack + rcx*8]
    mov rcx, r12
    add rcx, rbx
    mov [call_arg_pool + rcx*8], rax
    inc rbx
    jmp .copy
.copied:
    add [call_arg_count], r15
    mov rax, [call_arg_count]
    mov [checked_program_call_arg_count], rax
    mov [call_arg_sp], r14
    mov rax, r15
    mov rdx, r12
    jmp .done
.abort:
    mov [call_arg_sp], r14
    jmp .done
.err:
    mov [call_arg_sp], r14
    call parser_fail
.done:
    pop r15
    pop r14
    pop r12
    pop rbx
    ret

; If inside a closure, check if identifier rdi exists in closure_outer_fn.
; If so, capture it and return EXPR_INDEX(__env, 1 + cap_idx) in rax; else -1.
resolve_captured_var:
    push rbx
    push r12
    push r13
    cmp qword [closure_active], 0
    je .not_cap
    mov rsi, [closure_outer_fn]
    cmp rsi, -1
    je .not_cap
    inc rsi                               ; owner = outer_fn + 1
    call find_symbol_exact
    cmp rax, -1
    je .not_cap
    mov r12, rax                          ; outer_sym
    ; Find or append r12 in closure_cap_syms
    xor rbx, rbx
    mov rcx, [closure_cap_count]
    lea rdx, [closure_cap_syms]
.find_cap:
    cmp rbx, rcx
    jae .add_cap
    cmp [rdx + rbx*8], r12
    je .have_cap
    inc rbx
    jmp .find_cap
.add_cap:
    cmp rcx, 32
    jge .not_cap
    mov [rdx + rcx*8], r12
    mov rbx, rcx
    inc qword [closure_cap_count]
.have_cap:
    ; Build EXPR_INDEX(EXPR_VARIABLE(closure_env_sym), EXPR_NUMBER(1 + rbx))
    mov rdi, [closure_env_sym]
    call create_variable_expr
    cmp qword [parse_error_flag], 0
    jne .cap_err
    mov r13, rax                          ; env var expr
    mov qword [token_number_decimals], 0
    mov rdi, rbx
    inc rdi
    call create_number_expr
    cmp qword [parse_error_flag], 0
    jne .cap_err
    mov rsi, rax
    mov rdi, r13
    call create_index_expr
    cmp qword [parse_error_flag], 0
    jne .cap_err
    ; Copy outer symbol's static type to the indexed capture expression
    lea rcx, [symbol_type]
    mov rsi, [rcx + r12*8]
    test rsi, rsi
    jz .cap_done
    push rax
    mov rdi, rax
    call set_expr_type
    pop rax
.cap_done:
    pop r13
    pop r12
    pop rbx
    ret
.cap_err:
    xor rax, rax
    pop r13
    pop r12
    pop rbx
    ret
.not_cap:
    mov rax, -1
    pop r13
    pop r12
    pop rbx
    ret

; Parses anonymous function / closure:
;   fn(x, y) [-> T] => expr
;   fn(x, y) [-> T] { stmts }
parse_closure_expr:
    push rbx
    push r12
    push r13
    push r14
    push r15

    ; Save outer function & closure state on stack
    push qword [declaring_function_index]
    push qword [current_function_index]
    push qword [in_function_scope]
    push qword [closure_active]
    push qword [closure_outer_fn]
    push qword [closure_env_sym]
    push qword [closure_cap_count]

    ; Set outer fn for capture lookup
    mov rax, [declaring_function_index]
    mov [closure_outer_fn], rax
    mov qword [closure_active], 1
    mov qword [closure_cap_count], 0

    ; Build unique function name "__clN"
    lea rdi, [closure_name_buf]
    mov byte [rdi], '_'
    mov byte [rdi+1], '_'
    mov byte [rdi+2], 'c'
    mov byte [rdi+3], 'l'
    mov rdi, [closure_count]
    inc qword [closure_count]
    lea rsi, [runtime_number_buffer]
    call int_to_str
    lea rdi, [closure_name_buf + 4]
    mov rsi, rax
    call strcpy

    lea rdi, [closure_name_buf]
    call declare_function
    cmp qword [parse_error_flag], 0
    jne .cl_restore_err
    mov r12, rax                          ; closure fn_idx
    mov [declaring_function_index], r12
    mov [current_function_index], r12
    mov qword [in_function_scope], 1
    mov qword [function_body_indices + r12*8], -1
    mov r13, [function_param_pool_count]
    mov [function_param_starts + r12*8], r13
    mov qword [function_param_counts + r12*8], 0

    ; Declare hidden __env local slot (typed TYPE_TUPLE)
    lea rdi, [closure_name_buf]
    mov byte [rdi], '_'
    mov byte [rdi+1], '_'
    mov byte [rdi+2], 'e'
    mov byte [rdi+3], 'v'
    mov byte [rdi+4], 0
    lea rdi, [closure_name_buf]
    call declare_symbol
    cmp qword [parse_error_flag], 0
    jne .cl_restore_err
    mov [closure_env_sym], rax
    lea rcx, [symbol_type]
    mov qword [rcx + rax*8], TYPE_TUPLE

    call next_token                       ; past 'fn'
    cmp byte [current_token], TOKEN_LPAREN
    jne .cl_fail
    call next_token                       ; past '('
    xor r14, r14                          ; param count
    cmp byte [current_token], TOKEN_RPAREN
    je .cl_params_done
.cl_param_loop:
    cmp byte [current_token], TOKEN_IDENT
    jne .cl_fail
    call copy_current_ident
    lea rdi, [stmt_ident]
    call declare_symbol
    cmp qword [parse_error_flag], 0
    jne .cl_restore_err
    mov r15, rax
    mov rcx, [function_param_pool_count]
    cmp rcx, 2048
    jge .cl_fail
    mov [function_param_slot_pool + rcx*8], rax
    inc qword [function_param_pool_count]
    inc r14
    cmp r14, 12
    jg .cl_fail
    call next_token
    cmp byte [current_token], TOKEN_COLON
    jne .cl_param_after_type
    call next_token
    call parse_type_annotation
    cmp qword [parse_error_flag], 0
    jne .cl_restore_err
    test rax, rax
    jz .cl_param_after_type
    lea rcx, [symbol_type]
    mov [rcx + r15*8], rax
    lea rcx, [symbol_annotated]
    mov byte [rcx + r15], 1
.cl_param_after_type:
    cmp byte [current_token], TOKEN_COMMA
    jne .cl_params_done
    call next_token
    jmp .cl_param_loop
.cl_params_done:
    cmp byte [current_token], TOKEN_RPAREN
    jne .cl_fail
    mov [function_param_counts + r12*8], r14
    call next_token                       ; past ')'

    ; Optional -> ReturnType
    cmp byte [current_token], TOKEN_MINUS
    jne .cl_check_body
    call next_token
    cmp byte [current_token], TOKEN_GT
    jne .cl_fail
    call next_token
    call parse_type_annotation
    cmp qword [parse_error_flag], 0
    jne .cl_restore_err
    test rax, rax
    jz .cl_check_body
    lea rcx, [function_return_type]
    mov [rcx + r12*8], rax
    lea rcx, [function_return_annotated]
    mov byte [rcx + r12], 1

.cl_check_body:
    cmp byte [current_token], TOKEN_ASSIGN
    jne .cl_block_body
    call next_token
    cmp byte [current_token], TOKEN_GT
    jne .cl_fail
    call next_token
    cmp byte [current_token], TOKEN_LBRACE
    je .cl_block_body
    ; Expression body: => expr
    call parse_expression
    cmp qword [parse_error_flag], 0
    jne .cl_restore_err
    mov rdi, rax
    call create_return_statement
    cmp qword [parse_error_flag], 0
    jne .cl_restore_err
    mov r13, rax                          ; body stmt
    jmp .cl_prepend_env
.cl_block_body:
    cmp byte [current_token], TOKEN_LBRACE
    jne .cl_fail
    call parse_block
    cmp qword [parse_error_flag], 0
    jne .cl_restore_err
    mov r13, rax

.cl_prepend_env:
    ; Prepend STMT_LOAD_ENV(closure_env_sym) before body
    call alloc_statement
    cmp qword [parse_error_flag], 0
    jne .cl_restore_err
    mov r14, rax
    mov rdi, r14
    call get_stmt_ptr
    mov qword [rax], STMT_LOAD_ENV
    mov rcx, [closure_env_sym]
    mov [rax+8], rcx
    cmp r13, -1
    je .cl_set_body
    mov rdi, r14
    mov rsi, r13
    call link_statements
.cl_set_body:
    mov [function_body_indices + r12*8], r14

    ; Snapshot captures before restoring outer state
    mov r15, [closure_cap_count]          ; cap_count

    ; Restore outer function & closure state
    pop qword [closure_cap_count]
    pop qword [closure_env_sym]
    pop qword [closure_outer_fn]
    pop qword [closure_active]
    pop qword [in_function_scope]
    pop qword [current_function_index]
    pop qword [declaring_function_index]

    ; Build EXPR_CLOSURE in outer scope using captured outer_syms
    mov rbx, [array_item_count]           ; cap_start
    xor r13, r13
.cl_cap_copy:
    cmp r13, r15
    jae .cl_build_node
    lea rdx, [closure_cap_syms]
    mov rdi, [rdx + r13*8]                ; outer_sym
    call create_variable_expr
    cmp qword [parse_error_flag], 0
    jne .cl_done
    mov rcx, [array_item_count]
    cmp rcx, 8192
    jge .cl_outer_fail
    lea rdx, [array_item_pool]
    mov [rdx + rcx*8], rax
    inc qword [array_item_count]
    mov rax, [array_item_count]
    mov [checked_program_array_pool_count], rax
    inc r13
    jmp .cl_cap_copy
.cl_build_node:
    call alloc_expr_node
    cmp qword [parse_error_flag], 0
    jne .cl_done
    mov rdi, rax
    push rax
    call get_expr_ptr
    mov qword [rax], EXPR_CLOSURE
    mov [rax+8], r12                      ; fn_idx
    mov [rax+16], rbx                     ; cap_start
    mov [rax+24], r15                     ; cap_count
    pop rax
    push rax
    mov rdi, rax
    mov rsi, TYPE_FN
    call set_expr_type
    pop rax
    jmp .cl_done
.cl_outer_fail:
    call parser_fail
    jmp .cl_done
.cl_fail:
    call parser_fail
.cl_restore_err:
    pop qword [closure_cap_count]
    pop qword [closure_env_sym]
    pop qword [closure_outer_fn]
    pop qword [closure_active]
    pop qword [in_function_scope]
    pop qword [current_function_index]
    pop qword [declaring_function_index]
    xor rax, rax
.cl_done:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ==================== P0-1 Generics (Monomorphization) ====================

find_active_tparam:
    push rbx
    push r12
    mov r12, rdi
    xor rbx, rbx
.loop:
    cmp rbx, [active_tparam_count]
    jge .none
    lea rdi, [active_tparam_names]
    mov rax, rbx
    shl rax, 5
    add rdi, rax
    mov rsi, r12
    call strcmp
    test rax, rax
    jz .found
    inc rbx
    jmp .loop
.found:
    lea rcx, [active_tparam_types]
    mov rax, [rcx + rbx*8]
    pop r12
    pop rbx
    ret
.none:
    mov rax, -1
    pop r12
    pop rbx
    ret

find_generic_fn:
    push rbx
    push r12
    mov r12, rdi
    xor rbx, rbx
.loop:
    cmp rbx, [gfn_count]
    jge .none
    lea rdi, [gfn_names]
    mov rax, rbx
    shl rax, 6
    add rdi, rax
    mov rsi, r12
    call strcmp
    test rax, rax
    jz .found
    inc rbx
    jmp .loop
.found:
    mov rax, rbx
    pop r12
    pop rbx
    ret
.none:
    mov rax, -1
    pop r12
    pop rbx
    ret

find_generic_struct:
    push rbx
    push r12
    mov r12, rdi
    xor rbx, rbx
.loop:
    cmp rbx, [gstruct_count]
    jge .none
    lea rdi, [gstruct_names]
    mov rax, rbx
    shl rax, 6
    add rdi, rax
    mov rsi, r12
    call strcmp
    test rax, rax
    jz .found
    inc rbx
    jmp .loop
.found:
    mov rax, rbx
    pop r12
    pop rbx
    ret
.none:
    mov rax, -1
    pop r12
    pop rbx
    ret

; Parses `<T1, T2, ...>` into mono_arg_types. current_token == TOKEN_LT.
; Returns rax = count.
parse_generic_type_args:
    push rbx
    xor rbx, rbx
    call next_token                       ; past '<'
.loop:
    cmp rbx, 4
    jge .err
    call parse_type_annotation
    cmp qword [parse_error_flag], 0
    jne .done
    lea rcx, [mono_arg_types]
    mov [rcx + rbx*8], rax
    inc rbx
    cmp byte [current_token], TOKEN_COMMA
    jne .close
    call next_token
    jmp .loop
.close:
    cmp byte [current_token], TOKEN_GT
    jne .err
    call next_token                       ; past '>'
    mov rax, rbx
    jmp .done
.err:
    call parser_fail
    xor rax, rax
.done:
    pop rbx
    ret

; Builds mangled name `base__T0_T1...` into mono_mangle_buf.
; rdi = base name ptr, rsi = type count (types in mono_arg_types)
build_mono_mangle_name:
    push rbx
    push r12
    push r13
    mov r12, rsi                          ; count
    lea r13, [mono_mangle_buf]
.cp_base:
    mov al, [rdi]
    test al, al
    jz .sep
    mov [r13], al
    inc rdi
    inc r13
    jmp .cp_base
.sep:
    mov byte [r13], '_'
    mov byte [r13+1], '_'
    add r13, 2
    xor rbx, rbx
.tloop:
    cmp rbx, r12
    jae .finish
    test rbx, rbx
    jz .no_us
    mov byte [r13], '_'
    inc r13
.no_us:
    lea rcx, [mono_arg_types]
    mov rdi, [rcx + rbx*8]
    lea rsi, [runtime_number_buffer]
    call int_to_str
    mov rdi, r13
    mov rsi, rax
.cp_num:
    mov al, [rsi]
    test al, al
    jz .next_t
    mov [rdi], al
    inc rsi
    inc rdi
    jmp .cp_num
.next_t:
    mov r13, rdi
    inc rbx
    jmp .tloop
.finish:
    mov byte [r13], 0
    pop r13
    pop r12
    pop rbx
    ret

save_mono_lexer:
    mov rax, [source_ptr]
    mov [mono_saved_ptr], rax
    mov rax, [source_size]
    mov [mono_saved_end], rax
    movzx eax, byte [current_token]
    mov [mono_saved_tok], rax
    mov rax, [token_number]
    mov [mono_saved_num], rax
    mov rax, [token_number_decimals]
    mov [mono_saved_dec], rax
    mov rax, [token_is_float]
    mov [mono_saved_flt], rax
    lea rdi, [mono_saved_ttext]
    lea rsi, [token_text]
    call strcpy
    lea rdi, [mono_saved_sident]
    lea rsi, [stmt_ident]
    call strcpy
    ret

restore_mono_lexer:
    mov rax, [mono_saved_ptr]
    mov [source_ptr], rax
    mov rax, [mono_saved_end]
    mov [source_size], rax
    mov rax, [mono_saved_tok]
    mov byte [current_token], al
    mov rax, [mono_saved_num]
    mov [token_number], rax
    mov rax, [mono_saved_dec]
    mov [token_number_decimals], rax
    mov rax, [mono_saved_flt]
    mov [token_is_float], rax
    lea rdi, [token_text]
    lea rsi, [mono_saved_ttext]
    call strcpy
    lea rdi, [stmt_ident]
    lea rsi, [mono_saved_sident]
    call strcpy
    ret

; Records generic struct template: `struct Name<T, ...> { ... }`
; stmt_ident has Name, current_token == TOKEN_LT.
parse_generic_struct_definition:
    push rbx
    push r12
    push r13
    mov rbx, [gstruct_count]
    cmp rbx, 32
    jge .err
    lea rdi, [gstruct_names]
    mov rax, rbx
    shl rax, 6
    add rdi, rax
    lea rsi, [stmt_ident]
    call strcpy
    call next_token                       ; past '<'
    xor r12, r12                          ; tparam count
.tp_loop:
    cmp byte [current_token], TOKEN_IDENT
    jne .err
    cmp r12, 4
    jge .err
    lea rdi, [gstruct_tparam_names]
    mov rax, rbx
    shl rax, 7                            ; rbx * 128
    add rdi, rax
    mov rax, r12
    shl rax, 5                            ; r12 * 32
    add rdi, rax
    lea rsi, [token_text]
    call strcpy
    inc r12
    call next_token
    cmp byte [current_token], TOKEN_COMMA
    jne .tp_close
    call next_token
    jmp .tp_loop
.tp_close:
    cmp byte [current_token], TOKEN_GT
    jne .err
    lea rcx, [gstruct_tparam_count]
    mov [rcx + rbx*8], r12
    ; Record source_ptr right after '>' (before '{')
    mov rax, [source_ptr]
    lea rcx, [gstruct_body_ptr]
    mov [rcx + rbx*8], rax
    call next_token                       ; now at '{'
    cmp byte [current_token], TOKEN_LBRACE
    jne .err
    mov r13, 1                            ; brace depth
.skip_brace:
    call next_token
    cmp byte [current_token], TOKEN_EOF
    je .err
    cmp byte [current_token], TOKEN_LBRACE
    jne .not_lb
    inc r13
    jmp .skip_brace
.not_lb:
    cmp byte [current_token], TOKEN_RBRACE
    jne .skip_brace
    dec r13
    jnz .skip_brace
    mov rax, [source_ptr]
    lea rcx, [gstruct_body_end]
    mov [rcx + rbx*8], rax
    inc qword [gstruct_count]
    call next_token                       ; past '}'
    jmp .done
.err:
    call parser_fail
.done:
    pop r13
    pop r12
    pop rbx
    ret

; Instantiates generic struct rdi with rsi type args in mono_arg_types.
; Returns rax = concrete struct_idx.
instantiate_generic_struct:
    push rbx
    push r12
    push r13
    mov rbx, rdi                          ; gstruct idx
    mov r12, rsi                          ; type arg count
    lea rdi, [gstruct_names]
    mov rax, rbx
    shl rax, 6
    add rdi, rax
    mov rsi, r12
    call build_mono_mangle_name
    lea rdi, [mono_mangle_buf]
    call find_struct
    cmp rax, -1
    jne .done                             ; already instantiated!

    ; Bind active type params
    mov [active_tparam_count], r12
    xor r13, r13
.bind_loop:
    cmp r13, r12
    jae .bind_done
    lea rdi, [active_tparam_names]
    mov rax, r13
    shl rax, 5
    add rdi, rax
    lea rsi, [gstruct_tparam_names]
    mov rax, rbx
    shl rax, 7
    add rsi, rax
    mov rax, r13
    shl rax, 5
    add rsi, rax
    call strcpy
    lea rcx, [mono_arg_types]
    mov rax, [rcx + r13*8]
    lea rdx, [active_tparam_types]
    mov [rdx + r13*8], rax
    inc r13
    jmp .bind_loop
.bind_done:
    call save_mono_lexer
    lea rcx, [gstruct_body_ptr]
    mov rax, [rcx + rbx*8]
    mov [source_ptr], rax
    lea rcx, [gstruct_body_end]
    mov rax, [rcx + rbx*8]
    mov [source_size], rax
    call next_token                       ; now at '{'

    ; Register concrete struct with mangled name and parse fields
    mov r12, [struct_count]
    cmp r12, 64
    jge .inst_err
    lea rdi, [struct_names]
    mov rax, r12
    shl rax, 6
    add rdi, rax
    lea rsi, [mono_mangle_buf]
    call strcpy
    mov rax, [struct_total_fields]
    lea rcx, [struct_field_start]
    mov [rcx + r12*8], rax
    inc qword [struct_count]
    cmp byte [current_token], TOKEN_LBRACE
    jne .inst_err
    call next_token
    xor r13, r13                          ; field count
.f_loop:
    cmp byte [current_token], TOKEN_RBRACE
    je .f_done
    cmp byte [current_token], TOKEN_EOF
    je .inst_err
    cmp byte [current_token], TOKEN_IDENT
    jne .inst_err
    mov rbx, [struct_total_fields]
    cmp rbx, 2048
    jge .inst_err
    lea rdi, [struct_field_names]
    mov rax, rbx
    shl rax, 6
    add rdi, rax
    lea rsi, [token_text]
    call strcpy
    call next_token
    mov rax, TYPE_INT
    cmp byte [current_token], TOKEN_COLON
    jne .f_store
    call next_token
    call parse_type_annotation
    cmp qword [parse_error_flag], 0
    jne .inst_restore_err
.f_store:
    lea rcx, [struct_field_types]
    mov [rcx + rbx*8], rax
    inc qword [struct_total_fields]
    inc r13
    cmp byte [current_token], TOKEN_COMMA
    jne .f_loop
    call next_token
    jmp .f_loop
.f_done:
    lea rcx, [struct_field_count]
    mov [rcx + r12*8], r13
    mov qword [active_tparam_count], 0
    call restore_mono_lexer
    mov rax, r12
    jmp .done
.inst_err:
    call parser_fail
.inst_restore_err:
    mov qword [active_tparam_count], 0
    call restore_mono_lexer
    mov rax, -1
.done:
    pop r13
    pop r12
    pop rbx
    ret

; Records generic function template: `fn name<T, ...>(...) [-> R] { ... }`
; stmt_ident has name, current_token == TOKEN_LT.
parse_generic_fn_definition:
    push rbx
    push r12
    push r13
    push r14
    mov rbx, [gfn_count]
    cmp rbx, 32
    jge .err
    lea rdi, [gfn_names]
    mov rax, rbx
    shl rax, 6
    add rdi, rax
    lea rsi, [stmt_ident]
    call strcpy
    ; Init gfn_param_tidx[rbx*8 .. +7] = -1
    xor rcx, rcx
    lea rdx, [gfn_param_tidx]
    mov rax, rbx
    shl rax, 3
    lea rdx, [rdx + rax*8]
.init_pt:
    cmp rcx, 8
    jae .init_pt_done
    mov qword [rdx + rcx*8], -1
    inc rcx
    jmp .init_pt
.init_pt_done:
    xor rcx, rcx
    lea rdx, [gfn_tparam_trait]
    mov rax, rbx
    shl rax, 2
    add rdx, rax
.init_bt:
    cmp rcx, 4
    jae .init_bt_done
    mov byte [rdx + rcx], 255
    inc rcx
    jmp .init_bt
.init_bt_done:
    call next_token                       ; past '<'
    xor r12, r12                          ; tparam count
.tp_loop:
    cmp byte [current_token], TOKEN_IDENT
    jne .err
    cmp r12, 4
    jge .err
    lea rdi, [gfn_tparam_names]
    mov rax, rbx
    shl rax, 7
    add rdi, rax
    mov rax, r12
    shl rax, 5
    add rdi, rax
    lea rsi, [token_text]
    call strcpy
    call next_token
    cmp byte [current_token], TOKEN_COLON
    jne .tp_no_bound
    call next_token
    cmp byte [current_token], TOKEN_IDENT
    jne .err
    push rbx
    push r12
    lea rdi, [token_text]
    call find_trait
    pop r12
    pop rbx
    cmp rax, -1
    je .err
    lea rdx, [gfn_tparam_trait]
    mov rcx, rbx
    shl rcx, 2
    add rdx, rcx
    mov byte [rdx + r12], al
    call next_token
.tp_no_bound:
    inc r12
    cmp byte [current_token], TOKEN_COMMA
    jne .tp_close
    call next_token
    jmp .tp_loop
.tp_close:
    cmp byte [current_token], TOKEN_GT
    jne .err
    lea rcx, [gfn_tparam_count]
    mov [rcx + rbx*8], r12
    ; Record source_ptr right after '>' (before '(')
    mov rax, [source_ptr]
    lea rcx, [gfn_body_ptr]
    mov [rcx + rbx*8], rax
    call next_token                       ; now at '('
    cmp byte [current_token], TOKEN_LPAREN
    jne .err
    ; Scan parameter list to record param -> tparam index for type inference!
    xor r13, r13                          ; param index
    mov r14, 1                            ; paren depth
    call next_token
.scan_params:
    cmp byte [current_token], TOKEN_EOF
    je .err
    cmp byte [current_token], TOKEN_LPAREN
    jne .sp_not_lp
    inc r14
    call next_token
    jmp .scan_params
.sp_not_lp:
    cmp byte [current_token], TOKEN_RPAREN
    jne .sp_not_rp
    dec r14
    jz .params_end
    call next_token
    jmp .scan_params
.sp_not_rp:
    cmp r14, 1
    jne .sp_adv
    cmp byte [current_token], TOKEN_COMMA
    jne .sp_check_colon
    inc r13
    call next_token
    jmp .scan_params
.sp_check_colon:
    cmp byte [current_token], TOKEN_COLON
    jne .sp_adv
    call next_token
    cmp byte [current_token], TOKEN_IDENT
    jne .scan_params
    ; Check if token_text matches any tparam 0..r12-1
    xor rcx, rcx
.match_tp:
    cmp rcx, r12
    jae .sp_adv
    push rcx
    lea rdi, [gfn_tparam_names]
    mov rax, rbx
    shl rax, 7
    add rdi, rax
    mov rax, rcx
    shl rax, 5
    add rdi, rax
    lea rsi, [token_text]
    call strcmp
    pop rcx
    test rax, rax
    jnz .match_tp_next
    cmp r13, 8
    jge .sp_adv
    mov rax, rbx
    shl rax, 3
    add rax, r13
    lea rdx, [gfn_param_tidx]
    mov [rdx + rax*8], rcx
    jmp .sp_adv
.match_tp_next:
    inc rcx
    jmp .match_tp
.sp_adv:
    call next_token
    jmp .scan_params
.params_end:
    ; Skip until '{' (through optional -> RetType)
.find_lbrace:
    call next_token
    cmp byte [current_token], TOKEN_EOF
    je .err
    cmp byte [current_token], TOKEN_LBRACE
    jne .find_lbrace
    mov r13, 1                            ; brace depth
.skip_body:
    call next_token
    cmp byte [current_token], TOKEN_EOF
    je .err
    cmp byte [current_token], TOKEN_LBRACE
    jne .sb_not_lb
    inc r13
    jmp .skip_body
.sb_not_lb:
    cmp byte [current_token], TOKEN_RBRACE
    jne .skip_body
    dec r13
    jnz .skip_body
    mov rax, [source_ptr]
    lea rcx, [gfn_body_end]
    mov [rcx + rbx*8], rax
    inc qword [gfn_count]
    call next_token                       ; past '}'
    jmp .done
.err:
    call parser_fail
.done:
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; Parses call to generic function rdi (rsi = 1 if mono_arg_types already populated, 0 to infer).
; current_token == TOKEN_LPAREN. Returns rax = EXPR_CALL node.
parse_generic_fn_call_expr:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rbx, rdi                          ; gfn idx
    mov r15, rsi                          ; has_explicit

    ; Parse call arguments first into call_arg_pool
    call parse_indirect_call_args         ; rax = arg_count, rdx = arg_start
    cmp qword [parse_error_flag], 0
    jne .done
    mov r12, rax                          ; arg_count
    mov r13, rdx                          ; arg_start

    lea rcx, [gfn_tparam_count]
    mov r14, [rcx + rbx*8]                ; tparam_count
    test r15, r15
    jnz .have_types

    ; Infer mono_arg_types[0..r14-1] from arg expressions
    xor rcx, rcx
    lea rdx, [mono_arg_types]
.init_inf:
    cmp rcx, r14
    jae .inf_loop_start
    mov qword [rdx + rcx*8], TYPE_INT
    inc rcx
    jmp .init_inf
.inf_loop_start:
    xor rcx, rcx
.inf_loop:
    cmp rcx, r12
    jae .have_types
    cmp rcx, 8
    jae .have_types
    mov rax, rbx
    shl rax, 3
    add rax, rcx
    lea rdx, [gfn_param_tidx]
    mov r15, [rdx + rax*8]                ; tparam idx or -1
    cmp r15, -1
    je .inf_next
    push rcx
    mov rax, r13
    add rax, rcx
    mov rdi, [call_arg_pool + rax*8]
    call get_expr_type
    pop rcx
    test rax, rax
    jz .inf_next
    lea rdx, [mono_arg_types]
    mov [rdx + r15*8], rax
.inf_next:
    inc rcx
    jmp .inf_loop

.have_types:
    mov rdi, rbx
    mov rsi, r14
    call check_gfn_bounds
    lea rdi, [gfn_names]
    mov rax, rbx
    shl rax, 6
    add rdi, rax
    mov rsi, r14
    call build_mono_mangle_name
    lea rdi, [mono_mangle_buf]
    call find_function
    cmp rax, -1
    jne .have_fn

    ; Instantiate generic function!
    push qword [declaring_function_index]
    push qword [current_function_index]
    push qword [in_function_scope]
    call save_mono_lexer

    mov [active_tparam_count], r14
    xor rcx, rcx
.bind_fn_tp:
    cmp rcx, r14
    jae .bind_fn_done
    push rcx
    lea rdi, [active_tparam_names]
    mov rax, rcx
    shl rax, 5
    add rdi, rax
    lea rsi, [gfn_tparam_names]
    mov rax, rbx
    shl rax, 7
    add rsi, rax
    mov rax, rcx
    shl rax, 5
    add rsi, rax
    call strcpy
    pop rcx
    lea rdx, [mono_arg_types]
    mov rax, [rdx + rcx*8]
    lea rdx, [active_tparam_types]
    mov [rdx + rcx*8], rax
    inc rcx
    jmp .bind_fn_tp
.bind_fn_done:
    lea rcx, [gfn_body_ptr]
    mov rax, [rcx + rbx*8]
    mov [source_ptr], rax
    lea rcx, [gfn_body_end]
    mov rax, [rcx + rbx*8]
    mov [source_size], rax
    call next_token                       ; now at '('
    lea rdi, [stmt_ident]
    lea rsi, [mono_mangle_buf]
    call strcpy
    lea rdi, [stmt_ident]
    call parse_function_after_name
    mov qword [active_tparam_count], 0
    call restore_mono_lexer
    pop qword [in_function_scope]
    pop qword [current_function_index]
    pop qword [declaring_function_index]
    cmp qword [parse_error_flag], 0
    jne .done
    lea rdi, [mono_mangle_buf]
    call find_function
    cmp rax, -1
    je .gfn_err
.have_fn:
    mov rdi, rax
    mov rsi, r13                          ; arg_start
    mov rdx, r12                          ; arg_count
    call create_call_expr
    jmp .done
.gfn_err:
    call parser_fail
    xor rax, rax
.done:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ==================== Native json {}, {k:v}, component & mount ====================

; Helper: creates a string literal expr from C-string rdi. Returns rax = expr idx.
make_cstr_expr:
    call alloc_string_literal
    cmp qword [parse_error_flag], 0
    jne .done
    mov rdi, rax
    call create_string_expr
.done:
    ret

; Helper: concatenates string expr rdi + string expr rsi -> rax = OP_ADD expr.
concat_str_exprs:
    mov rdx, rsi
    mov rsi, rdi
    mov rdi, OP_ADD
    call create_binary_expr
    ret

; Parses `json { k1: v1, k2: v2, ... }` into a native JSON string expression.
parse_json_literal:
    push rbx
    push r12
    push r13
    call next_token                       ; past 'json'
    cmp byte [current_token], TOKEN_LBRACE
    jne .err
    call next_token                       ; past '{'
    lea rdi, [json_lbrace]
    call make_cstr_expr
    cmp qword [parse_error_flag], 0
    jne .done
    mov rbx, rax                          ; accumulator string expr
    xor r12, r12                          ; pair count
.loop:
    cmp byte [current_token], TOKEN_RBRACE
    je .finish
    cmp byte [current_token], TOKEN_EOF
    je .err
    cmp byte [current_token], TOKEN_IDENT
    je .have_key
    cmp byte [current_token], TOKEN_STRING
    jne .err
.have_key:
    ; Build `,"key":` or `"key":` in json_key_buf
    lea rdi, [json_key_buf]
    test r12, r12
    jz .no_comma
    mov byte [rdi], ','
    inc rdi
.no_comma:
    mov byte [rdi], '"'
    inc rdi
    lea rsi, [token_text]
.cp_k:
    mov al, [rsi]
    test al, al
    jz .k_end
    mov [rdi], al
    inc rsi
    inc rdi
    jmp .cp_k
.k_end:
    mov byte [rdi], '"'
    mov byte [rdi+1], ':'
    mov byte [rdi+2], 0
    lea rdi, [json_key_buf]
    call make_cstr_expr
    cmp qword [parse_error_flag], 0
    jne .done
    mov rdi, rbx
    mov rsi, rax
    call concat_str_exprs
    cmp qword [parse_error_flag], 0
    jne .done
    mov rbx, rax

    call next_token                       ; past key
    cmp byte [current_token], TOKEN_COLON
    jne .err
    call next_token                       ; past ':'
    call parse_expression
    cmp qword [parse_error_flag], 0
    jne .done
    mov r13, rax                          ; value expr
    mov rdi, r13
    call get_expr_type
    cmp rax, TYPE_STRING
    je .val_str
    ; Non-string value: convert via EXPR_INT_TO_STR
    mov rdi, r13
    mov rsi, EXPR_INT_TO_STR
    mov rdx, TYPE_STRING
    call create_unary_call_expr
    cmp qword [parse_error_flag], 0
    jne .done
    mov rdi, rbx
    mov rsi, rax
    call concat_str_exprs
    cmp qword [parse_error_flag], 0
    jne .done
    mov rbx, rax
    jmp .after_val
.val_str:
    lea rdi, [json_quote]
    call make_cstr_expr
    mov rdi, rbx
    mov rsi, rax
    call concat_str_exprs
    mov rdi, rax
    mov rsi, r13
    call concat_str_exprs
    mov rbx, rax
    lea rdi, [json_quote]
    call make_cstr_expr
    mov rdi, rbx
    mov rsi, rax
    call concat_str_exprs
    cmp qword [parse_error_flag], 0
    jne .done
    mov rbx, rax
.after_val:
    inc r12
    cmp byte [current_token], TOKEN_COMMA
    jne .loop
    call next_token
    jmp .loop
.finish:
    call next_token                       ; past '}'
    lea rdi, [json_rbrace]
    call make_cstr_expr
    cmp qword [parse_error_flag], 0
    jne .done
    mov rdi, rbx
    mov rsi, rax
    call concat_str_exprs
    jmp .done
.err:
    call parser_fail
    xor rax, rax
.done:
    pop r13
    pop r12
    pop rbx
    ret

; Parses anonymous object literal `{ k1: v1, k2: v2 }` into a synthesized struct literal.
parse_anon_object_literal:
    push rbx
    push r12
    push r13
    push r14
    mov rbx, [struct_count]
    cmp rbx, 64
    jge .err
    ; Synthesize struct name "__oN"
    lea rdi, [struct_names]
    mov rax, rbx
    shl rax, 6
    add rdi, rax
    mov byte [rdi], '_'
    mov byte [rdi+1], '_'
    mov byte [rdi+2], 'o'
    push rdi
    mov rdi, [anon_struct_count]
    inc qword [anon_struct_count]
    lea rsi, [runtime_number_buffer]
    call int_to_str
    pop rdi
    add rdi, 3
    mov rsi, rax
    call strcpy
    mov rax, [struct_total_fields]
    lea rcx, [struct_field_start]
    mov [rcx + rbx*8], rax
    mov al, [pending_is_union]
    mov [struct_is_union + rbx], al
    mov byte [pending_is_union], 0
    inc qword [struct_count]

    call next_token                       ; past '{'
    mov r14, [call_arg_sp]                ; scratch base for field value exprs
    xor r12, r12                          ; field count
.loop:
    cmp byte [current_token], TOKEN_RBRACE
    je .build
    cmp byte [current_token], TOKEN_EOF
    je .err_restore
    cmp byte [current_token], TOKEN_IDENT
    jne .err_restore
    mov r13, [struct_total_fields]
    cmp r13, 2048
    jge .err_restore
    lea rdi, [struct_field_names]
    mov rax, r13
    shl rax, 6
    add rdi, rax
    lea rsi, [token_text]
    call strcpy
    call next_token                       ; past field name
    cmp byte [current_token], TOKEN_COLON
    jne .err_restore
    call next_token                       ; past ':'
    push rbx
    push r12
    push r13
    push r14
    call parse_expression
    pop r14
    pop r13
    pop r12
    pop rbx
    cmp qword [parse_error_flag], 0
    jne .abort
    push rax
    mov rdi, rax
    call get_expr_type
    test rax, rax
    jnz .have_ft
    mov rax, TYPE_INT
.have_ft:
    lea rcx, [struct_field_types]
    mov [rcx + r13*8], rax
    inc qword [struct_total_fields]
    pop rax
    mov rcx, [call_arg_sp]
    cmp rcx, 1024
    jge .err_restore
    mov [call_arg_stack + rcx*8], rax
    inc qword [call_arg_sp]
    inc r12
    cmp byte [current_token], TOKEN_COMMA
    jne .loop
    call next_token
    jmp .loop
.build:
    call next_token                       ; past '}'
    lea rcx, [struct_field_count]
    mov [rcx + rbx*8], r12
    mov r13, [array_item_count]           ; pool start
    lea rax, [r13 + r12]
    cmp rax, 32768
    ja .err_restore
    xor rcx, rcx
.cp_vals:
    cmp rcx, r12
    jae .alloc_node
    mov rax, r14
    add rax, rcx
    mov rax, [call_arg_stack + rax*8]
    mov rdi, r13
    add rdi, rcx
    lea rsi, [array_item_pool]
    mov [rsi + rdi*8], rax
    inc rcx
    jmp .cp_vals
.alloc_node:
    add [array_item_count], r12
    mov rax, [array_item_count]
    mov [checked_program_array_pool_count], rax
    mov [call_arg_sp], r14
    call alloc_expr_node
    cmp qword [parse_error_flag], 0
    jne .done
    mov rdi, rax
    push rax
    call get_expr_ptr
    mov qword [rax], EXPR_TUPLE
    mov [rax+8], r13
    mov [rax+16], r12
    pop rax
    mov rdi, rax
    mov rsi, rbx
    add rsi, TYPE_STRUCT_BASE
    push rax
    call set_expr_type
    pop rax
    jmp .done
.err_restore:
    mov [call_arg_sp], r14
.err:
    call parser_fail
    xor rax, rax
    jmp .done
.abort:
    mov [call_arg_sp], r14
    xor rax, rax
.done:
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; Looks up component name rdi -> rax = index or -1.
find_component:
    push rbx
    push r12
    mov r12, rdi
    xor rbx, rbx
.loop:
    cmp rbx, [comp_count]
    jge .none
    lea rdi, [comp_names]
    mov rax, rbx
    shl rax, 6
    add rdi, rax
    mov rsi, r12
    call strcmp
    test rax, rax
    jz .found
    inc rbx
    jmp .loop
.found:
    mov rax, rbx
    pop r12
    pop rbx
    ret
.none:
    mov rax, -1
    pop r12
    pop rbx
    ret

; Native component definition: `component Name { state ...; props { ... }; template { ... } }`
parse_component_definition:
    push rbx
    push r12
    push r13
    call next_token                       ; past 'component'
    cmp byte [current_token], TOKEN_IDENT
    jne .err
    mov rbx, [comp_count]
    cmp rbx, 32
    jge .err
    lea rdi, [comp_names]
    mov rax, rbx
    shl rax, 6
    add rdi, rax
    lea rsi, [token_text]
    call strcpy
    lea rcx, [comp_tpl_exprs]
    mov qword [rcx + rbx*8], -1
    call next_token                       ; past name
    cmp byte [current_token], TOKEN_LBRACE
    jne .err
    call next_token                       ; past '{'
.body_loop:
    cmp byte [current_token], TOKEN_RBRACE
    je .finish
    cmp byte [current_token], TOKEN_EOF
    je .err
    cmp byte [current_token], TOKEN_IDENT
    jne .skip_tok
    lea rdi, [token_text]
    lea rsi, [kw_comp_template]
    call str_eq_literal
    test rax, rax
    jnz .read_template
    lea rdi, [token_text]
    lea rsi, [kw_comp_state]
    call str_eq_literal
    test rax, rax
    jnz .skip_state
.skip_tok:
    ; Skip nested braces if any
    cmp byte [current_token], TOKEN_LBRACE
    jne .skip_one
    mov r12, 1
.skip_blk:
    call next_token
    cmp byte [current_token], TOKEN_EOF
    je .err
    cmp byte [current_token], TOKEN_LBRACE
    jne .sb_r
    inc r12
    jmp .skip_blk
.sb_r:
    cmp byte [current_token], TOKEN_RBRACE
    jne .skip_blk
    dec r12
    jnz .skip_blk
.skip_one:
    call next_token
    jmp .body_loop
.skip_state:
    ; state name = expr
    call next_token                       ; state var name
    call next_token                       ; '='
    cmp byte [current_token], TOKEN_ASSIGN
    jne .body_loop
    call next_token
    call parse_expression
    jmp .body_loop
.read_template:
    ; Capture raw template text inside `{ ... }` verbatim into comp_tpl_buf
    ; Advance source_ptr to opening '{'
    mov rsi, [source_ptr]
.find_lb:
    cmp rsi, [source_size]
    jae .err
    mov al, [rsi]
    inc rsi
    cmp al, '{'
    jne .find_lb
    lea rdi, [comp_tpl_buf]
    mov r12, 1                            ; brace depth
    xor r13, r13                          ; length
.cap_loop:
    cmp rsi, [source_size]
    jae .err
    mov al, [rsi]
    inc rsi
    cmp al, '{'
    jne .cap_chk_r
    inc r12
    jmp .cap_store
.cap_chk_r:
    cmp al, '}'
    jne .cap_store
    dec r12
    jz .cap_done
.cap_store:
    cmp r13, 2000
    jge .cap_loop
    mov [rdi + r13], al
    inc r13
    jmp .cap_loop
.cap_done:
    mov byte [rdi + r13], 0
    mov [source_ptr], rsi
    lea rdi, [comp_tpl_buf]
    call make_cstr_expr
    cmp qword [parse_error_flag], 0
    jne .done
    lea rcx, [comp_tpl_exprs]
    mov [rcx + rbx*8], rax
    call next_token
    jmp .body_loop
.finish:
    inc qword [comp_count]
    call next_token                       ; past '}'
    jmp .done
.err:
    call parser_fail
.done:
    pop r13
    pop r12
    pop rbx
    ret

; Native `mount(CompName, "#app")` -> prints rendered `<div id="app" data-component="CompName">...</div>`
parse_mount_statement:
    push rbx
    push r12
    push r13
    call next_token                       ; past 'mount'
    cmp byte [current_token], TOKEN_LPAREN
    jne .err
    call next_token                       ; past '('
    cmp byte [current_token], TOKEN_IDENT
    jne .err
    lea rdi, [token_text]
    call find_component
    cmp rax, -1
    je .err
    mov rbx, rax                          ; comp_idx
    call next_token                       ; past comp name
    cmp byte [current_token], TOKEN_COMMA
    jne .err
    call next_token                       ; past ','
    call parse_expression                 ; selector string expr
    cmp qword [parse_error_flag], 0
    jne .done
    mov r12, rax                          ; selector expr
    cmp byte [current_token], TOKEN_RPAREN
    jne .err
    call next_token                       ; past ')'

    ; Build `<div id="<sel>" data-component="<Name>"><template></div>`
    lea rdi, [comp_html_prefix]
    call make_cstr_expr
    mov rdi, rax
    mov rsi, r12
    call concat_str_exprs
    mov r13, rax
    lea rdi, [comp_html_mid]
    call make_cstr_expr
    mov rdi, r13
    mov rsi, rax
    call concat_str_exprs
    mov r13, rax
    lea rdi, [comp_names]
    mov rax, rbx
    shl rax, 6
    add rdi, rax
    call make_cstr_expr
    mov rdi, r13
    mov rsi, rax
    call concat_str_exprs
    mov r13, rax
    lea rdi, [comp_html_end]
    call make_cstr_expr
    mov rdi, r13
    mov rsi, rax
    call concat_str_exprs
    mov r13, rax
    lea rcx, [comp_tpl_exprs]
    mov rsi, [rcx + rbx*8]
    cmp rsi, -1
    je .no_tpl
    mov rdi, r13
    call concat_str_exprs
    mov r13, rax
.no_tpl:
    lea rdi, [comp_html_close]
    call make_cstr_expr
    mov rdi, r13
    mov rsi, rax
    call concat_str_exprs
    mov r13, rax

    ; Emit STMT_PRINT of the rendered HTML string
    mov r12, [print_item_count]
    mov rdi, r13
    call store_print_item
    cmp qword [parse_error_flag], 0
    jne .done
    mov rdi, r12
    mov rsi, 1
    call create_print_statement
    jmp .done
.err:
    call parser_fail
    xor rax, rax
.done:
    pop r13
    pop r12
    pop rbx
    ret

; type Name = TypeAnnotation
parse_type_alias:
    push rbx
    call next_token                       ; past 'type'
    cmp byte [current_token], TOKEN_IDENT
    jne .err
    mov rbx, [type_alias_count]
    cmp rbx, 64
    jge .err
    lea rdi, [type_alias_names]
    mov rax, rbx
    shl rax, 6
    add rdi, rax
    lea rsi, [token_text]
    call strcpy
    call next_token
    cmp byte [current_token], TOKEN_ASSIGN
    jne .err
    call next_token
    call parse_type_annotation
    cmp qword [parse_error_flag], 0
    jne .done
    lea rcx, [type_alias_types]
    mov [rcx + rbx*8], rax
    inc qword [type_alias_count]
    mov qword [pending_is_pub], 0
    jmp .done
.err:
    call parser_fail
.done:
    pop rbx
    ret

; const NAME [: Type] = expr  -> returns statement index
parse_const_definition:
    push rbx
    push r12
    call next_token                       ; past 'const'
    cmp byte [current_token], TOKEN_IDENT
    jne .err
    call copy_current_ident
    lea rdi, [stmt_ident]
    call declare_symbol
    cmp qword [parse_error_flag], 0
    jne .done
    mov rbx, rax
    lea rcx, [symbol_is_const]
    mov byte [rcx + rbx], 1
    mov qword [pending_is_pub], 0
    call next_token
    cmp byte [current_token], TOKEN_COLON
    jne .no_type
    call next_token
    call parse_type_annotation
    cmp qword [parse_error_flag], 0
    jne .done
    test rax, rax
    jz .no_type
    lea rcx, [symbol_type]
    mov [rcx + rbx*8], rax
    lea rcx, [symbol_annotated]
    mov byte [rcx + rbx], 1
.no_type:
    cmp byte [symbol_annotated+rbx],0
    jne .decl_ok
    cmp qword [legacy_depth],0
    jne .decl_ok
    cmp byte [allow_infer],0
    jne .decl_ok
    mov edi,ERR_ANNOTATION
    call parser_fail_code
    jmp .done
.decl_ok:
    cmp byte [current_token], TOKEN_ASSIGN
    jne .err
    call next_token
    call parse_expression
    cmp qword [parse_error_flag], 0
    jne .done
    mov rdi, rbx
    mov rsi, rax
    call create_assign_statement
    jmp .done
.err:
    call parser_fail
.done:
    pop r12
    pop rbx
    ret

; impl StructName { fn method(self, ...) { ... } }

find_trait:
    ; rdi = name; returns index or -1
    push rbx
    push r12
    mov r12, rdi
    xor rbx, rbx
.loop:
    cmp rbx, [trait_count]
    jae .none
    mov rax, rbx
    shl rax, 6
    lea rdi, [trait_names]
    add rdi, rax
    mov rsi, r12
    call strcmp
    test rax, rax
    jz .found
    inc rbx
    jmp .loop
.none:
    mov rax, -1
    jmp .done
.found:
    mov rax, rbx
.done:
    pop r12
    pop rbx
    ret

add_trait:
    ; rdi = name; returns index or -1
    push rbx
    push r12
    mov r12, rdi
    call find_trait
    cmp rax, -1
    jne .done
    mov rbx, [trait_count]
    cmp rbx, 32
    jge .err
    mov rax, rbx
    shl rax, 6
    lea rdi, [trait_names]
    add rdi, rax
    mov rsi, r12
    call strcpy
    mov qword [trait_method_count + rbx*8], 0
    inc qword [trait_count]
    mov rax, rbx
    jmp .done
.err:
    mov rax, -1
.done:
    pop r12
    pop rbx
    ret

trait_add_method:
    ; rdi = trait idx, rsi = method name
    push rbx
    push r12
    mov rbx, rdi
    mov r12, rsi
    mov rcx, [trait_method_count + rbx*8]
    cmp rcx, 16
    jge .done
    mov rax, rbx
    imul rax, rax, 16
    add rax, rcx
    shl rax, 6
    lea rdi, [trait_method_names]
    add rdi, rax
    mov rsi, r12
    call strcpy
    inc qword [trait_method_count + rbx*8]
.done:
    pop r12
    pop rbx
    ret

trait_add_pair:
    ; rdi = struct idx, rsi = trait idx
    mov rax, [trait_pair_count]
    cmp rax, 64
    jge .done
    mov rcx, rdi
    shl rcx, 8
    or rcx, rsi
    lea rdx, [trait_pairs]
    mov [rdx + rax*8], rcx
    inc qword [trait_pair_count]
.done:
    ret

; Every `impl Trait for Type` must define each method the trait declares.

; rdi = struct idx, rsi = trait idx: every declared method must exist.
check_one_trait_impl:
    push rbx
    push r12
    push r13
    push r14
    mov r12, rdi
    mov r13, rsi
    xor r14, r14
.loop:
    cmp r14, [trait_method_count + r13*8]
    jae .done
    mov rax, r13
    imul rax, rax, 16
    add rax, r14
    shl rax, 6
    lea rsi, [trait_method_names]
    add rsi, rax
    mov rdi, r12
    call build_method_name
    lea rdi, [method_mangle_buf]
    call find_function
    cmp rax, -1
    jne .next
    mov edi, ERR_TRAIT
    call parser_fail_code
    jmp .done
.next:
    inc r14
    jmp .loop
.done:
    pop r14
    pop r13
    pop r12
    pop rbx
    ret


; rdi = struct idx, rsi = trait idx; 1 when `impl Trait for Type` exists.
trait_pair_exists:
    push rbx
    push r12
    mov r12, rdi
    mov rbx, rsi
    xor rcx, rcx
.loop:
    cmp rcx, [trait_pair_count]
    jae .none
    lea rax, [trait_pairs]
    mov rdx, [rax + rcx*8]
    mov rax, rdx
    shr rax, 8
    cmp rax, r12
    jne .next
    and rdx, 255
    cmp rdx, rbx
    jne .next
    mov rax, 1
    jmp .done
.next:
    inc rcx
    jmp .loop
.none:
    xor eax, eax
.done:
    pop r12
    pop rbx
    ret

; rdi = gfn idx, rsi = tparam count; enforces `<T: Trait>` on inferred types.
check_gfn_bounds:
    push rbx
    push r12
    push r13
    push r14
    mov r12, rdi
    mov r13, rsi
    xor r14, r14
.loop:
    cmp r14, r13
    jae .done
    lea rax, [gfn_tparam_trait]
    mov rcx, r12
    shl rcx, 2
    add rax, rcx
    movzx ecx, byte [rax + r14]
    cmp ecx, 255
    je .next
    lea rax, [mono_arg_types]
    mov rdx, [rax + r14*8]
    test rdx, rdx
    jz .next
    cmp rdx, TYPE_STRUCT_BASE
    jb .fail
    sub rdx, TYPE_STRUCT_BASE
    mov rdi, rdx
    mov rsi, rcx
    call trait_pair_exists
    test rax, rax
    jz .fail
.next:
    inc r14
    jmp .loop
.fail:
    mov edi, ERR_TRAIT_BOUND
    call parser_fail_code
.done:
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

check_trait_impls:
    push rbx
    push r12
    push r13
    push r14
    push r15
    xor rbx, rbx
.pair_loop:
    cmp rbx, [trait_pair_count]
    jae .done
    lea rax, [trait_pairs]
    mov rcx, [rax + rbx*8]
    mov r12, rcx
    shr r12, 8
    mov r13, rcx
    and r13, 255
    xor r14, r14
.method_loop:
    cmp r14, [trait_method_count + r13*8]
    jae .next_pair
    mov rax, r13
    imul rax, rax, 16
    add rax, r14
    shl rax, 6
    lea rsi, [trait_method_names]
    add rsi, rax
    mov rdi, r12
    call build_method_name
    lea rdi, [method_mangle_buf]
    call find_function
    cmp rax, -1
    jne .method_ok
    mov edi, ERR_TRAIT
    call parser_fail_code
    jmp .done
.method_ok:
    inc r14
    jmp .method_loop
.next_pair:
    inc rbx
    jmp .pair_loop
.done:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; trait Name { fn m(self) -> T ... }
parse_trait_definition:
    push rbx
    push r12
    call next_token
    cmp byte [current_token], TOKEN_IDENT
    jne .err
    lea rdi, [token_text]
    call add_trait
    cmp rax, -1
    je .err
    mov r12, rax
    call next_token
    cmp byte [current_token], TOKEN_LBRACE
    jne .err
    call next_token
.loop:
    cmp byte [current_token], TOKEN_RBRACE
    je .finish
    cmp byte [current_token], TOKEN_EOF
    je .err
    cmp byte [current_token], TOKEN_PUB
    jne .want_fn
    call next_token
.want_fn:
    cmp byte [current_token], TOKEN_FN
    jne .err
    call next_token
    cmp byte [current_token], TOKEN_IDENT
    jne .err
    mov rdi, r12
    lea rsi, [token_text]
    call trait_add_method
    call next_token
.skip:
    cmp byte [current_token], TOKEN_RBRACE
    je .finish
    cmp byte [current_token], TOKEN_FN
    je .loop
    cmp byte [current_token], TOKEN_PUB
    je .loop
    cmp byte [current_token], TOKEN_EOF
    je .err
    call next_token
    jmp .skip
.finish:
    call next_token
    pop r12
    pop rbx
    ret
.err:
    call parser_fail
    pop r12
    pop rbx
    ret

parse_impl_block:
    push rbx
    push r12
    push r13
    mov qword [impl_trait_idx], -1
    call next_token                       ; past 'impl'
    cmp byte [current_token], TOKEN_IDENT
    jne .err
    lea rdi, [stmt_ident]
    lea rsi, [token_text]
    call strcpy
    call next_token
    cmp byte [current_token], TOKEN_FOR
    je .trait_impl
    lea rdi, [stmt_ident]
    call find_struct
    cmp rax, -1
    je .err
    mov r12, rax                          ; struct_idx
    mov [current_impl_struct], r12
    cmp byte [current_token], TOKEN_LBRACE
    jne .err
    call next_token
    jmp .loop
.trait_impl:
    call next_token                       ; past 'for'
    cmp byte [current_token], TOKEN_IDENT
    jne .err
    lea rdi, [impl_type_name]
    lea rsi, [token_text]
    call strcpy
    lea rdi, [impl_type_name]
    call find_struct
    cmp rax, -1
    je .err
    mov r12, rax                          ; struct_idx
    mov [current_impl_struct], r12
    lea rdi, [stmt_ident]
    call find_trait
    cmp rax, -1
    je .err
    mov rdi, r12
    mov rsi, rax
    mov [impl_trait_idx], rax
    call trait_add_pair

    call next_token
    cmp byte [current_token], TOKEN_LBRACE
    jne .err
    call next_token
.loop:
    cmp byte [current_token], TOKEN_RBRACE
    je .finish
    cmp byte [current_token], TOKEN_EOF
    je .err
    cmp byte [current_token], TOKEN_PUB
    jne .expect_fn
    mov qword [pending_is_pub], 1
    call next_token
.expect_fn:
    cmp byte [current_token], TOKEN_FN
    jne .err
    call next_token                       ; past 'fn'
    cmp byte [current_token], TOKEN_IDENT
    jne .err
    mov rdi, r12
    lea rsi, [token_text]
    call build_method_name
    lea rdi, [stmt_ident]
    lea rsi, [method_mangle_buf]
    call strcpy
    call next_token                       ; past method name
    lea rdi, [stmt_ident]
    call parse_function_after_name
    cmp qword [parse_error_flag], 0
    jne .done_reset
    jmp .loop
.finish:
    call next_token                       ; past '}'
    mov rax, [impl_trait_idx]
    cmp rax, -1
    je .done_reset
    mov rdi, r12
    mov rsi, rax
    call check_one_trait_impl
    mov qword [impl_trait_idx], -1
    jmp .done_reset
.err:
    call parser_fail
.done_reset:
    mov qword [current_impl_struct], -1
    mov qword [pending_is_pub], 0
    pop r13
    pop r12
    pop rbx
    ret

parse_program:
    push rbx
    push r12
    push r13
    call reset_semantic_state
    mov rbx, -1
    mov r12, -1
.loop:
    cmp byte [current_token], TOKEN_EOF
    je .done
    cmp byte [current_token], TOKEN_MOD_ENTER
    je .mod_enter_stmt
    cmp byte [current_token], TOKEN_MOD_EXIT
    je .mod_exit_stmt
    cmp byte [current_token], TOKEN_CIRCULAR_IMPORT
    je .circular_import_stmt
    cmp byte [current_token], TOKEN_PUB
    je .pub_stmt
    cmp byte [current_token], TOKEN_IMPORT
    je .import_stmt
    cmp byte [current_token],TOKEN_EXTERN
    je .external
    cmp byte [current_token], TOKEN_FN
    je .fn_stmt
    cmp byte [current_token], TOKEN_STRUCT
    je .struct_stmt
    cmp byte [current_token], TOKEN_UNION
    je .union_stmt
    cmp byte [current_token], TOKEN_ENUM
    je .enum_stmt
    cmp byte [current_token], TOKEN_TRAIT
    je .trait_stmt
    cmp byte [current_token], TOKEN_IMPL
    je .impl_stmt
    cmp byte [current_token], TOKEN_TYPE
    je .type_stmt
    cmp byte [current_token], TOKEN_CONST
    je .const_stmt
    cmp byte [current_token], TOKEN_ASYNC
    je .async_stmt
    cmp byte [current_token], TOKEN_COMPONENT
    je .component_stmt
    cmp byte [current_token], TOKEN_MAIN
    je .main_stmt
    call parse_statement
    cmp qword [parse_error_flag], 0
    jne .error
    cmp rax, -1
    je .loop
    cmp rbx, -1
    jne .append
    mov rbx, rax
    mov r12, rax
    jmp .loop
.mod_enter_stmt:
    mov rax, [module_id_sp]
    cmp rax, 32
    jge .error
    mov rcx, [current_module_id]
    lea rdx, [module_id_stack]
    mov [rdx + rax*8], rcx
    inc qword [module_id_sp]
    inc qword [next_module_id]
    mov rax, [next_module_id]
    mov [current_module_id], rax
    call next_token
    cmp byte [current_token], TOKEN_STRING
    jne .loop
    call next_token
    jmp .loop
.mod_exit_stmt:
    cmp qword [module_id_sp], 0
    je .error
    dec qword [module_id_sp]
    mov rax, [module_id_sp]
    lea rdx, [module_id_stack]
    mov rcx, [rdx + rax*8]
    mov [current_module_id], rcx
    call next_token
    jmp .loop
.circular_import_stmt:
    mov rdi, ERR_CIRCULAR_IMPORT
    call parser_fail_code
    jmp .error
.pub_stmt:
    mov qword [pending_is_pub], 1
    call next_token
    jmp .loop
.trait_stmt:
    call parse_trait_definition
    cmp qword [parse_error_flag], 0
    jne .error
    jmp .loop
.impl_stmt:
    call parse_impl_block
    cmp qword [parse_error_flag], 0
    jne .error
    jmp .loop
.type_stmt:
    call parse_type_alias
    cmp qword [parse_error_flag], 0
    jne .error
    jmp .loop
.const_stmt:
    call parse_const_definition
    cmp qword [parse_error_flag], 0
    jne .error
    cmp rbx, -1
    jne .append
    mov rbx, rax
    mov r12, rax
    jmp .loop
.component_stmt:
    call parse_component_definition
    cmp qword [parse_error_flag], 0
    jne .error
    jmp .loop
.import_stmt:
    call parse_import_statement
    cmp qword [parse_error_flag], 0
    jne .error
    jmp .loop
.external:
    call parse_external_function
    cmp qword [parse_error_flag],0
    jne .error
    jmp .loop
.async_stmt:
    call next_token
    cmp byte [current_token], TOKEN_FN
    jne .error
    jmp .fn_stmt
.fn_stmt:
    call parse_fn_definition
    cmp qword [parse_error_flag], 0
    jne .error
    jmp .loop
.union_stmt:
    mov byte [pending_is_union], 1
.struct_stmt:
    call parse_struct_definition
    cmp qword [parse_error_flag], 0
    jne .error
    jmp .loop
.enum_stmt:
    call parse_enum_definition
    cmp qword [parse_error_flag], 0
    jne .error
    jmp .loop
.main_stmt:
    call parse_main_block
    cmp qword [parse_error_flag], 0
    jne .error
    mov r13, rax
    cmp r13, -1
    je .loop
    cmp rbx, -1
    jne .append_main
    mov rbx, r13
    mov r12, r13
    jmp .loop
.append_main:
    mov rdi, r12
    mov rsi, r13
    push rsi
    call link_statements
    pop r12
    jmp .loop
.append:
    mov rdi, r12
    mov rsi, rax
    push rsi
    call link_statements
    pop r12
    jmp .loop
.done:
    cmp qword [defer_count], 0
    je .no_top_defer
    mov rdi, rbx
    call append_defers_reverse
    mov rbx, rax
    mov qword [defer_count], 0
.no_top_defer:
    cmp rbx, -1
    jne .have_program
    ; Declaration-only files need no top-level statement. Generic templates
    ; have their own tables until the first instantiation.
    cmp qword [gstruct_count], 0
    jne .have_program
    cmp qword [gfn_count], 0
    jne .have_program
    cmp qword [type_alias_count], 0
    jne .have_program
    cmp qword [comp_count], 0
    jne .have_program
    cmp qword [function_count], 0
    jne .have_program
    cmp qword [struct_count], 0
    jne .have_program
    cmp qword [enum_count], 0
    je .error
.have_program:
    mov [checked_program_top_statement], rbx
    lea rax, [checked_program_print_count]
    pop r13
    pop r12
    pop rbx
    ret
.error:
    xor rax, rax
    pop r13
    pop r12
    pop rbx
    ret

reset_runtime_state:
    push rdi
    push rcx
    push rax

    mov qword [checked_program_print_count], 0
    mov qword [function_return_flag], 0
    mov qword [function_return_value], 0
    lea rdi, [symbol_runtime_values]
    mov rcx, 512
    xor rax, rax
    rep stosq

    pop rax
    pop rcx
    pop rdi
    ret

clear_runtime_print_line:
    push rdi
    push rcx
    push rax

    lea rdi, [runtime_print_line]
    mov rcx, 512
    xor rax, rax
    rep stosb

    pop rax
    pop rcx
    pop rdi
    ret

append_runtime_text:
    push rbx
    push r12
    push r13

    mov r12, rdi
    lea r13, [runtime_print_line]
    xor rbx, rbx
.find_end:
    cmp byte [r13+rbx], 0
    je .copy
    inc rbx
    cmp rbx, 511
    jl .find_end
    jmp .done

.copy:
    mov al, [r12]
    cmp al, 0
    je .terminate
    cmp rbx, 511
    jge .terminate
    mov [r13+rbx], al
    inc r12
    inc rbx
    jmp .copy

.terminate:
    mov byte [r13+rbx], 0

.done:
    pop r13
    pop r12
    pop rbx
    ret

store_runtime_print_line:
    push rbx
    push r12

    mov rbx, [checked_program_print_count]
    cmp rbx, 1024
    jge .error

    mov r12, [string_storage_offset]
    cmp r12, 65408
    jg .error

    lea rdi, [checked_program_string_storage + r12]
    mov rsi, rdi
    push rdi
    lea rsi, [runtime_print_line]
    call strcpy
    pop rdi

    mov qword [checked_program_kinds + rbx*8], PRINT_KIND_STRING
    mov [checked_program_values + rbx*8], rdi

    push rdi
    call strlen
    pop rdi
    inc rax
    add [string_storage_offset], rax
    inc qword [checked_program_print_count]

    mov rax, 1
    pop r12
    pop rbx
    ret

.error:
    call parser_fail
    pop r12
    pop rbx
    ret

; Binds call arguments into the callee parameter slots for the tree-walking
; interpreter (void run). The compiled path passes arguments in registers.
; rdi = node with [8] = function index, [16] = argument start, [24] = count
bind_runtime_call_args:
    push rbx
    push r12
    push r13
    push r14
    push r15

    mov r15, [rdi+8]
    cmp r15, [function_count]
    jae .fail
    mov r12, [rdi+16]
    mov r13, [rdi+24]
    mov rax, [function_param_counts + r15*8]
    cmp r13, rax
    jg .fail

    xor r14, r14
.loop:
    cmp r14, r13
    jae .done
    mov rcx, r12
    add rcx, r14
    mov rdi, [call_arg_pool + rcx*8]
    call eval_numeric_expr
    cmp qword [parse_error_flag], 0
    jne .done
    mov rcx, [function_param_starts + r15*8]
    add rcx, r14
    mov rcx, [function_param_slot_pool + rcx*8]
    mov [symbol_runtime_values + rcx*8], rax
    inc r14
    jmp .loop

.done:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret
.fail:
    call parser_fail
    jmp .done

eval_numeric_expr:
    push rbx
    push r12
    push r13

    cmp rdi, [expr_count]
    jae .error
    call get_expr_ptr
    mov r12, rax
    mov rbx, [r12]
    cmp rbx, EXPR_NUMBER
    je .number
    cmp rbx, EXPR_VARIABLE
    je .variable
    cmp rbx, EXPR_BINARY
    je .binary
    cmp rbx, EXPR_CALL
    je .call
    jmp .error

.number:
    mov rax, [r12+8]
    jmp .done

.variable:
    mov rax, [r12+8]
    mov rax, [symbol_runtime_values + rax*8]
    jmp .done

.call:
    mov rdi, r12
    call bind_runtime_call_args
    cmp qword [parse_error_flag], 0
    jne .done
    mov rdi, [r12+8]
    call execute_function_by_index
    cmp qword [parse_error_flag], 0
    jne .done
    jmp .done

.binary:
    push qword [r12+8]
    push qword [r12+24]
    push qword [r12+16]
    mov rdi, [rsp]
    call eval_numeric_expr
    cmp qword [parse_error_flag], 0
    jne .binary_error
    mov r13, rax
    mov rdi, [rsp+8]
    call eval_numeric_expr
    cmp qword [parse_error_flag], 0
    jne .binary_error
    mov rcx, rax
    mov rbx, [rsp+16]
    add rsp, 24
    mov rax, r13
    cmp rbx, OP_ADD
    je .add
    cmp rbx, OP_SUB
    je .sub
    cmp rbx, OP_MUL
    je .mul
    cmp rbx, OP_DIV
    je .div
    cmp rbx, OP_EQ
    je .eq
    cmp rbx, OP_NE
    je .ne
    cmp rbx, OP_LT
    je .lt
    cmp rbx, OP_LE
    je .le
    cmp rbx, OP_GT
    je .gt
    cmp rbx, OP_GE
    je .ge
    jmp .error

.binary_error:
    add rsp, 24
    jmp .done

.add:
    add rax, rcx
    jmp .done
.sub:
    sub rax, rcx
    jmp .done
.mul:
    imul rax, rcx
    jmp .done
.div:
    test rcx, rcx
    jz .error
    cqo
    idiv rcx
    jmp .done
.eq:
    xor rax, rax
    cmp r13, rcx
    jne .done
    mov rax, 1
    jmp .done
.ne:
    xor rax, rax
    cmp r13, rcx
    je .done
    mov rax, 1
    jmp .done
.lt:
    xor rax, rax
    cmp r13, rcx
    jge .done
    mov rax, 1
    jmp .done
.le:
    xor rax, rax
    cmp r13, rcx
    jg .done
    mov rax, 1
    jmp .done
.gt:
    xor rax, rax
    cmp r13, rcx
    jle .done
    mov rax, 1
    jmp .done
.ge:
    xor rax, rax
    cmp r13, rcx
    jl .done
    mov rax, 1
    jmp .done

.error:
    call parser_fail

.done:
    pop r13
    pop r12
    pop rbx
    ret

append_print_expr_to_runtime_line:
    push rbx

    call get_expr_ptr
    mov rbx, [rax]
    cmp rbx, EXPR_STRING
    jne .numeric
    mov rdi, [rax+8]
    call append_runtime_text
    jmp .done

.numeric:
    pop rbx
    call eval_numeric_expr
    push rbx
    cmp qword [parse_error_flag], 0
    jne .done
    mov rdi, rax
    lea rsi, [runtime_number_buffer]
    call int_to_str
    mov rdi, rax
    call append_runtime_text

.done:
    pop rbx
    ret

execute_statement_chain:
    push rbx
    push r12
    push r13
    push r14

    mov rbx, rdi
.stmt_loop:
    cmp rbx, -1
    je .done
    cmp rbx, [statement_count]
    jae .error
    mov rdi, rbx
    call get_stmt_ptr
    mov r12, rax
    mov r13, [r12]
    cmp r13, STMT_ASSIGN
    je .assign
    cmp r13, STMT_PRINT
    je .print
    cmp r13, STMT_WHILE
    je .while_stmt
    cmp r13, STMT_IF
    je .if_stmt
    cmp r13, STMT_CALL
    je .call_stmt
    cmp r13, STMT_RETURN
    je .return_stmt
    jmp .error

.typed_assign:
    ; Check labeled loop: `outer: for ...` / `outer: while ...` / `outer: loop ...`
    call next_token                       ; past ':'
    cmp byte [current_token], TOKEN_FOR
    je .labeled_for
    cmp byte [current_token], TOKEN_WHILE
    je .labeled_while
    cmp byte [current_token], TOKEN_LOOP
    je .labeled_loop
    push r12
    lea rdi, [stmt_ident]
    call find_symbol
    cmp rax, -1
    jne .typed_have_sym
    lea rdi, [stmt_ident]
    call declare_symbol
    cmp qword [parse_error_flag], 0
    jne .typed_done
.typed_have_sym:
    mov r12, rax
    call parse_type_annotation
    jmp .typed_after_parse_annot
.labeled_for:
    lea rdi, [pending_loop_label]
    lea rsi, [stmt_ident]
    call strcpy
    call parse_for_statement
    jmp .done
.labeled_while:
    lea rdi, [pending_loop_label]
    lea rsi, [stmt_ident]
    call strcpy
    call parse_while_statement
    jmp .done
.labeled_loop:
    lea rdi, [pending_loop_label]
    lea rsi, [stmt_ident]
    call strcpy
    call parse_loop_statement
    jmp .done
.typed_after_parse_annot:
    cmp qword [parse_error_flag], 0
    jne .typed_done
    test rax, rax
    jz .typed_after_annot
    lea rcx, [symbol_type]
    mov rdx, [rcx + r12*8]
    test rdx, rdx
    jz .typed_set_sym
    cmp rdx, rax
    je .typed_after_annot
    mov rdi, ERR_TYPE_CONFLICT
    call parser_fail_code
    jmp .typed_done
.typed_set_sym:
    mov rdx,[annotation_extent]
    mov [symbol_extent+r12*8],rdx
    mov [rcx + r12*8], rax
    lea rcx, [symbol_annotated]
    mov byte [rcx + r12], 1
.typed_after_annot:
    mov rdi, r12
    call parse_assignment_after_assign
.typed_done:
    pop r12
    jmp .done

.assign:
    mov rdi, [r12+16]
    call eval_numeric_expr
    cmp qword [parse_error_flag], 0
    jne .done
    mov rdx, [r12+8]
    mov [symbol_runtime_values + rdx*8], rax
    jmp .next

.print:
    call clear_runtime_print_line
    mov r13, [r12+8]
    mov r14, [r12+16]
.print_item_loop:
    test r14, r14
    jz .emit_print
    mov rdi, [checked_program_print_items + r13*8]
    call append_print_expr_to_runtime_line
    cmp qword [parse_error_flag], 0
    jne .done
    inc r13
    dec r14
    jmp .print_item_loop
.emit_print:
    call store_runtime_print_line
    cmp qword [parse_error_flag], 0
    jne .done
    jmp .next

.while_stmt:
.while_loop:
    mov rdi, [r12+8]
    call eval_numeric_expr
    cmp qword [parse_error_flag], 0
    jne .done
    test rax, rax
    jz .next
    mov rdi, [r12+16]
    call execute_statement_chain
    cmp qword [parse_error_flag], 0
    jne .done
    cmp qword [function_return_flag], 0
    jne .done
    jmp .while_loop

.if_stmt:
    mov rdi, [r12+8]
    call eval_numeric_expr
    cmp qword [parse_error_flag], 0
    jne .done
    test rax, rax
    jz .else_branch
    mov rdi, [r12+16]
    call execute_statement_chain
    cmp qword [parse_error_flag], 0
    jne .done
    cmp qword [function_return_flag], 0
    jne .done
    jmp .next

.call_stmt:
    mov rdi, r12
    call bind_runtime_call_args
    cmp qword [parse_error_flag], 0
    jne .done
    mov rdi, [r12+8]
    call execute_function_by_index
    cmp qword [parse_error_flag], 0
    jne .done
    jmp .next

.return_stmt:
    mov rdi, [r12+8]
    call eval_numeric_expr
    cmp qword [parse_error_flag], 0
    jne .done
    mov [function_return_value], rax
    mov qword [function_return_flag], 1
    jmp .done

.else_branch:
    mov rdi, [r12+24]
    cmp rdi, -1
    je .next
    call execute_statement_chain
    cmp qword [parse_error_flag], 0
    jne .done
    cmp qword [function_return_flag], 0
    jne .done
    jmp .next

.next:
    mov rbx, [r12+32]
    jmp .stmt_loop

.error:
    call parser_fail

.done:
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; Iterate argument -> parameter type propagation until stable: a parameter that is
; only ever passed another parameter's value needs a second round before codegen
; can tell a string from an array.
resolve_param_types:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov r14, 4                          ; bounded fixpoint
.round:
    xor r15, r15                        ; changed flag
    xor rbx, rbx
.node:
    cmp rbx, [expr_count]
    jae .round_done
    lea rax, [checked_program_expr_nodes]
    mov rcx, rbx
    shl rcx, 5
    add rax, rcx
    cmp qword [rax], EXPR_CALL
    jne .next_node
    mov r13, [rax+8]                    ; function index
    cmp r13, 0
    jl .next_node
    cmp r13, 512
    jge .next_node
    mov r12, [rax+16]                   ; argument start
    mov rcx, [rax+24]                   ; argument count
    xor rdx, rdx
.arg_loop:
    cmp rdx, rcx
    jae .next_node
    push rcx
    push rdx
    lea rax, [call_arg_pool]
    mov rdi, r12
    add rdi, rdx
    mov rdi, [rax + rdi*8]              ; argument expression index
    call get_expr_type
    cmp rax, 0
    jne .have_arg_type
    lea rdx, [checked_program_expr_nodes]
    mov rcx, rdi
    shl rcx, 5
    add rdx, rcx
    cmp qword [rdx], EXPR_VARIABLE
    jne .have_arg_type
    lea rcx, [symbol_type]
    mov rdx, [rdx+8]
    mov rax, [rcx + rdx*8]
.have_arg_type:
    pop rdx
    pop rcx
    test rax, rax
    jz .arg_next
    lea rdi, [function_param_starts]
    mov rdi, [rdi + r13*8]
    add rdi, rdx
    lea rsi, [function_param_slot_pool]
    mov rsi, [rsi + rdi*8]
    cmp rsi, 0
    jl .arg_next
    lea rdi, [symbol_type]
    cmp qword [rdi + rsi*8], 0
    jne .arg_next
    mov [rdi + rsi*8], rax
    mov r15, 1
.arg_next:
    inc rdx
    jmp .arg_loop
.next_node:
    inc rbx
    jmp .node
.round_done:
    test r15, r15
    jz .done
    dec r14
    jnz .round
.done:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; Calls were typed INT while parsing; now that every function's return type is
; known, give Result-returning calls their real type (enables `?`).
resolve_call_types:
    push rbx
    push r12
    mov rbx, [expr_count]
    xor r12, r12
.loop:
    cmp r12, rbx
    jae .done
    lea rax, [checked_program_expr_nodes]
    mov rcx, r12
    shl rcx, 5                          ; 32-byte nodes
    add rax, rcx
    cmp qword [rax], EXPR_CALL
    jne .next
    mov rax, [rax+8]                    ; function index
    cmp rax, 0
    jl .next
    cmp rax, 2048
    jge .next
    lea rdx, [function_return_type]
    mov rdx, [rdx + rax*8]
    test rdx, rdx
    jz .next
    lea rax, [expr_type]
    mov qword [rax + r12*8], rdx
.next:
    inc r12
    jmp .loop
.done:
    ; second pass: every `?` must now have a Result operand
    xor r12, r12
.check_loop:
    cmp r12, rbx
    jae .check_done
    lea rax, [checked_program_expr_nodes]
    mov rcx, r12
    shl rcx, 5
    add rax, rcx
    cmp qword [rax], EXPR_TRY
    jne .check_next
    mov rdi, [rax+8]
    call get_expr_type
    cmp rax, TYPE_RESULT
    je .check_next
    mov rdi, ERR_TRY_RESULT
    call parser_fail_code
    jmp .check_done
.check_next:
    inc r12
    jmp .check_loop
.check_done:
    pop r12
    pop rbx
    ret

; A variable assigned from a call inherits the call's (now resolved) type.
resolve_assign_types:
    push rbx
    push r12
    push r13
    mov rbx, [statement_count]
    xor r12, r12
.loop:
    cmp r12, rbx
    jae .done
    mov rdi, r12
    call get_stmt_ptr
    cmp qword [rax], STMT_ASSIGN
    jne .next
    mov r13, [rax+8]                   ; symbol
    mov rdi, [rax+16]                  ; value expression
    push rdi
    call get_expr_ptr                  ; node pointer (stride is an implementation detail)
    mov rcx, [rax]
    pop rdi
    cmp rcx, EXPR_CALL
    jne .next
    call get_expr_type
    test rax, rax
    jz .next
    lea rcx, [symbol_type]
    mov [rcx + r13*8], rax
.next:
    inc r12
    jmp .loop
.done:
    pop r13
    pop r12
    pop rbx
    ret

execute_program:
    lea rax,[ns_marker]
    cmp rdi,rax
    je parser_fail                     ; state programs use the machine-code entry
    push rbx
    call resolve_param_types
    call resolve_call_types
    call resolve_assign_types
    mov rbx, rdi
    call reset_runtime_state
    mov rdi, [rbx+32]
    call execute_statement_chain
    cmp qword [parse_error_flag], 0
    jne .fail
    mov rax, rbx
    pop rbx
    ret
.fail:
    xor rax, rax
    pop rbx
    ret

execute_function_by_index:
    push rbx
    push r12
    push r13
    mov rbx, rdi
    cmp rbx, [function_count]
    jae .error
    mov r12, [function_return_flag]
    mov r13, [function_return_value]
    mov qword [function_return_flag], 0
    mov qword [function_return_value], 0
    mov rdi, [function_body_indices + rbx*8]
    cmp rdi, -1
    je .error
    call execute_statement_chain
    cmp qword [parse_error_flag], 0
    jne .fail
    mov rax, [function_return_value]
    mov [function_return_flag], r12
    mov [function_return_value], r13
    pop r13
    pop r12
    pop rbx
    ret
.error:
    call parser_fail
.fail:
    mov [function_return_flag], r12
    mov [function_return_value], r13
    pop r13
    pop r12
    xor rax, rax
    pop rbx
    ret

parse:
    push rbx
    push r12
    mov r12, rdi
    call init_lexer
    call next_token
    ; Preserve ordinary programs beginning with a variable named "state".
    cmp byte [current_token],TOKEN_IDENT
    jne .core
    lea rdi,[token_text]
    lea rsi,[ns_kw_state]
    call str_eq_literal
    test eax,eax
    jz .core
    call skip_whitespace
    call peek_char
    cmp al,'A'
    jb .core
    cmp al,'Z'
    jbe .state
    cmp al,'a'
    jb .core
    cmp al,'z'
    ja .core
.state:
    call ns_parse
    pop r12
    pop rbx
    ret
.core:
    call parse_program
    mov rbx, rax
    cmp qword [parse_error_flag], 0
    jne .fail
    mov al, [current_token]
    cmp al, TOKEN_EOF
    jne .fail
    call resolve_forward_types
    mov rax, rbx
    pop r12
    pop rbx
    ret
.fail:
    xor rax, rax
    pop r12
    pop rbx
    ret

; Reads 0x.. / 0b.. / 0o.. into token_number (integer, no decimals).
; Lives outside next_token so its labels cannot disturb that scope.
read_radix_number:
    push rbx
    push r12
    call next_char                      ; '0'
    call next_char                      ; base letter
    movzx rax, al
    mov r12, 16
    cmp al, 'x'
    je .have_base
    cmp al, 'X'
    je .have_base
    mov r12, 2
    cmp al, 'b'
    je .have_base
    cmp al, 'B'
    je .have_base
    mov r12, 8
.have_base:
    mov qword [token_number], 0
    mov qword [token_number_decimals], 0
    mov qword [token_is_float], 0
.loop:
    call peek_char
    cmp al, '0'
    jb .done
    cmp al, '9'
    jbe .digit
    cmp al, 'a'
    jb .upper
    cmp al, 'f'
    ja .done
    sub al, 'a'
    add al, 10
    jmp .take
.upper:
    cmp al, 'A'
    jb .done
    cmp al, 'F'
    ja .done
    sub al, 'A'
    add al, 10
    jmp .take
.digit:
    sub al, '0'
.take:
    movzx rbx, al
    cmp rbx, r12
    jae .done
    push rbx
    call next_char
    mov rax, [token_number]
    imul rax, r12
    pop rbx
    add rax, rbx
    mov [token_number], rax
    jmp .loop
.done:
    pop r12
    pop rbx
    ret

%include "compiler/state/native_parser.inc"

%include "compiler/late_types.inc"

%include "compiler/surface.inc"
