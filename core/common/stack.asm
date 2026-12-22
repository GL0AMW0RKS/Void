; Void Language Common Stack Operations (x64 Assembly)
; Platform-independent stack management for maximum performance

bits 64
default rel

section .text

;===========================================
; STACK POINTER OPERATIONS
;===========================================

; Get current stack pointer
; Returns stack pointer in RAX
global void_get_stack_ptr
void_get_stack_ptr:
    mov rax, rsp
    add rax, 8        ; Adjust for return address
    ret

; Get frame pointer (RBP)
; Returns frame pointer in RAX
global void_get_frame_ptr
void_get_frame_ptr:
    mov rax, rbp
    ret

; Get instruction pointer (RIP) - current execution address
; Returns instruction pointer in RAX
global void_get_ip
void_get_ip:
    mov rax, [rsp]    ; Return address on stack
    ret

;===========================================
; STACK ALLOCATION/MANIPULATION
;===========================================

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

; Align stack to specified boundary (must be power of 2)
; RCX = alignment
global void_align_stack
void_align_stack:
    mov rax, rsp
    neg rax
    and rax, rcx      ; Calculate adjustment
    sub rsp, rax
    ret

; Restore stack alignment
; RCX = original stack pointer
global void_restore_stack
void_restore_stack:
    mov rsp, rcx
    ret

;===========================================
; STACK FRAME MANAGEMENT
;===========================================

; Create stack frame (push RBP, set RBP = RSP)
; RCX = frame size (optional)
global void_push_frame
void_push_frame:
    push rbp
    mov rbp, rsp
    
    ; Allocate frame space if requested
    test rcx, rcx
    jz .done
    sub rsp, rcx
    
.done:
    ret

; Destroy stack frame (restore RBP)
global void_pop_frame
void_pop_frame:
    mov rsp, rbp
    pop rbp
    ret

; Allocate local variables in current frame
; RCX = total size needed
global void_alloc_locals
void_alloc_locals:
    sub rsp, rcx
    and rsp, -16      ; Align
    ret

; Free local variables
; RCX = size to free
global void_free_locals
void_free_locals:
    add rsp, rcx
    ret

;===========================================
; STACK-BASED ARGUMENT PASSING
;===========================================

; Push arguments onto stack for function call
; RCX = number of arguments, RDX = argument array pointer
global void_push_args
void_push_args:
    test rcx, rcx
    jz .done
    
    ; Calculate end of array
    mov r8, rdx       ; array pointer
    lea r9, [r8 + rcx * 8] ; end pointer
    
.push_loop:
    sub r9, 8         ; Move to previous argument
    push qword [r9]
    loop .push_loop
    
.done:
    ret

; Pop arguments from stack after function call
; RCX = number of arguments to pop
global void_pop_args
void_pop_args:
    lea rsp, [rsp + rcx * 8]
    ret

; Get argument from stack (for varargs functions)
; RCX = argument index (0-based from first stack arg)
; Returns argument value in RAX
global void_get_stack_arg
void_get_stack_arg:
    ; First 4 args are in registers on x64
    ; Stack args start at RSP+32 (shadow space) + 8 (return address)
    lea rax, [rsp + 32 + 8 + rcx * 8]
    mov rax, [rax]
    ret

;===========================================
; STACK TRACING AND DEBUGGING
;===========================================

; Get return address of current function
; Returns return address in RAX
global void_get_return_addr
void_get_return_addr:
    mov rax, [rsp]
    ret

; Get call stack depth (approximate)
; Returns depth in RAX
global void_get_stack_depth
void_get_stack_depth:
    ; Start from current RSP
    mov rax, rsp
    
    ; Find stack base (approximate)
    ; In practice, would use TEB/PEB or pthread info
    ; Simplified: assume 1MB stack
    mov rcx, 0x100000  ; 1MB stack size
    
    ; Calculate depth = (stack_base - current_rsp) / 8
    sub rcx, rax
    shr rcx, 3         ; Divide by 8 (pointer size)
    mov rax, rcx
    ret

; Walk stack frames
; RCX = max frames, RDX = buffer for return addresses
; Returns number of frames filled in RAX
global void_walk_stack
void_walk_stack:
    push rbp
    push rbx
    push r12
    push r13
    
    mov r12, rcx      ; max frames
    mov r13, rdx      ; buffer
    mov rbx, rbp      ; current frame pointer
    xor ecx, ecx      ; frame count
    
