; Parse a quoted sequence of literal segments and ${expression} holes.
; At entry token_text contains the first segment and source_ptr points at
; the expression. The closing brace has already been consumed by next_token
; when parse_expression returns. Resume the string scanner, not the lexer.
parse_interpolation:
    push rbx
    push r12
    mov rbx,-1
.segment:
    lea rdi,[token_text]
    call alloc_string_literal
    cmp qword [parse_error_flag],0
    jne .done
    mov rdi,rax
    call create_string_expr
    cmp qword [parse_error_flag],0
    jne .done
    cmp rbx,-1
    je .first
    mov rdx,rax
    mov rsi,rbx
    mov edi,OP_ADD
    call create_binary_expr
    cmp qword [parse_error_flag],0
    jne .done
.first:
    mov rbx,rax
    cmp byte [current_token],TOKEN_INTERPOLATE
    jne .finish
    call next_token
    call parse_expression
    cmp qword [parse_error_flag],0
    jne .done
    cmp byte [current_token],TOKEN_RBRACE
    jne .bad
    mov r12,rax
    mov rdi,rax
    call get_expr_type
    cmp rax,TYPE_STRING
    je .append
    cmp rax,TYPE_INT
    jne .bad
    mov rdi,r12
    mov esi,EXPR_INT_TO_STR
    mov edx,TYPE_STRING
    call create_unary_call_expr
    mov r12,rax
.append:
    mov rdx,r12
    mov rsi,rbx
    mov edi,OP_ADD
    call create_binary_expr
    cmp qword [parse_error_flag],0
    jne .done
    mov rbx,rax
    mov byte [current_token],TOKEN_STRING
    lea rdi,[token_text]
    call read_string.read_loop
    cmp qword [parse_error_flag],0
    je .segment
    jmp .done
.finish:
    call next_token
    mov rdi,rbx
    call maybe_index
    jmp .done
.bad:
    call parser_fail
.done:
    pop r12
    pop rbx
    ret

; One index evaluation for a[i] op= rhs. A hidden symbol holds i before
; both the read and write. A synthetic conditional keeps the two statements
; together when the caller links the next source statement.
compound_index:
    push rbx
    push r12
    push r13
    push r14
    push r15
    mov rbx,rdi
    mov r12,rsi
    mov r13,rdx
    mov r14,rcx
    mov byte [loop_synthetic_name],'$'
    mov rdi,[statement_count]
    lea rsi,[runtime_number_buffer]
    call int_to_str
    lea rdi,[loop_synthetic_name+1]
    mov rsi,rax
    call strcpy
    lea rdi,[loop_synthetic_name]
    call declare_symbol
    cmp qword [parse_error_flag],0
    jne .done
    mov r15,rax
    mov rdi,r15
    mov rsi,r12
    call create_assign_statement
    cmp qword [parse_error_flag],0
    jne .done
    mov r12,rax
    mov rdi,r15
    call create_variable_expr
    mov r15,rax
    mov rdi,rbx
    mov rsi,rax
    call create_index_expr
    cmp qword [parse_error_flag],0
    jne .done
    mov rdi,r14
    mov rsi,rax
    mov rdx,r13
    call create_binary_expr
    cmp qword [parse_error_flag],0
    jne .done
    mov rdi,rbx
    mov rsi,r15
    mov rdx,rax
    call create_index_assign_statement
    cmp qword [parse_error_flag],0
    jne .done
    mov rdi,r12
    mov rsi,rax
    call link_statements
    mov qword [token_number_decimals],0
    mov edi,1
    call create_number_expr
    mov rdi,rax
    mov rsi,r12
    mov rdx,-1
    call create_if_statement
.done:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; Statically known array length + 1, zero for dynamically sized values.
; Copies preserve lengths. No expression is evaluated by this analysis.
array_extent:
    call get_expr_ptr
    cmp qword [rax],EXPR_ARRAY
    je .literal
    cmp qword [rax],EXPR_VARIABLE
    je .variable
    cmp qword [rax],EXPR_COPY
    jne .unknown
    mov rdi,[rax+8]
    jmp array_extent
.literal:
    mov rax,[rax+16]
    inc rax
    ret
.variable:
    mov rax,[rax+8]
    mov rax,[symbol_extent+rax*8]
    ret
.unknown:
    xor eax,eax
    ret
