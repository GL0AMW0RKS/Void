// OS thread ABI only. Callback closure, allocation and reduction belong to Void.
// Root ctl+152 is key+1 (zero before first launch). A key is never recycled.
.text
#ifdef __aarch64__
entry SYM(vos_ctl)
    stp x29,x30,[sp,#-16]!
    bl SYM(vos_root)
    add x1,x0,#152
    ldar x1,[x1]
    cbz x1,1f
    sub x0,x1,#1
    bl SYM(pthread_getspecific)
    cbnz x0,1f
    bl SYM(vos_root)
1:  ldp x29,x30,[sp],#16
    ret
entry SYM(vos_launch)
    mov x3,x0
    add x0,x0,#160
    mov x1,#0
#ifdef __APPLE__
    adrp x2,_void_worker@PAGE
    add x2,x2,_void_worker@PAGEOFF
#else
    adrp x2,void_worker
    add x2,x2,:lo12:void_worker
#endif
    b SYM(pthread_create)
entry SYM(vos_apply)
    mov x10,x0
    mov x0,x1
    ldr x11,[x10,#16]
    ldr x11,[x11]
    br x11
entry SYM(atomic_load)
    ldar x0,[x0]
    ret
entry SYM(atomic_store)
    stlr x1,[x0]
    ret
entry SYM(atomic_add)
1:  ldaxr x2,[x0]
    add x3,x2,x1
    stlxr w4,x3,[x0]
    cbnz w4,1b
    mov x0,x2
    ret
entry SYM(atomic_cas)
1:  ldaxr x3,[x0]
    cmp x3,x1
    b.ne 2f
    stlxr w4,x2,[x0]
    cbnz w4,1b
    mov x0,#1
    ret
2:  clrex
    mov x0,#0
    ret
#else
entry SYM(vos_ctl)
    mov rdi,[rip+vos_mem_ctl+152]
    test rdi,rdi
    jz SYM(vos_root)
    dec rdi
    sub rsp,8
    call SYM(pthread_getspecific)
    add rsp,8
    test rax,rax
    jz SYM(vos_root)
    ret
entry SYM(vos_launch)
    mov rcx,rdi
    add rdi,160
    xor esi,esi
    lea rdx,[rip+SYM(void_worker)]
    jmp SYM(pthread_create)
entry SYM(vos_apply)
    mov r11,rdi
    mov rdi,rsi
    mov r10,[r11+16]
    jmp qword ptr [r10]
entry SYM(atomic_load)
    mov rax,[rdi]
    ret
entry SYM(atomic_store)
    mov [rdi],rsi
    ret
entry SYM(atomic_add)
    mov rax,rsi
    lock xadd [rdi],rax
    ret
entry SYM(atomic_cas)
    mov rax,rsi
    lock cmpxchg [rdi],rdx
    sete al
    movzx eax,al
    ret
#endif
