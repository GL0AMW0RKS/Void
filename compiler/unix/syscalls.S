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
entry SYM(vos_pause)
    yield
    ret
entry SYM(vos_apply)
    mov x10,x0
    mov x0,x1
    ldr x11,[x10,#16]
    ldr x11,[x11]
    br x11
entry SYM(vos_fn_ptr)
    ldr x0,[x0,#16]
    ldr x0,[x0]
    ret
entry SYM(vos_coro_swap)
    stp x19,x20,[x0,#0]
    stp x21,x22,[x0,#16]
    stp x23,x24,[x0,#32]
    stp x25,x26,[x0,#48]
    stp x27,x28,[x0,#64]
    stp x29,x30,[x0,#80]
    mov x9,sp
    str x9,[x0,#96]
    stp d8,d9,[x0,#112]
    stp d10,d11,[x0,#128]
    stp d12,d13,[x0,#144]
    stp d14,d15,[x0,#160]
    ldp x19,x20,[x1,#0]
    ldp x21,x22,[x1,#16]
    ldp x23,x24,[x1,#32]
    ldp x25,x26,[x1,#48]
    ldp x27,x28,[x1,#64]
    ldp x29,x30,[x1,#80]
    ldr x9,[x1,#96]
    mov sp,x9
    ldp d8,d9,[x1,#112]
    ldp d10,d11,[x1,#128]
    ldp d12,d13,[x1,#144]
    ldp d14,d15,[x1,#160]
    ret
vos_coro_trampoline_a64:
    mov x0,x20
    blr x19
    brk #1
entry SYM(vos_coro_init)
    and x1,x1,#-16
    stp x2,x3,[x0,#0]
    mov x9,#0
    adr x10,vos_coro_trampoline_a64
    stp x9,x10,[x0,#80]
    str x1,[x0,#96]
    mov x0,#0
    ret
entry SYM(vos_nonblock)
    mov x9,x0
    mov x1,#3
    mov x2,#0
#ifdef __APPLE__
    mov x16,#92
    svc #0x80
    b.cs 1f
    orr x2,x0,#4
    mov x0,x9
    mov x1,#4
    mov x16,#92
    svc #0x80
    b.cc 2f
1:  neg x0,x0
2:  ret
#else
    mov x8,#25
    svc #0
    cmp x0,#0
    b.lt 2f
    orr x2,x0,#2048
    mov x0,x9
    mov x1,#4
    mov x8,#25
    svc #0
2:  ret
#endif
entry SYM(vos_accept_nb)
    mov x1,#0
    mov x2,#0
#ifdef __APPLE__
    invoke 30
#else
    invoke 202
#endif
entry SYM(vos_connect_nb)
#ifdef __APPLE__
    invoke 98
#else
    invoke 203
#endif
entry SYM(vos_poll_new)
#ifdef __APPLE__
    invoke 362
#else
    mov x0,#0
    invoke 20
#endif
entry SYM(vos_kevent)
#ifdef __APPLE__
    invoke 363
#else
    mov x0,#-1
    ret
#endif
entry SYM(vos_epoll_ctl)
#ifdef __APPLE__
    mov x0,#-1
    ret
#else
    invoke 21
#endif
entry SYM(vos_epoll_wait)
#ifdef __APPLE__
    mov x0,#-1
    ret
#else
    mov x4,#0
    mov x5,#8
    invoke 22
#endif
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
// General 1-bit packed vector strided fill:
// x0=data_ptr, x1=start_idx, x2=end_idx_incl, x3=stride (>0), x4=val (0/1) -> x0=final_idx
entry SYM(voidrt_strided_fill_u1)
    cmp x1,x2
    b.gt .Lfu1_done_ret
    cbz x4,.Lfu1_clear
    cmp x3,#64
    b.lo .Lfu1_small
    mov x5,#1
    add x6,x3,x3
    add x7,x6,x3
    cmp x2,x7
    b.lt .Lfu1_large_tail
    sub x8,x2,x7
    stp x19,x20,[sp,#-16]!
.Lfu1_large4:
    cmp x1,x8
    b.gt .Lfu1_large4_end
    add x9,x1,x3
    add x10,x1,x6
    add x11,x1,x7
    lsr x12,x1,#6
    lsr x13,x9,#6
    lsr x14,x10,#6
    lsr x15,x11,#6
    ldr x16,[x0,x12,lsl #3]
    ldr x17,[x0,x13,lsl #3]
    ldr x19,[x0,x14,lsl #3]
    ldr x20,[x0,x15,lsl #3]
    lsl x4,x5,x1
    orr x16,x16,x4
    str x16,[x0,x12,lsl #3]
    lsl x4,x5,x9
    orr x17,x17,x4
    str x17,[x0,x13,lsl #3]
    lsl x4,x5,x10
    orr x19,x19,x4
    str x19,[x0,x14,lsl #3]
    lsl x4,x5,x11
    orr x20,x20,x4
    str x20,[x0,x15,lsl #3]
    add x1,x1,x3,lsl #2
    b .Lfu1_large4
.Lfu1_large4_end:
    ldp x19,x20,[sp],#16
.Lfu1_large_tail:
    cmp x1,x2
    b.gt .Lfu1_done_ret
    lsr x12,x1,#6
    ldr x16,[x0,x12,lsl #3]
    lsl x4,x5,x1
    orr x16,x16,x4
    str x16,[x0,x12,lsl #3]
    add x1,x1,x3
    b .Lfu1_large_tail
.Lfu1_done_ret:
    mov x0,x1
    ret
.Lfu1_clear:
    mov x5,#1
.Lfu1_clr_loop:
    lsr x6,x1,#6
    ldr x7,[x0,x6,lsl #3]
    lsl x8,x5,x1
    bic x7,x7,x8
    str x7,[x0,x6,lsl #3]
    add x1,x1,x3
    cmp x1,x2
    b.le .Lfu1_clr_loop
    mov x0,x1
    ret
.Lfu1_small:
    sub x5,x2,x1
    udiv x6,x5,x3
    add x6,x6,#1
    madd x17,x6,x3,x1
    lsr x5,x1,#6
    lsr x6,x2,#6
    and x7,x1,#63
    mov x8,#0
    mov x9,#1
    cmp x5,x6
    b.ne .Lfu1_w0_full
    and x10,x2,#63
    add x10,x10,#1
    b .Lfu1_w0_loop
.Lfu1_w0_full:
    mov x10,#64
.Lfu1_w0_loop:
    cmp x7,x10
    b.ge .Lfu1_w0_done
    lsl x11,x9,x7
    orr x8,x8,x11
    add x7,x7,x3
    b .Lfu1_w0_loop
.Lfu1_w0_done:
    ldr x11,[x0,x5,lsl #3]
    orr x11,x11,x8
    str x11,[x0,x5,lsl #3]
    add x5,x5,#1
    cmp x5,x6
    b.gt .Lfu1_ret_x17
    sub x7,x7,#64
    cmp x3,#2
    b.ne .Lfu1_small_gen
    // Ultra-fast stride=2: 512 bits/iter NEON orr.16b!
    movz x8,#0x5555
    movk x8,#0x5555,lsl #16
    movk x8,#0x5555,lsl #32
    movk x8,#0x5555,lsl #48
    cbz x7,.Lfu1_s2_even
    lsl x8,x8,#1
.Lfu1_s2_even:
    dup v0.2d,x8
    add x12,x0,x5,lsl #3
    sub x10,x6,x5
.Lfu1_s2_vec:
    cmp x10,#8
    b.lo .Lfu1_s2_word
    ldp q1,q2,[x12]
    ldp q3,q4,[x12,#32]
    orr v1.16b,v1.16b,v0.16b
    orr v2.16b,v2.16b,v0.16b
    orr v3.16b,v3.16b,v0.16b
    orr v4.16b,v4.16b,v0.16b
    stp q1,q2,[x12]
    stp q3,q4,[x12,#32]
    add x12,x12,#64
    sub x10,x10,#8
    b .Lfu1_s2_vec
.Lfu1_s2_word:
    cbz x10,.Lfu1_s2_last
    ldr x11,[x12]
    orr x11,x11,x8
    str x11,[x12],#8
    sub x10,x10,#1
    b .Lfu1_s2_word
.Lfu1_s2_last:
    and x10,x2,#63
    mov x11,#63
    sub x11,x11,x10
    mov x14,#-1
    lsr x14,x14,x11
    and x8,x8,x14
    ldr x11,[x12]
    orr x11,x11,x8
    str x11,[x12]
    mov x0,x17
    ret
.Lfu1_small_gen:
    sub sp,sp,#512
    mov x10,#0
.Lfu1_mk_tbl:
    mov x8,#0
.Lfu1_mk_word:
    cmp x7,#64
    b.ge .Lfu1_mk_store
    lsl x11,x9,x7
    orr x8,x8,x11
    add x7,x7,x3
    b .Lfu1_mk_word
.Lfu1_mk_store:
    str x8,[sp,x10,lsl #3]
    sub x7,x7,#64
    add x10,x10,#1
    cmp x10,x3
    b.lt .Lfu1_mk_tbl
    mov x10,#0
    add x12,x0,x5,lsl #3
    add x13,x0,x6,lsl #3
.Lfu1_stamp:
    cmp x12,x13
    b.ge .Lfu1_stamp_last
    ldr x8,[sp,x10,lsl #3]
    ldr x11,[x12]
    orr x11,x11,x8
    str x11,[x12],#8
    add x10,x10,#1
    cmp x10,x3
    csel x10,xzr,x10,eq
    b .Lfu1_stamp
.Lfu1_stamp_last:
    ldr x8,[sp,x10,lsl #3]
    and x10,x2,#63
    mov x11,#63
    sub x11,x11,x10
    mov x14,#-1
    lsr x14,x14,x11
    and x8,x8,x14
    ldr x11,[x13]
    orr x11,x11,x8
    str x11,[x13]
    add sp,sp,#512
.Lfu1_ret_x17:
    mov x0,x17
    ret

// General 1-bit packed vector equality count (512 bits/iter NEON cnt.16b):
// x0=data_ptr, x1=start_idx, x2=count, x3=target, x4=isne -> x0=matched
entry SYM(voidrt_count_eq_u1)
    mov x9,x2
    cmp x3,#1
    b.ls .Lcu1_valid
    cbnz x4,.Lcu1_ret_all
    mov x0,#0
    ret
.Lcu1_ret_all:
    mov x0,x9
    ret
.Lcu1_valid:
    mov x10,#0
.Lcu1_head:
    cbz x2,.Lcu1_finish
    tst x1,#63
    b.eq .Lcu1_aligned
    lsr x5,x1,#6
    ldr x6,[x0,x5,lsl #3]
    lsr x6,x6,x1
    and x6,x6,#1
    add x10,x10,x6
    add x1,x1,#1
    sub x2,x2,#1
    b .Lcu1_head
.Lcu1_aligned:
    add x5,x0,x1,lsr #3
    movi v16.2d,#0
.Lcu1_vec:
    cmp x2,#512
    b.lo .Lcu1_vec_end
    ldp q1,q2,[x5]
    ldp q3,q4,[x5,#32]
    add x5,x5,#64
    cnt v1.16b,v1.16b
    cnt v2.16b,v2.16b
    cnt v3.16b,v3.16b
    cnt v4.16b,v4.16b
    add v1.16b,v1.16b,v2.16b
    add v3.16b,v3.16b,v4.16b
    add v1.16b,v1.16b,v3.16b
    uaddlp v1.8h,v1.16b
    uadalp v16.4s,v1.8h
    add x1,x1,#512
    sub x2,x2,#512
    b .Lcu1_vec
.Lcu1_vec_end:
    uaddlv d16,v16.4s
    fmov x6,d16
    add x10,x10,x6
.Lcu1_tail:
    cbz x2,.Lcu1_finish
    lsr x5,x1,#6
    ldr x6,[x0,x5,lsl #3]
    lsr x6,x6,x1
    and x6,x6,#1
    add x10,x10,x6
    add x1,x1,#1
    sub x2,x2,#1
    b .Lcu1_tail
.Lcu1_finish:
    eor x3,x3,x4
    cbnz x3,.Lcu1_ret_ones
    sub x0,x9,x10
    ret
.Lcu1_ret_ones:
    mov x0,x10
    ret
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
entry SYM(vos_pause)
    pause
    ret
entry SYM(vos_apply)
    mov r11,rdi
    mov rdi,rsi
    mov r10,[r11+16]
    jmp qword ptr [r10]
entry SYM(vos_fn_ptr)
    mov rax,[rdi+16]
    mov rax,[rax]
    ret
entry SYM(vos_coro_swap)
    mov [rdi+0],rbx
    mov [rdi+8],rbp
    mov [rdi+16],r12
    mov [rdi+24],r13
    mov [rdi+32],r14
    mov [rdi+40],r15
    mov rax,[rsp]
    mov [rdi+56],rax
    lea rax,[rsp+8]
    mov [rdi+48],rax
    mov rbx,[rsi+0]
    mov rbp,[rsi+8]
    mov r12,[rsi+16]
    mov r13,[rsi+24]
    mov r14,[rsi+32]
    mov r15,[rsi+40]
    mov rsp,[rsi+48]
    jmp qword ptr [rsi+56]
vos_coro_trampoline_x64:
    mov rdi,r13
    call r12
    ud2
entry SYM(vos_coro_init)
    and rsi,-16
    mov [rdi+16],rdx
    mov [rdi+24],rcx
    mov qword ptr [rdi+8],0
    mov [rdi+48],rsi
    lea rax,[rip+vos_coro_trampoline_x64]
    mov [rdi+56],rax
    xor eax,eax
    ret
entry SYM(vos_nonblock)
    mov r9,rdi
    mov esi,3
    xor edx,edx
#ifdef __APPLE__
    mov eax,0x2000000+92
    syscall
    jc 1f
    or rax,4
    mov rdx,rax
    mov rdi,r9
    mov esi,4
    mov eax,0x2000000+92
    syscall
    jnc 2f
1:  neg rax
2:  ret
#else
    mov eax,72
    syscall
    test rax,rax
    js 2f
    or rax,2048
    mov rdx,rax
    mov rdi,r9
    mov esi,4
    mov eax,72
    syscall
2:  ret
#endif
entry SYM(vos_accept_nb)
    xor esi,esi
    xor edx,edx
#ifdef __APPLE__
    invoke 30
#else
    invoke 43
#endif
entry SYM(vos_connect_nb)
#ifdef __APPLE__
    invoke 98
#else
    invoke 42
#endif
entry SYM(vos_poll_new)
#ifdef __APPLE__
    invoke 362
#else
    xor edi,edi
    invoke 291
#endif
entry SYM(vos_kevent)
#ifdef __APPLE__
    mov r10,rcx
    invoke 363
#else
    mov rax,-1
    ret
#endif
entry SYM(vos_epoll_ctl)
#ifdef __APPLE__
    mov rax,-1
    ret
#else
    mov r10,rcx
    invoke 233
#endif
entry SYM(vos_epoll_wait)
#ifdef __APPLE__
    mov rax,-1
    ret
#else
    mov r10,rcx
    xor r8d,r8d
    mov r9d,8
    invoke 281
#endif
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
