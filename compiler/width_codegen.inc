; Keep the register / local slot ABI at 64 bits. Narrow values are
; canonical sign- or zero-extended words after every conversion.
section .text
w_i8:  movsx rax,al
w_i16: movsx rax,ax
w_i32: movsxd rax,eax
w_u8:  movzx eax,al
w_u16: movzx eax,ax
w_u32: mov eax,eax
w_end:
u_div: xchg rax,rcx
       xor edx,edx
       div rcx
u_rem: mov rax,rdx
u_shr: xchg rax,rcx
       shr rax,cl
u_lt:  cmp rcx,rax
       setb al
       movzx eax,al
u_le:  cmp rcx,rax
       setbe al
       movzx eax,al
u_gt:  cmp rcx,rax
       seta al
       movzx eax,al
u_ge:  cmp rcx,rax
       setae al
       movzx eax,al
u_end:

%macro width_case 3
    cmp eax,%1
    jne %%next
    surface_fragment %2,%3
    ret
%%next:
%endmacro
emit_width:
    width_case 20,w_i8,w_i16
    width_case 21,w_i16,w_i32
    width_case 22,w_i32,w_u8
    width_case 27,w_u8,w_u16
    width_case 23,w_u8,w_u16
    width_case 24,w_u16,w_u32
    width_case 25,w_u32,w_end
    ret
emit_unsigned:
    width_case OP_DIV,u_div,u_rem
    width_case OP_MOD,u_div,u_shr
    width_case OP_SHR,u_shr,u_lt
    width_case OP_LT,u_lt,u_le
    width_case OP_LE,u_le,u_gt
    width_case OP_GT,u_gt,u_ge
    width_case OP_GE,u_ge,u_end
    ret
%unmacro width_case 3

; Preserve the raw Result payload for pattern bindings. err_code maps
; success to zero and an error carrying zero to the reserved sentinel -1.
result_status:
    shr rax,1
    jnc .success
    test rax,rax
    jnz .end
    dec rax
    jmp .end
.success:
    xor eax,eax
.end:
result_status_end:
char_write:
    push rax
    mov rcx,rsp
    mov edx,1
char_args_end:
