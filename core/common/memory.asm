; Void Language Common Memory Operations (x64 Assembly)
; Platform-independent memory management for maximum performance

bits 64
default rel

section .text

;===========================================
; MEMORY ALLOCATION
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

; Aligned memory allocation (alignment must be power of 2)
; RCX = size, RDX = alignment, returns pointer in RAX
global void_aligned_alloc
void_aligned_alloc:
    sub rsp, 32 + 8
    call aligned_alloc
    add rsp, 32 + 8
    ret

; Reallocate memory (like realloc)
; RCX = old pointer, RDX = new size, returns pointer in RAX
global void_realloc
void_realloc:
    sub rsp, 32 + 8
    call realloc
    add rsp, 32 + 8
    ret

;===========================================
; MEMORY COPY/OPERATIONS
;===========================================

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

; Memory compare
; RCX = ptr1, RDX = ptr2, R8 = count
; Returns 0 if equal, negative if ptr1 < ptr2, positive if ptr1 > ptr2
global void_memcmp
void_memcmp:
    mov rdi, rcx      ; ptr1
    mov rsi, rdx      ; ptr2
    mov rcx, r8       ; count
    
    cld
    repe cmpsb
    
    ; Set result based on comparison
    xor rax, rax
    je .equal
    mov al, [rdi - 1]
    sub al, [rsi - 1]
    movsx rax, al
    ret
    
.equal:
    xor rax, rax
    ret

; Memory move (handles overlapping regions)
; RCX = dest, RDX = src, R8 = count
global void_memmove
void_memmove:
    mov rdi, rcx      ; dest
    mov rsi, rdx      ; src
    mov rcx, r8       ; count
    
    ; Check for overlap
    cmp rdi, rsi
    jb .forward_copy   ; dest < src, copy forward
    
    ; dest >= src, copy backward
    add rdi, rcx
    add rsi, rcx
    dec rdi
    dec rsi
    std                ; Direction backward
    rep movsb
    cld                ; Clear direction flag
    mov rax, rdi
    inc rax
    ret
    
.forward_copy:
    cld
    rep movsb
    mov rax, rdi
    ret

;===========================================
; MEMORY BARRIERS AND ATOMIC OPERATIONS
;===========================================

; Memory barrier (full fence)
global void_memory_barrier
void_memory_barrier:
    mfence
    ret

; Load memory barrier (load-load, load-store)
global void_load_barrier
void_load_barrier:
    lfence
    ret

; Store memory barrier (store-store, store-load)
global void_store_barrier
void_store_barrier:
    sfence
    ret

; Atomic increment
; RCX = pointer to 64-bit integer
global void_atomic_inc
void_atomic_inc:
    lock inc qword [rcx]
    mov rax, [rcx]
    ret

; Atomic decrement
; RCX = pointer to 64-bit integer
global void_atomic_dec
void_atomic_dec:
    lock dec qword [rcx]
    mov rax, [rcx]
    ret

; Atomic add
; RCX = pointer, RDX = value to add
global void_atomic_add
void_atomic_add:
    lock add [rcx], rdx
    mov rax, [rcx]
    ret

; Atomic subtract
; RCX = pointer, RDX = value to subtract
global void_atomic_sub
void_atomic_sub:
    lock sub [rcx], rdx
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

; Atomic exchange (swap)
; RCX = pointer, RDX = new value
; Returns old value in RAX
global void_atomic_xchg
void_atomic_xchg:
    mov rax, rdx      ; new value
    xchg [rcx], rax   ; atomic exchange
    ret

;===========================================
; MEMORY POOL MANAGEMENT
;===========================================

; Initialize memory pool
; RCX = pool size, RDX = chunk size
; Returns pool handle in RAX
global void_pool_init
void_pool_init:
    ; Allocate memory for pool
    push rcx
    push rdx
    
    ; Calculate total size: pool header + chunks
    mov rax, rcx      ; pool size
    mov r8, rdx       ; chunk size
    
    ; Header size (64 bytes)
    add rax, 64
    
    ; Call malloc
    mov rcx, rax
    sub rsp, 32 + 8
    call malloc
    add rsp, 32 + 8
    
    ; Initialize pool header
    pop rdx
    pop rcx
    
    ; Store pool metadata
    mov [rax], rcx    ; pool size
    mov [rax + 8], rdx ; chunk size
    mov qword [rax + 16], 0 ; free list head
    
    ret

; Allocate from pool
; RCX = pool handle, returns chunk pointer in RAX
global void_pool_alloc
void_pool_alloc:
    ; Check free list
    mov rdx, [rcx + 16] ; free list head
    test rdx, rdx
    jz .alloc_new
    
    ; Remove from free list
    mov rax, [rdx]    ; next free chunk
    mov [rcx + 16], rax
    mov rax, rdx      ; return chunk
    ret
    
.alloc_new:
    ; Allocate new chunk from pool
    ; This would track pool usage
    ; Simplified: just call malloc
    mov rdx, [rcx + 8] ; chunk size
    mov rcx, rdx
    sub rsp, 32 + 8
    call malloc
    add rsp, 32 + 8
    ret

; Free to pool
; RCX = pool handle, RDX = chunk pointer
global void_pool_free
void_pool_free:
    ; Add to free list
    mov rax, [rcx + 16] ; current head
    mov [rdx], rax      ; store old head in chunk
    mov [rcx + 16], rdx ; set new head
    ret

;===========================================
; MEMORY UTILITIES
;===========================================

; Get memory page size
; Returns page size in RAX
global void_get_page_size
void_get_page_size:
    ; Platform-specific
    ; For x64, typically 4096
    mov rax, 4096
    ret

; Align address to next page boundary
; RCX = address, returns aligned address in RAX
global void_align_to_page
void_align_to_page:
    mov rax, rcx
    add rax, 4095
    and rax, -4096     ; Clear low 12 bits
    ret

; Zero memory region
; RCX = pointer, RDX = size
global void_zero_memory
void_zero_memory:
    mov rdi, rcx
    mov rcx, rdx
    xor rax, rax
    cld
    rep stosb
    ret

; Copy memory with alignment check
; RCX = dest, RDX = src, R8 = size, R9 = alignment
global void_aligned_copy
void_aligned_copy:
    ; Check if both addresses are aligned
    test rcx, r9
    jnz .unaligned
    test rdx, r9
    jnz .unaligned
    
    ; Aligned copy
    mov rdi, rcx
    mov rsi, rdx
    mov rcx, r8
    shr rcx, 3         ; Convert to qword count
    rep movsq
    jmp .done
    
.unaligned:
    ; Use byte copy
    mov rdi, rcx
    mov rsi, rdx
    mov rcx, r8
    rep movsb
    
.done:
    mov rax, rdi
    ret

;===========================================
; IMPORT EXTERNAL FUNCTIONS
;===========================================

extern malloc
extern free
extern aligned_alloc
extern realloc

section .note.GNU-stack noalloc noexec nowrite progbits