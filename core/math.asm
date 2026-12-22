; Math operations for Void Language (x64 Windows)
; Hand-written assembly for maximum performance

BITS 64
DEFAULT REL

; Export functions
global void_add_int64
global void_sub_int64
global void_mul_int64
global void_div_int64
global void_mod_int64
global void_add_float64
global void_sub_float64
global void_mul_float64
global void_div_float64
global void_sqrt_float64
global void_pow_float64

section .text

; int64_t void_add_int64(int64_t a, int64_t b)
; RCX = a, RDX = b
void_add_int64:
    mov rax, rcx
    add rax, rdx
    ret

; int64_t void_sub_int64(int64_t a, int64_t b)
; RCX = a, RDX = b
void_sub_int64:
