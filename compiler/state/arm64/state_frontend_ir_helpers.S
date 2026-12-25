// Narrow leaf/runtime adapters for the dynamic State body. The function
// receives the wrapper frame address in x0; per-call input view is private.
// Offsets 3200 table, 3208 input pointer, 3216 remaining, 3224 output fd,
// 3232 RNG pointer. Other state data are in the same wrapper arena/frame.
.text
.p2align 2
FN(vsi_input):
    ldr x9,[x0,#3208]
    ldr x10,[x0,#3216]
    cbz x9,1f
    cbz x10,1f
    ldr w11,[x9],#4
    sub x10,x10,#1
    str x9,[x0,#3208]
    str x10,[x0,#3216]
    mov w0,w11
    ret
1:  mov x0,#-1
    ret

FN(vsi_setvalue):
    add x9,x0,#592
    str w2,[x9,w1,uxtw #2]
    mov w0,#0
    ret

FN(vsi_print):
    b Lvs_print

FN(vsi_dump):
    ADR x1,Lvs_dump
    mov x2,x22
    b FN(void_a64_state_dump)

FN(vsi_rem):
    cbz w1,1f
    udiv w9,w0,w1
    msub w0,w9,w1,w0
    ret
1:  mov x0,#-1
    ret

// Guarded pair stream: 0 complete, 1 failed after checked prefix, 2 decline.
// Decline does not consume input or mutate state; the VSI scalar CFG follows.
FN(vsi_stream):
    ldr x9,[x0,#3208]
    ldr x10,[x0,#3216]
    cbz x9,1f
    uxtw x11,w2
    lsl x11,x11,#1
    cmp x10,x11
    b.lo 1f
    stp x29,x30,[sp,#-48]!
    stp x19,x20,[sp,#16]
    str x21,[sp,#32]
    mov x19,x0
    mov x20,x11
    mov x21,x9
    ldr x0,[x19,#3200]
    mov x2,x9
    lsr x3,x20,#1
    bl FN(void_a64_state_stream)
    cbnz w0,2f
    add x21,x21,x20,lsl #2
    str x21,[x19,#3208]
    ldr x9,[x19,#3216]
    sub x9,x9,x20
    str x9,[x19,#3216]
    b 3f
2:  mov w0,#1
3:  ldr x21,[sp,#32]
    ldp x19,x20,[sp,#16]
    ldp x29,x30,[sp],#48
    ret
1:  mov w0,#2
    ret

// Whole-program visibility fold: 0 complete, 1 invalid row, 2 decline.
// The caller has proved no row observation outside the reduction or dump.
FN(vsi_fold):
    ldr x9,[x0,#3208]
    ldr x10,[x0,#3216]
    cbz x9,1f
    cbz x10,1f
    ldr w4,[x9]
    cmp w4,#131072
    b.hi 1f
    mov x11,#3
    mov x12,#1
    madd x11,x4,x11,x12
    cmp x10,x11
    b.lo 1f
    ldr x0,[x0,#3200]
    add x3,x9,#4
    stp x29,x30,[sp,#-16]!
    bl FN(void_a64_state_fold)
    cmp w0,#0
    cset w0,ne
    ldp x29,x30,[sp],#16
    ret
1:  mov w0,#2
    ret
