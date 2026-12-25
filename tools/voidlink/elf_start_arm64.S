// glibc's atexit entry normally comes from libc_nonshared.a. A standalone
// dynamic executable only needs its ABI bridge to __cxa_atexit.
.text
.p2align 2
.globl atexit
.type atexit,%function
atexit:
    mov x1,xzr
    mov x2,xzr
    b __cxa_atexit
.size atexit,.-atexit
.section .note.GNU-stack,"",%progbits