.walk_loop:
    test rbx, rbx
    jz .done
    cmp rcx, r12
    jge .done
    
    ; Get return address (RBP+8)
    mov rax, [rbx + 8]
    mov [r13 + rcx * 8], rax
    
    ; Move to previous frame
    mov rbx, [rbx]
    inc rcx
    jmp .walk_loop
    
.done:
    mov rax, rcx
    
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

;===========================================
; STACK SAFETY AND OVERFLOW DETECTION
;===========================================

; Check for stack overflow
; RCX = required size
; Returns 1 if overflow likely, 0 otherwise
global void_check_stack_overflow
void_check_stack_overflow:
    ; Get current stack pointer
    mov rax, rsp
    
    ; Check against stack limit (simplified)
    ; In practice, would compare with stack base - guard page
    mov rdx, 0x1000   ; Assume 4KB guard page
    
    sub rax, rcx      ; New stack pointer after allocation
    cmp rax, rdx
    jb .overflow
    
    ; No overflow
    xor rax, rax
    ret
    
.overflow:
    mov rax, 1
    ret

; Set stack guard (for overflow detection)
; RCX = guard address
global void_set_stack_guard
void_set_stack_guard:
    ; Platform-specific
    ; Windows: set in TEB
    ; Linux: use pthread_attr_setguardsize
    ; For now, no-op
    ret

; Get stack limit (minimum allowed stack pointer)
; Returns limit in RAX
global void_get_stack_limit
void_get_stack_limit:
    ; Platform-specific
    ; Simplified: assume 4KB guard page
    mov rax, 0x1000
    ret

;===========================================
; COROUTINE/FIBER STACK MANAGEMENT
;===========================================

; Create new stack for coroutine
; RCX = stack size, RDX = entry function
; Returns stack pointer in RAX
global void_create_stack
void_create_stack:
    ; Allocate stack memory
    push rdx          ; Save entry function
    
    ; Allocate stack + guard page
    add rcx, 0x1000   ; Add guard page
    sub rsp, 32 + 8
    call malloc
    add rsp, 32 + 8
    
    ; Set up stack for coroutine
    ; Stack grows downward, so start at top
    add rax, 0x1000   ; Skip guard page
    mov rdx, rax      ; Stack base
    
    ; Allocate space for initial frame
    sub rdx, 32       ; Shadow space
    sub rdx, 8        ; Return address slot
    
    ; Set return address to entry function
    pop rcx           ; Entry function
    mov [rdx + 32], rcx
    
    ; Return stack pointer
    mov rax, rdx
    ret

; Switch to different stack
; RCX = new stack pointer
global void_switch_stack
void_switch_stack:
    ; Save current context
    push rbp
    push rbx
    push r12
    push r13
    push r14
    push r15
    
    ; Switch stack
    mov rdx, rsp      ; Save old stack pointer
    mov rsp, rcx      ; Set new stack pointer
    
    ; Return old stack pointer in RAX
    mov rax, rdx
    ret

; Restore previous stack
; RCX = saved context (stack pointer)
global void_restore_stack_context
void_restore_stack_context:
    mov rsp, rcx
    
    ; Restore registers
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    
    ret

;===========================================
; STACK UTILITIES
;===========================================

; Calculate stack usage (approximate)
; Returns used stack size in bytes in RAX
global void_calc_stack_usage
void_calc_stack_usage:
    ; Get current stack pointer
    mov rax, rsp
    
    ; Get thread stack base (platform-specific)
    ; Simplified: assume 1MB stack
    mov rcx, 0x100000  ; 1MB stack size
    
    ; Usage = stack_base - current_rsp
    sub rcx, rax
    mov rax, rcx
    ret

; Ensure stack alignment for SIMD operations
; Aligns stack to 32 bytes for AVX
global void_align_stack_simd
void_align_stack_simd:
    and rsp, -32
    ret

; Ensure stack alignment for vector operations
; Aligns stack to 64 bytes for AVX-512
global void_align_stack_vector
void_align_stack_vector:
    and rsp, -64
    ret

;===========================================
; IMPORT EXTERNAL FUNCTIONS
;===========================================

extern malloc
extern free

section .note.GNU-stack noalloc noexec nowrite progbits