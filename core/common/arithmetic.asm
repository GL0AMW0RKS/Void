; Void Language Common Arithmetic Operations (x64 Assembly)
; Platform-independent arithmetic functions for maximum performance

bits 64
default rel

section .text

;===========================================
; INTEGER ARITHMETIC
;===========================================

; Fast 64-bit integer addition
; RCX = a, RDX = b, returns a + b in RAX
global void_add_int64
void_add_int64:
    mov rax, rcx
    add rax, rdx
    ret

; Fast 64-bit integer subtraction
; RCX = a, RDX = b, returns a - b in RAX
global void_sub_int64
void_sub_int64:
    mov rax, rcx
    sub rax, rdx
    ret

; Fast 64-bit integer multiplication
; RCX = a, RDX = b, returns a * b in RAX
global void_mul_int64
void_mul_int64:
    mov rax, rcx
    imul rax, rdx
    ret

; Fast 64-bit integer division
; RCX = a, RDX = b, returns a / b in RAX
global void_div_int64
void_div_int64:
    mov rax, rcx
    xor rdx, rdx      ; Clear RDX for division
    idiv rdx          ; Divide RDX:RAX by RDX
    ret

; Fast 64-bit integer modulo
; RCX = a, RDX = b, returns a % b in RAX
global void_mod_int64
void_mod_int64:
    mov rax, rcx
    xor rdx, rdx      ; Clear RDX for division
    idiv rdx          ; Divide RDX:RAX by RDX
    mov rax, rdx      ; Remainder in RDX
    ret

;===========================================
; FLOATING POINT ARITHMETIC
;===========================================

; Fast 64-bit floating point addition
; XMM0 = a, XMM1 = b, returns a + b in XMM0
global void_add_float64
void_add_float64:
    addsd xmm0, xmm1
    ret

; Fast 64-bit floating point subtraction
; XMM0 = a, XMM1 = b, returns a - b in XMM0
global void_sub_float64
void_sub_float64:
    subsd xmm0, xmm1
    ret

; Fast 64-bit floating point multiplication
; XMM0 = a, XMM1 = b, returns a * b in XMM0
global void_mul_float64
void_mul_float64:
    mulsd xmm0, xmm1
    ret

; Fast 64-bit floating point division
; XMM0 = a, XMM1 = b, returns a / b in XMM0
global void_div_float64
void_div_float64:
    divsd xmm0, xmm1
    ret

; Square root (double precision)
; XMM0 = value, returns sqrt(value) in XMM0
global void_sqrt_float64
void_sqrt_float64:
    sqrtsd xmm0, xmm0
    ret

; Power (double precision): a^b
; XMM0 = a, XMM1 = b, returns a^b in XMM0
global void_pow_float64
void_pow_float64:
    ; This would use libc pow function in practice
    ; For now, placeholder using multiplication
    ; In production, call pow() from math library
    sub rsp, 32 + 8
    call pow
    add rsp, 32 + 8
    ret

;===========================================
; BITWISE OPERATIONS
;===========================================

; Bitwise AND
; RCX = a, RDX = b, returns a & b in RAX
global void_bit_and
void_bit_and:
    mov rax, rcx
    and rax, rdx
    ret

; Bitwise OR
; RCX = a, RDX = b, returns a | b in RAX
global void_bit_or
void_bit_or:
    mov rax, rcx
    or rax, rdx
    ret

; Bitwise XOR
; RCX = a, RDX = b, returns a ^ b in RAX
global void_bit_xor
void_bit_xor:
    mov rax, rcx
    xor rax, rdx
    ret

; Bitwise NOT
; RCX = a, returns ~a in RAX
global void_bit_not
void_bit_not:
    mov rax, rcx
    not rax
    ret

; Left shift
; RCX = value, RDX = shift count, returns value << count in RAX
global void_bit_shl
void_bit_shl:
    mov rax, rcx
    mov rcx, rdx
    shl rax, cl
    ret

; Right shift (arithmetic)
; RCX = value, RDX = shift count, returns value >> count in RAX
global void_bit_shr
void_bit_shr:
    mov rax, rcx
    mov rcx, rdx
    sar rax, cl
    ret

;===========================================
; COMPARISON OPERATIONS
;===========================================

; Compare integers: a == b
; RCX = a, RDX = b, returns 1 if equal, 0 otherwise
global void_cmp_eq
void_cmp_eq:
    xor rax, rax
    cmp rcx, rdx
    sete al
    ret

; Compare integers: a != b
; RCX = a, RDX = b, returns 1 if not equal, 0 otherwise
global void_cmp_ne
void_cmp_ne:
    xor rax, rax
    cmp rcx, rdx
    setne al
    ret

; Compare integers: a < b
; RCX = a, RDX = b, returns 1 if less, 0 otherwise
global void_cmp_lt
void_cmp_lt:
    xor rax, rax
    cmp rcx, rdx
    setl al
    ret

; Compare integers: a <= b
; RCX = a, RDX = b, returns 1 if less or equal, 0 otherwise
global void_cmp_le
void_cmp_le:
    xor rax, rax
    cmp rcx, rdx
    setle al
    ret

