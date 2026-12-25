#include "compiler/state/arm64/state_neon_dense.inc"
#if defined(__APPLE__)
#define FN(x) _##x
#else
#define FN(x) x
#endif
.text
.p2align 2
.globl FN(dense_key)
FN(dense_key):
    // x0 group, x1 score, x2 tie, w3 count, w4 requested, w5 maximize, w6 live count
    sub sp,sp,#32
    str w6,[sp,#24]
    mov x9,x0
    mov w8,w4
    neg w7,w5
    mov x6,x2
    mov x5,x1
    mov x4,x9
    mov w2,w8
    mov w11,w3
    mov x0,sp
    mov w13,#0
    mov x12,#-1
    STATE_NEON_DENSE_QUERY .Ltest_rejected,.Ltest_done
.Ltest_rejected:
    mov x12,#42
.Ltest_done:
    mov x0,x12
    add sp,sp,#32
    ret
#if !defined(__APPLE__)
.section .note.GNU-stack,"",%progbits
#endif
