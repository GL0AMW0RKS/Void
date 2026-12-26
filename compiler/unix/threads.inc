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
entry SYM(vos_spin_eq)
1:  ldar x3,[x0]
    cmp x3,x1
    b.eq 2f
    subs x2,x2,#1
    b.le 2f
    yield
    b 1b
2:  mov x0,x3
    ret
entry SYM(vos_spin_worker)
1:  ldar x2,[x0]
    cmp x2,#2
    b.eq 2f
    cmp x2,#4
    b.eq 2f
    subs x1,x1,#1
    b.le 2f
    yield
    b 1b
2:  mov x0,x2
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
entry SYM(atomic_load)
    mov rax,[rdi]
    ret
entry SYM(atomic_store)
    xchg [rdi],rsi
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
entry SYM(vos_spin_eq)
1:  mov rax,[rdi]
    cmp rax,rsi
    je 2f
    dec rdx
    jle 2f
    pause
    jmp 1b
2:  ret
entry SYM(vos_spin_worker)
1:  mov rax,[rdi]
    cmp rax,2
    je 2f
    cmp rax,4
    je 2f
    dec rsi
    jle 2f
    pause
    jmp 1b
2:  ret
#endif

// Reusable worker mailbox OS primitives and the fixed 32-slot pending frame.
#ifdef __aarch64__
entry SYM(vos_cpu_count)
#ifdef __APPLE__
    mov x0,#58
#else
    mov x0,#84
#endif
    b SYM(sysconf)
entry SYM(vos_pool_launch)
    mov x3,x0
    add x0,x0,#160
    mov x1,#0
#ifdef __APPLE__
    adrp x2,_void_pool_worker@PAGE
    add x2,x2,_void_pool_worker@PAGEOFF
#else
    adrp x2,void_pool_worker
    add x2,x2,:lo12:void_pool_worker
#endif
    b SYM(pthread_create)
entry SYM(vos_pool_register)
#ifdef __APPLE__
    adrp x0,_void_pool_shutdown@PAGE
    add x0,x0,_void_pool_shutdown@PAGEOFF
#else
    adrp x0,void_pool_shutdown
    add x0,x0,:lo12:void_pool_shutdown
#endif
    b SYM(atexit)
entry SYM(vos_wait)
    mov x2,x1
#ifdef __APPLE__
    mov x1,x0
    mov x0,#2
    mov x3,#0
    b SYM(__ulock_wait)
#else
    mov x1,#128
    mov x3,#0
    mov x8,#98
    svc #0
    ret
#endif
entry SYM(vos_wake)
#ifdef __APPLE__
    mov x1,x0
    mov x0,#2
    mov x2,#0
    b SYM(__ulock_wake)
#else
    mov x1,#129
    mov x2,#1
    mov x8,#98
    svc #0
    ret
#endif
entry SYM(vos_parallel_batch)
    stp x29,x30,[sp,#-16]!
    stp x19,x20,[sp,#-16]!
    stp x21,x22,[sp,#-16]!
    stp x23,x24,[sp,#-16]!
    sub sp,sp,#256
    mov x19,x0
    mov x20,x1
    mov x21,x2
    mov x22,#1
1:  cmp x22,x21
    b.ge 2f
    mov x0,x19
    add x1,x20,x22
    bl SYM(void_pool_start)
    str x0,[sp,x22,lsl #3]
    add x22,x22,#1
    b 1b
2:  mov x0,x19
    mov x1,x20
    bl SYM(vos_apply)
    mov x23,x0
    mov x22,#1
3:  cmp x22,x21
    b.ge 4f
    ldr x0,[sp,x22,lsl #3]
    mov x1,x19
    add x2,x20,x22
    bl SYM(void_pool_finish)
    add x23,x23,x0
    add x22,x22,#1
    b 3b
4:  mov x0,x23
    add sp,sp,#256
    ldp x23,x24,[sp],#16
    ldp x21,x22,[sp],#16
    ldp x19,x20,[sp],#16
    ldp x29,x30,[sp],#16
    ret
#else
entry SYM(vos_cpu_count)
#ifdef __APPLE__
    mov edi,58
#else
    mov edi,84
#endif
    jmp SYM(sysconf)
entry SYM(vos_pool_launch)
    mov rcx,rdi
    add rdi,160
    xor esi,esi
    lea rdx,[rip+SYM(void_pool_worker)]
    jmp SYM(pthread_create)
entry SYM(vos_pool_register)
    lea rdi,[rip+SYM(void_pool_shutdown)]
    jmp SYM(atexit)
entry SYM(vos_wait)
    mov rdx,rsi
#ifdef __APPLE__
    mov rsi,rdi
    mov edi,2
    xor ecx,ecx
    jmp SYM(__ulock_wait)
#else
    mov esi,128
    xor r10d,r10d
    mov eax,202
    syscall
    ret
#endif
entry SYM(vos_wake)
#ifdef __APPLE__
    mov rsi,rdi
    mov edi,2
    xor edx,edx
    jmp SYM(__ulock_wake)
#else
    mov esi,129
    mov edx,1
    mov eax,202
    syscall
    ret
#endif
entry SYM(vos_parallel_batch)
    push rbp
    mov rbp,rsp
    push rbx
    push r12
    push r13
    push r14
    push r15
    sub rsp,264
    mov r12,rdi
    mov r13,rsi
    mov r14,rdx
    mov r15,1
1:  cmp r15,r14
    jge 2f
    mov rdi,r12
    lea rsi,[r13+r15]
    call SYM(void_pool_start)
    mov [rsp+r15*8],rax
    inc r15
    jmp 1b
2:  mov rdi,r12
    mov rsi,r13
    call SYM(vos_apply)
    mov rbx,rax
    mov r15,1
3:  cmp r15,r14
    jge 4f
    mov rdi,[rsp+r15*8]
    mov rsi,r12
    lea rdx,[r13+r15]
    call SYM(void_pool_finish)
    add rbx,rax
    inc r15
    jmp 3b
4:  mov rax,rbx
    add rsp,264
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret
#endif
