// Native Unix leaf operations. No libc, errno TLS, or dynamic allocation hooks.
#ifdef __APPLE__
#define SYM(n) _##n
#define MAP_FLAGS 0x1002
#define WRITE_FLAGS 0x601
#define MAP_NR 197
#define UNMAP_NR 73
#define READ_NR 3
#define WRITE_NR 4
#define CLOSE_NR 6
#else
#define SYM(n) n
#define MAP_FLAGS 0x22
#define WRITE_FLAGS 577
#ifdef __aarch64__
#define MAP_NR 222
#define UNMAP_NR 215
#define READ_NR 63
#define WRITE_NR 64
#define CLOSE_NR 57
#else
#define MAP_NR 9
#define UNMAP_NR 11
#define READ_NR 0
#define WRITE_NR 1
#define CLOSE_NR 3
#endif
#endif
.text
.macro entry name
.p2align 2
.globl \name
\name:
.endm
#ifdef __aarch64__
.macro invoke nr
#ifdef __APPLE__
    mov x16, #\nr
    svc #0x80
    b.cc 1f
    neg x0,x0
1:
#else
    mov x8,#\nr
    svc #0
#endif
    ret
.endm
entry SYM(vos_map)
    mov x1,x0
    mov x0,#0
    mov x2,#3
    mov x3,#MAP_FLAGS
    mov x4,#-1
    mov x5,#0
    invoke MAP_NR
entry SYM(vos_unmap)
    invoke UNMAP_NR
entry SYM(vos_open)
    mov x2,#420
    cmp x1,#0
    mov x1,#WRITE_FLAGS
    csel x1,x1,xzr,ne
#ifdef __APPLE__
    invoke 5
#else
    mov x3,x2
    mov x2,x1
    mov x1,x0
    mov x0,#-100
    invoke 56
#endif
entry SYM(vos_get)
    ldrb w0,[x0]
    ret
entry SYM(vos_put)
    strb w1,[x0]
    ret
entry SYM(vos_word)
    ldr x0,[x0]
    ret
entry SYM(vos_store)
    str x1,[x0]
    ret
entry SYM(vos_fail)
    brk #1
entry SYM(vos_is_darwin)
#ifdef __APPLE__
    mov x0,#1
#else
    mov x0,#0
#endif
    ret
entry SYM(vos_ffi_call0)
    br x0
entry SYM(vos_ffi_call1)
entry SYM(vos_ffi_call1_s)
entry SYM(vos_ffi_call1_ret_s)
    mov x9,x0
    mov x0,x1
    br x9
entry SYM(vos_ffi_call2)
entry SYM(vos_ffi_call2_ss)
    mov x9,x0
    mov x0,x1
    mov x1,x2
    br x9
entry SYM(vos_ffi_call3)
    mov x9,x0
    mov x0,x1
    mov x1,x2
    mov x2,x3
    br x9
entry SYM(vos_ffi_call4)
    mov x9,x0
    mov x0,x1
    mov x1,x2
    mov x2,x3
    mov x3,x4
    br x9
entry SYM(voidrt_float)
    fmov x0,d0
    b SYM(vrt_decimal)
#ifdef VOID_THREADS
entry SYM(vos_root)
#else
entry SYM(vos_ctl)
#endif
#ifdef __APPLE__
    adrp x0,vos_mem_ctl@PAGE
    add x0,x0,vos_mem_ctl@PAGEOFF
#else
    adrp x0,vos_mem_ctl
    add x0,x0,:lo12:vos_mem_ctl
#endif
    ret
#else
.intel_syntax noprefix
.macro invoke nr
#ifdef __APPLE__
    mov eax, 0x2000000 + \nr
    syscall
    jnc 1f
    neg rax
1:
#else
    mov eax, \nr
    syscall
#endif
    ret
.endm
entry SYM(vos_map)
    mov rsi,rdi
    xor edi,edi
    mov edx,3
    mov r10d,MAP_FLAGS
    mov r8,-1
    xor r9d,r9d
    invoke MAP_NR
entry SYM(vos_unmap)
    invoke UNMAP_NR
entry SYM(vos_open)
    mov edx,420
    test rsi,rsi
    jz 1f
    mov esi,WRITE_FLAGS
1:
#ifdef __APPLE__
    invoke 5
#else
    invoke 2
#endif
entry SYM(vos_get)
    movzx eax,byte ptr [rdi]
    ret
entry SYM(vos_put)
    mov [rdi],sil
    ret
entry SYM(vos_word)
    mov rax,[rdi]
    ret
entry SYM(vos_store)
    mov [rdi],rsi
    ret
entry SYM(vos_fail)
    ud2
entry SYM(vos_is_darwin)
#ifdef __APPLE__
    mov eax,1
#else
    xor eax,eax
#endif
    ret
entry SYM(vos_ffi_call0)
    jmp rdi
entry SYM(vos_ffi_call1)
entry SYM(vos_ffi_call1_s)
entry SYM(vos_ffi_call1_ret_s)
    mov rax,rdi
    mov rdi,rsi
    jmp rax
entry SYM(vos_ffi_call2)
entry SYM(vos_ffi_call2_ss)
    mov rax,rdi
    mov rdi,rsi
    mov rsi,rdx
    jmp rax
entry SYM(vos_ffi_call3)
    mov rax,rdi
    mov rdi,rsi
    mov rsi,rdx
    mov rdx,rcx
    jmp rax
entry SYM(vos_ffi_call4)
    mov rax,rdi
    mov rdi,rsi
    mov rsi,rdx
    mov rdx,rcx
    mov rcx,r8
    jmp rax
entry SYM(voidrt_float)
    movq rdi,xmm0
    jmp SYM(vrt_decimal)
#ifdef VOID_THREADS
entry SYM(vos_root)
#else
entry SYM(vos_ctl)
#endif
    lea rax,[rip+vos_mem_ctl]
    ret
#endif
entry SYM(vos_read)
    invoke READ_NR
entry SYM(vos_write)
    invoke WRITE_NR
entry SYM(vos_close)
    invoke CLOSE_NR
#ifdef VOID_THREADS
#include "threads.inc"
#endif
.bss
.p2align 4
vos_mem_ctl:
    .space 256
#ifndef __APPLE__
.section .note.GNU-stack,"",%progbits
#endif