; Compare integers: a > b
; RCX = a, RDX = b, returns 1 if greater, 0 otherwise
global void_cmp_gt
void_cmp_gt:
    xor rax, rax
    cmp rcx, rdx
    setg al
    ret

; Compare integers: a >= b
; RCX = a, RDX = b, returns 1 if greater or equal, 0 otherwise
global void_cmp_ge
void_cmp_ge:
    xor rax, rax
    cmp rcx, rdx
    setge al
    ret

;===========================================
; MATH UTILITIES
;===========================================

; Absolute value (integer)
; RCX = value, returns abs(value) in RAX
global void_abs_int64
void_abs_int64:
    mov rax, rcx
    neg rax
    cmovl rax, rcx    ; If negative, use original
    ret

; Maximum of two integers
; RCX = a, RDX = b, returns max(a, b) in RAX
global void_max_int64
void_max_int64:
    mov rax, rcx
    cmp rax, rdx
    cmovl rax, rdx    ; If a < b, use b
    ret

; Minimum of two integers
; RCX = a, RDX = b, returns min(a, b) in RAX
global void_min_int64
void_min_int64:
    mov rax, rcx
    cmp rax, rdx
    cmovg rax, rdx    ; If a > b, use b
    ret

;===========================================
; VECTORIZED OPERATIONS (SIMD)
;===========================================

; Vector add (4x double precision)
; XMM0 = a[0], XMM1 = a[1], XMM2 = a[2], XMM3 = a[3]
; XMM4 = b[0], XMM5 = b[1], XMM6 = b[2], XMM7 = b[3]
; Returns in XMM0-XMM3
global void_vec4_add
void_vec4_add:
    addsd xmm0, xmm4
    addsd xmm1, xmm5
    addsd xmm2, xmm6
    addsd xmm3, xmm7
    ret

; Vector multiply (4x double precision)
global void_vec4_mul
void_vec4_mul:
    mulsd xmm0, xmm4
    mulsd xmm1, xmm5
    mulsd xmm2, xmm6
    mulsd xmm3, xmm7
    ret

; Vector dot product (4x double precision)
; Returns dot product in XMM0
global void_vec4_dot
void_vec4_dot:
    mulsd xmm0, xmm4
    mulsd xmm1, xmm5
    mulsd xmm2, xmm6
    mulsd xmm3, xmm7
    
    addsd xmm0, xmm1
    addsd xmm0, xmm2
    addsd xmm0, xmm3
    ret

;===========================================
; TRIGONOMETRIC FUNCTIONS
;===========================================

; Sine (double precision)
; XMM0 = angle in radians, returns sin(angle) in XMM0
global void_sin
void_sin:
    sub rsp, 32 + 8
    call sin
    add rsp, 32 + 8
    ret

; Cosine (double precision)
; XMM0 = angle in radians, returns cos(angle) in XMM0
global void_cos
void_cos:
    sub rsp, 32 + 8
    call cos
    add rsp, 32 + 8
    ret

; Tangent (double precision)
; XMM0 = angle in radians, returns tan(angle) in XMM0
global void_tan
void_tan:
    sub rsp, 32 + 8
    call tan
    add rsp, 32 + 8
    ret

;===========================================
; LOGARITHMIC FUNCTIONS
;===========================================

; Natural logarithm (double precision)
; XMM0 = value, returns ln(value) in XMM0
global void_log
void_log:
    sub rsp, 32 + 8
    call log
    add rsp, 32 + 8
    ret

; Base 10 logarithm (double precision)
; XMM0 = value, returns log10(value) in XMM0
global void_log10
void_log10:
    sub rsp, 32 + 8
    call log10
    add rsp, 32 + 8
    ret

; Exponential function (double precision)
; XMM0 = value, returns exp(value) in XMM0
global void_exp
void_exp:
    sub rsp, 32 + 8
    call exp
    add rsp, 32 + 8
    ret

;===========================================
; RANDOM NUMBER GENERATION
;===========================================

; Generate random 64-bit integer
; Returns random value in RAX
global void_rand_int64
void_rand_int64:
    rdrand rax
    jnc void_rand_int64  ; Retry if carry flag not set
    ret

; Generate random double in [0, 1)
; Returns random value in XMM0
global void_rand_float64
void_rand_float64:
    call void_rand_int64
    mov rcx, rax
    and rcx, 0x7FFFFFFFFFFFFFFF  ; Clear sign bit
    mov rax, 0x3FF0000000000000  ; Exponent for [1, 2)
    or rax, rcx                  ; Combine with random mantissa
    movq xmm0, rax
    subsd xmm0, [.one]           ; Subtract 1.0 to get [0, 1)
    ret

;===========================================
; DATA SECTION
;===========================================

section .data
.one: dq 1.0

; Import math library functions
extern pow
extern sin
extern cos
extern tan
extern log
extern log10
extern exp

section .note.GNU-stack noalloc noexec nowrite progbits