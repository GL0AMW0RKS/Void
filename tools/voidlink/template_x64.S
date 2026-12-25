// The x86-64 compiler fills this prelinked runtime image, not a source assembly file.
.text
.p2align 4
.globl _main
_main:
.space 524288
.globl _void_payload_end
_void_payload_end:
.bss
.p2align 4
.globl _void_user_globals
_void_user_globals:
.space 65536
.globl _void_user_globals_end
_void_user_globals_end:
// Lazy libSystem imports. r10 is the per-symbol slot, r11 the C string.
// Preserve the entire SysV argument register bank (including AL and XMM0-7).
.text
.p2align 4
.globl _void_x64_resolve
_void_x64_resolve:
    pushq %rax
    pushq %rdi
    pushq %rsi
    pushq %rdx
    pushq %rcx
    pushq %r8
    pushq %r9
    pushq %r10
    subq $136,%rsp
    movdqu %xmm0,0(%rsp)
    movdqu %xmm1,16(%rsp)
    movdqu %xmm2,32(%rsp)
    movdqu %xmm3,48(%rsp)
    movdqu %xmm4,64(%rsp)
    movdqu %xmm5,80(%rsp)
    movdqu %xmm6,96(%rsp)
    movdqu %xmm7,112(%rsp)
    movq %r11,%rsi
    movq $-2,%rdi
    callq _dlsym
    testq %rax,%rax
    jnz 1f
    ud2
1:  movq 136(%rsp),%r10
    movq %rax,(%r10)
    movq %rax,%r11
    movdqu 0(%rsp),%xmm0
    movdqu 16(%rsp),%xmm1
    movdqu 32(%rsp),%xmm2
    movdqu 48(%rsp),%xmm3
    movdqu 64(%rsp),%xmm4
    movdqu 80(%rsp),%xmm5
    movdqu 96(%rsp),%xmm6
    movdqu 112(%rsp),%xmm7
    addq $136,%rsp
    popq %r10
    popq %r9
    popq %r8
    popq %rcx
    popq %rdx
    popq %rsi
    popq %rdi
    popq %rax
    jmp *%r11
#ifdef VOID_TEMPLATE_THREADS
// Prelinked worker runtime addresses are redirected to the program definitions.
.macro X64ThreadStub name
    .globl _\name
_\name:
    ud2
    .space 6
.endm
X64ThreadStub void_worker
X64ThreadStub void_pool_worker
X64ThreadStub void_pool_start
X64ThreadStub void_pool_finish
X64ThreadStub void_pool_shutdown
#endif
