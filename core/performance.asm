; Void Language Performance Core (Hand-written x64 Assembly)
; Windows x64 calling convention implementation
; Core operations: speed, arithmetic, function calls, memory, stack

bits 64
default rel

section .text

;===========================================
; SPEED-OPTIMIZED CORE FUNCTIONS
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

; Fast 64-bit floating point addition
; XMM0 = a, XMM1 = b, returns a + b in XMM0
global void_add_float64
void_add_float64:
    addsd xmm0, xmm1
    ret

; Fast 64-bit floating point multiplication
; XMM0 = a, XMM1 = b, returns a * b in XMM0
global void_mul_float64
void_mul_float64:
    mulsd xmm0, xmm1
    ret

;===========================================
; FUNCTION CALL OPTIMIZATIONS
;===========================================

; Fast function call with up to 4 integer arguments
; RCX = function pointer, RDX = arg1, R8 = arg2, R9 = arg3
; Stack contains additional args if any
global void_call_fast
void_call_fast:
    ; Save non-volatile registers
    push rbx
    push rbp
    push rdi
    push rsi
    push r12
    push r13
    push r14
    push r15
    
    ; Setup shadow space (32 bytes)
    sub rsp, 32
    
    ; Call the function
    call rcx
    
    ; Cleanup shadow space
    add rsp, 32
    
    ; Restore non-volatile registers
    pop r15
    pop r14
    pop r13
    pop r12
    pop rsi
    pop rdi
    pop rbp
    pop rbx
    
    ret

; Fast tail call optimization
; RCX = function pointer, RDX = arg1, R8 = arg2, R9 = arg3
global void_tail_call
void_tail_call:
    ; Prepare for tail call
    mov rax, rcx      ; Function to call
    
    ; Move args to correct registers for tail call
    mov rcx, rdx      ; arg1 -> RCX
    mov rdx, r8       ; arg2 -> RDX
    mov r8, r9        ; arg3 -> R8
    ; arg4 would be on stack if present
    
    ; Jump to function (tail call)
    jmp rax

;===========================================
; MEMORY MANAGEMENT
;===========================================

; Fast memory allocation (aligned to 16 bytes)
; RCX = size in bytes, returns pointer in RAX
global void_malloc
void_malloc:
    ; For now, simple wrapper for malloc
    ; In production, this would be a custom allocator
    sub rsp, 32 + 8   ; Shadow space + align
    call malloc
    add rsp, 32 + 8
    ret

; Fast memory free
; RCX = pointer
global void_free
void_free:
    sub rsp, 32 + 8
    call free
    add rsp, 32 + 8
    ret

; Fast memory copy (optimized)
; RCX = dest, RDX = src, R8 = count
global void_memcpy_fast
void_memcpy_fast:
    mov rdi, rcx      ; dest
    mov rsi, rdx      ; src
    mov rcx, r8       ; count
    
    ; Use REP MOVSB for simplicity
    ; In production, use SSE/AVX for large copies
    cld
    rep movsb
    
    mov rax, rdi      ; Return dest
    ret

; Fast memory set (optimized)
; RCX = dest, RDX = value, R8 = count
global void_memset_fast
void_memset_fast:
    mov rdi, rcx      ; dest
    mov al, dl        ; value (byte)
    mov rcx, r8       ; count
    
    ; Use REP STOSB for simplicity
    ; In production, use SSE/AVX for large sets
    cld
    rep stosb
    
    mov rax, rdi      ; Return dest
    ret

;===========================================
; STACK MANAGEMENT
;===========================================

; Get current stack pointer
; Returns stack pointer in RAX
global void_get_stack_ptr
void_get_stack_ptr:
    mov rax, rsp
    add rax, 8        ; Adjust for return address
    ret

; Fast stack allocation
; RCX = size in bytes
global void_stack_alloc
void_stack_alloc:
    sub rsp, rcx
    and rsp, -16      ; Align to 16 bytes
    mov rax, rsp
    ret

; Fast stack free
; RCX = size in bytes
global void_stack_free
void_stack_free:
    add rsp, rcx
    ret

;===========================================
; ATOMIC OPERATIONS
;===========================================

; Atomic increment
; RCX = pointer to 64-bit integer
global void_atomic_inc
void_atomic_inc:
    lock inc qword [rcx]
    mov rax, [rcx]
    ret

; Atomic compare and swap
; RCX = pointer, RDX = expected, R8 = desired
; Returns old value in RAX
global void_atomic_cas
void_atomic_cas:
    mov rax, rdx      ; expected
    lock cmpxchg [rcx], r8
    ret

; Memory barrier
global void_memory_barrier
void_memory_barrier:
    mfence
    ret

;===========================================
; SYSTEM CALL WRAPPERS
;===========================================

; Fast system call (Windows)
; RCX = syscall number, RDX = arg1, R8 = arg2, R9 = arg3
global void_syscall_fast
void_syscall_fast:
    mov r10, rcx      ; syscall number
    mov rax, r10      ; Windows uses RAX for syscall number
    
    ; Setup arguments
    mov rcx, rdx      ; arg1
    mov rdx, r8       ; arg2
    mov r8, r9        ; arg3
    
    ; Make syscall
    syscall
    ret

;===========================================
; PERFORMANCE COUNTERS
;===========================================

; Read time stamp counter
; Returns 64-bit timestamp in RAX
global void_rdtsc
void_rdtsc:
    rdtsc
    shl rdx, 32
    or rax, rdx
    ret

; CPU pause (for spin loops)
global void_cpu_pause
void_cpu_pause:
    pause
    ret

;===========================================
; VECTOR OPERATIONS (SIMD)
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

;===========================================
; UTILITY FUNCTIONS
;===========================================

; Get CPU info
; Returns CPU features in RAX
global void_get_cpu_info
void_get_cpu_info:
    push rbx
    mov rax, 1        ; CPUID function 1
    cpuid
    mov rax, rdx      ; Return feature bits in RDX
    pop rbx
    ret

; Calculate fibonacci (demonstration of fast recursion)
; RCX = n, returns fibonacci(n) in RAX
global void_fibonacci
void_fibonacci:
    cmp rcx, 2
    jl .base_case
    
    ; Recursive case: fib(n) = fib(n-1) + fib(n-2)
    push rcx
    
    ; Calculate fib(n-1)
    dec rcx
    call void_fibonacci
    mov rbx, rax      ; Save result
    
    ; Calculate fib(n-2)
    pop rcx
    sub rcx, 2
    call void_fibonacci
    
    ; Add results
    add rax, rbx
    ret
    
.base_case:
    mov rax, 1        ; fib(0) = fib(1) = 1
    ret

;===========================================
; EXPORTED SYMBOLS FOR EXTERNAL USE
;===========================================

section .data
global void_core_version
void_core_version:
    db "Void Performance Core v1.0 (x64 Assembly)", 0

global void_core_features
void_core_features:
    dq 0x00000001     ; Basic arithmetic
    dq 0x00000002     ; Fast function calls
    dq 0x00000004     ; Memory management
    dq 0x00000008     ; Stack operations
    dq 0x00000010     ; Atomic operations
    dq 0x00000020     ; SIMD operations

; Import external functions (from C runtime)
extern malloc
extern free
extern printf
extern exit

section .note.GNU-stack noalloc noexec nowrite progbits