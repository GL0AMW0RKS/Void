// AAPCS64 scalar reference runtime. Position-independent and no OS calls.
#if defined(__APPLE__)
#define FN(n) _##n
#else
#define FN(n) n
#endif
.text
.p2align 2
.macro ENTRY name
#if !defined(VOID_A64_STATE_LOCAL)
.globl \name
#endif
\name:
.endm
// fixed header: cap 0, fields 4, nquery 8, high-water 12,
// col base 16, live count 24, cache control 28, descriptors 32..191
.equ LIVE,192
.equ IDX_KEYS,262284
.equ IDX_COUNTERS,524428
.equ IDX_END,524492
.equ MEMBERSHIP_HEAD_BYTES,16384
.macro CACHE_INVALID reg,preserve_members=0
    ldr \reg,[x0,#28]
.if \preserve_members
    tbnz \reg,#25,.Lcache_preserve_members\@
.endif
    and \reg,\reg,#0xfc000000
    bic \reg,\reg,#0x08000000
.if \preserve_members
    b .Lcache_flags_ready\@
.Lcache_preserve_members\@:
    and \reg,\reg,#0xfe000000
.Lcache_flags_ready\@:
.endif
    str \reg,[x0,#28]
    tbz \reg,#29,.Lcache_inv_end\@
    ldp w8,w9,[x0]
    umull x10,w8,w9
    ldr x11,[x0,#16]
    add x10,x11,x10,lsl #2
    add x10,x0,x10
    ldr w11,[x0,#28]
    tbz w11,#28,.Lcache_inv_epoch\@
    add x8,x10,#140
    add x8,x8,#128,lsl #12
    ldr x9,[x8,#40] // whole-arena invalidation count
    add x9,x9,#1
    str x9,[x8,#40]
.Lcache_inv_epoch\@:
    ldr w11,[x10,#136]
    adds w11,w11,#1
    b.ne .Lcache_epoch_store\@
    // Epoch 0 is reserved for never-computed entries. On wrap, clear
    // all fixed-size stamps before restarting at epoch 1.
    mov w11,#1
    add x8,x10,#140
    mov w9,#32768
.Lcache_epoch_clear\@:
    str xzr,[x8],#8
    subs w9,w9,#1
    b.ne .Lcache_epoch_clear\@
.Lcache_epoch_store\@:
    str w11,[x10,#136]
.Lcache_inv_end\@:
.endm
ENTRY FN(void_a64_state_size)
    cbz w0, 1f
    cmp w0,#32,lsl #12
    b.hi 1f
    cbz w1,1f
    cmp w1,#16
    b.hi 1f
    uxtw x0,w0
    mov x3,x0
    uxtw x1,w1
    add x2,x0,#15
    and x2,x2,#-16
    madd x0,x0,x1,xzr
    add x0,x2,x0,lsl #2
    add x0,x0,#LIVE+204
    add x0,x0,#128,lsl #12 // stamps/results and packed winner keys
    add x0,x0,#4,lsl #12 // group membership heads
    add x0,x0,x3,lsl #3 // next and previous slot links
    ret
1:  mov x0,#0
    ret

ENTRY FN(void_a64_state_init)
    cbz x0,9f
    tst x0,#15
    b.ne 9f
    cbz w2,9f
    cmp w2,#32,lsl #12
    b.hi 9f
    cbz w3,9f
    cmp w3,#16
    b.hi 9f
    cmp w5,#8
    b.hi 9f
    uxtw x6,w2
    uxtw x7,w3
    add x8,x6,#15
    and x8,x8,#-16
    add x8,x8,#LIVE
    mul x9,x6,x7
    add x9,x8,x9,lsl #2
    cmp x1,x9
    b.lo 9f
    cbz w5,2f
    cbz x4,9f
    mov x10,x4
    mov w11,w5
1:  ldp w12,w13,[x10]
    ldp w14,w15,[x10,#8]
    ldr w16,[x10,#16]
    cmp w12,w3
    b.hs 9f
    cmp w13,w3
    b.hs 9f
    cmp w14,w3
    b.hs 9f
    cmp w15,#1
    b.hi 9f
    cbz w16,9f
    cmp w16,#1,lsl #12
    b.hi 9f
    add x10,x10,#20
    subs w11,w11,#1
    b.ne 1b
2:  mov x10,x0
    mov x11,x9
3:  strb wzr,[x10],#1
    subs x11,x11,#1
    b.ne 3b
    stp w2,w3,[x0]
    str w5,[x0,#8]
    str x8,[x0,#16]
    // Old-sized arenas are legal, but do not cache. The new public
    // size reserves one u32 after column data for the cached answer.
    add x10,x9,#4
    cmp x1,x10
    b.lo 6f
    str wzr,[x0,x9]
    mov w10,#0x80000000
    str w10,[x0,#28]
    add x10,x9,#136
    cmp x1,x10
    b.lo 6f
    add x10,x9,#4
    str wzr,[x0,x10] // virtual mask, immediately after cache result
    mov w10,#0xc0000000
    str w10,[x0,#28]
    add x10,x9,#140
    add x10,x10,#64,lsl #12
    cmp x1,x10
    b.lo 6f
    add x10,x0,x9
    mov w11,#1
    str w11,[x10,#136]
    add x10,x10,#140
    mov w11,#32768
7:  str xzr,[x10],#8
    subs w11,w11,#1
    b.ne 7b
    mov w10,#0xe0000000
    str w10,[x0,#28]
    add x10,x9,#204
    add x10,x10,#128,lsl #12
    cmp x1,x10
    b.lo 6f
    // Winner keys only read when corresponding epoch stamp is current.
    // Counters start at zero; omit clearing unused key pages.
    add x10,x0,x9
    add x10,x10,#140
    add x10,x10,#128,lsl #12
    stp xzr,xzr,[x10]
    stp xzr,xzr,[x10,#16]
    stp xzr,xzr,[x10,#32]
    stp xzr,xzr,[x10,#48]
    mov w10,#0xf0000000
    str w10,[x0,#28]
    add x10,x9,#204
    add x10,x10,#132,lsl #12
    add x10,x10,w2,uxtw #3
    cmp x1,x10
    b.lo 6f
    mov w10,#0xf4000000
    str w10,[x0,#28]
6:  cbz w5,5f
    add x10,x0,#32
    mov w11,#5
    mul w11,w11,w5
4:  ldr w12,[x4],#4
    str w12,[x10],#4
    subs w11,w11,#1
    b.ne 4b
5:  mov w0,#0
    ret
9:  mov w0,#-1
    ret

// Read a row field from the physical column or its verified virtual
// coefficients. x19 tail, x20 column base, w26 capacity, w28 mask,
// w1 slot. Clobbers x8-x10 only; result w8.
.macro IDX_VALUE
    lsr w9,w28,w8
    tbz w9,#0,.Lidx_physical\@
    add x9,x19,w8,uxtw #3
    ldp w8,w10,[x9,#8]
    madd w8,w1,w10,w8
    b .Lidx_value_ready\@
.Lidx_physical\@:
    umull x9,w8,w26
    add x9,x20,x9,lsl #2
    ldr w8,[x9,w1,uxtw #2]
.Lidx_value_ready\@:
.endm

// x0 table, w1 slot, w6=0 remove / 1 add, w7=-1 all queries or
// changed field index. Called only in warmed adaptive mode. Preserves
// x0..x5; all callee-saved registers obey AAPCS64.
.Lindex_row:
    stp x19,x20,[sp,#-80]!
    stp x21,x22,[sp,#16]
    stp x23,x24,[sp,#32]
    stp x25,x26,[sp,#48]
    stp x27,x28,[sp,#64]
    ldp w26,w8,[x0]
    umull x19,w26,w8
    ldr x20,[x0,#16]
    add x20,x0,x20
    add x19,x20,x19,lsl #2
    add x21,x19,#140
    add x22,x21,#64,lsl #12
    ldr w23,[x19,#136]
    ldr w28,[x19,#4]
    ldr w27,[x0,#8]
    mov w24,#0
    add x25,x0,#32
    cbz w27,5f
1:  // If this field has no effect on the key, preserve the whole group.
    cmn w7,#1
    b.eq 2f
    ldp w8,w9,[x25]
    ldr w10,[x25,#8]
    cmp w7,w8
    b.eq 2f
    cmp w7,w9
    b.eq 2f
    cmp w7,w10
    b.ne 4f
2:  ldr w8,[x25]
    IDX_VALUE
    orr w11,w8,w24,lsl #12
    // Single-query membership lists; ranking-only changes do not churn links.
    ldr w13,[x0,#28]
    tbz w13,#25,.Lindex_stamp
    cmn w7,#1
    b.eq .Lindex_membership
    ldr w13,[x25]
    cmp w7,w13
    b.ne .Lindex_stamp
.Lindex_membership:
    add x13,x22,#64,lsl #12
    add x13,x13,#64
    add x14,x13,#4,lsl #12
    add x15,x14,w26,uxtw #2
    cbnz w6,.Lindex_member_add
    ldr w16,[x14,w1,uxtw #2]
    ldr w17,[x15,w1,uxtw #2]
    cbz w17,.Lindex_member_remove_head
    sub w8,w17,#1
    str w16,[x14,w8,uxtw #2]
    b .Lindex_member_remove_prev
.Lindex_member_remove_head:
    str w16,[x13,w11,uxtw #2]
.Lindex_member_remove_prev:
    cbz w16,.Lindex_stamp
    sub w8,w16,#1
    str w17,[x15,w8,uxtw #2]
    b .Lindex_stamp
.Lindex_member_add:
    ldr w16,[x13,w11,uxtw #2]
    add w17,w1,#1
    str w16,[x14,w1,uxtw #2]
    str wzr,[x15,w1,uxtw #2]
    str w17,[x13,w11,uxtw #2]
    cbz w16,.Lindex_stamp
    sub w16,w16,#1
    str w17,[x15,w16,uxtw #2]
.Lindex_stamp:
    add x12,x21,w11,uxtw #3
    ldr w13,[x12]
    cmp w13,w23
    b.ne 4f // dirty and cold groups are repaired on the next query
    ldr w8,[x25,#4]
    IDX_VALUE
    ldr w9,[x25,#12]
    neg w9,w9
    eor w14,w8,w9
    ldr w8,[x25,#8]
    IDX_VALUE
    orr x14,x8,x14,lsl #32
    add x15,x22,w11,uxtw #3
    ldr x16,[x15]
    add x17,x22,#64,lsl #12
    cbnz w6,3f
    cmp x14,x16
    b.ne .Lindex_preserved
    // Removed packed winner (possibly duplicated): conservatively
    // invalidate only this group's entry. Repair is lazy and exact.
    str wzr,[x12]
    ldr x8,[x17,#24]
    add x8,x8,#1
    str x8,[x17,#24]
    b 4f
3:  cmp x14,x16
    b.hs .Lindex_preserved
    str x14,[x15]
    str w14,[x12,#4]
    ldr x8,[x17,#16]
    add x8,x8,#1
    str x8,[x17,#16]
    b 4f
.Lindex_preserved:
    ldr x8,[x17,#32]
    add x8,x8,#1
    str x8,[x17,#32]
4:  add w24,w24,#1
    add x25,x25,#20
    cmp w24,w27
    b.lo 1b
5:  ldp x27,x28,[sp,#64]
    ldp x25,x26,[sp,#48]
    ldp x23,x24,[sp,#32]
    ldp x21,x22,[sp,#16]
    ldp x19,x20,[sp],#80
    ret

.macro IDX_HOOK mode,filter
    mov w6,#\mode
    mov w7,\filter
    stp x29,x30,[sp,#-16]!
    bl .Lindex_row
    ldp x29,x30,[sp],#16
.endm

ENTRY FN(void_a64_state_put)
    cbz x0,9f
    cbz x2,9f
    ldp w3,w4,[x0]
    cmp w1,w3
    b.hs 9f
    ldr w5,[x0,#8]
    add x6,x0,#32
    cbz w5,2f
1:  ldr w7,[x6]
    ldr w8,[x6,#16]
    ldr w9,[x2,w7,uxtw #2]
    cmp w9,w8
    b.hs 9f
    ldr w7,[x6,#8]
    ldr w9,[x2,w7,uxtw #2]
    cmn w9,#1
    b.eq 9f
    add x6,x6,#20
    subs w5,w5,#1
    b.ne 1b
2:  mov x7,x30
    bl .Lmaterialize_all
    mov x30,x7
    ldr w10,[x0,#28]
    tbz w10,#27,.Lput_cold
    and w10,w10,#0xfe000000
    str w10,[x0,#28]
    add x6,x0,#LIVE
    ldrb w7,[x6,w1,uxtw]
    cbz w7,.Lput_write
    IDX_HOOK 0,#-1
    b .Lput_write
.Lput_cold:
    CACHE_INVALID w10
.Lput_write:
    ldr x6,[x0,#16]
    add x6,x0,x6
    add x6,x6,w1,uxtw #2
    uxtw x7,w3
    lsl x7,x7,#2
3:  ldr w8,[x2],#4
    str w8,[x6]
    add x6,x6,x7
    subs w4,w4,#1
    b.ne 3b
    add x6,x0,#LIVE
    ldrb w7,[x6,w1,uxtw]
    cbnz w7,4f
    mov w7,#1
    strb w7,[x6,w1,uxtw]
    ldr w8,[x0,#24]
    add w8,w8,#1
    str w8,[x0,#24]
4:  ldr w8,[x0,#12]
    add w9,w1,#1
    cmp w8,w9
    csel w8,w8,w9,hs
    str w8,[x0,#12]
    ldr w8,[x0,#28]
    tbz w8,#27,.Lput_done
    IDX_HOOK 1,#-1
.Lput_done:
    mov w0,#0
    ret
9:  mov w0,#-1
    ret

ENTRY FN(void_a64_state_update)
    cbz x0,9f
    ldp w4,w5,[x0]
    cmp w1,w4
    b.hs 9f
    cmp w2,w5
    b.hs 9f
    add x6,x0,#LIVE
    ldrb w7,[x6,w1,uxtw]
    cbz w7,9f
    ldr w5,[x0,#8]
    add x6,x0,#32
    cbz w5,3f
1:  ldr w7,[x6]
    cmp w7,w2
    b.ne 2f
    ldr w8,[x6,#16]
    cmp w3,w8
    b.hs 9f
2:  ldr w7,[x6,#8]
    cmp w7,w2
    b.ne 4f
    cmn w3,#1
    b.eq 9f
4:  add x6,x6,#20
    subs w5,w5,#1
    b.ne 1b
3:  mov x7,x30
    bl .Lmaterialize_all
    mov x30,x7
    ldr w8,[x0,#28]
    tbz w8,#27,.Lupdate_write
    and w8,w8,#0xfe000000
    str w8,[x0,#28]
    IDX_HOOK 0,w2
.Lupdate_write:
    uxtw x1,w1
    umaddl x7,w2,w4,x1
    ldr x6,[x0,#16]
    add x6,x0,x6
    str w3,[x6,x7,lsl #2]
    ldr w8,[x0,#28]
    tbz w8,#27,.Lupdate_cold
    IDX_HOOK 1,w2
    b .Lupdate_done
.Lupdate_cold:
    CACHE_INVALID w8
.Lupdate_done:
    mov w0,#0
    ret
9:  mov w0,#-1
    ret

ENTRY FN(void_a64_state_delete)
    cbz x0,9f
    ldr w2,[x0]
    cmp w1,w2
    b.hs 9f
    add x2,x0,#LIVE
    ldrb w3,[x2,w1,uxtw]
    cbz w3,9f
    ldr w8,[x0,#28]
    tbz w8,#27,.Ldelete_write
    and w8,w8,#0xfe000000
    str w8,[x0,#28]
    IDX_HOOK 0,#-1
.Ldelete_write:
    strb wzr,[x2,w1,uxtw]
    ldr w3,[x0,#24]
    sub w3,w3,#1
    str w3,[x0,#24]
    ldr w8,[x0,#28]
    tbnz w8,#27,.Ldelete_done
    CACHE_INVALID w3
.Ldelete_done:
    mov w0,#0
    ret
9:  mov w0,#-1
    ret

// Resolve a field to its native column address or a tagged descriptor
// address. The low bit is free because both data forms are u32 aligned.
.macro QUERY_COLUMN xreg,wreg
    lsr w14,w3,\wreg
    tbz w14,#0,.Lnative\@
    add \xreg,x17,\wreg,uxtw #3
    add \xreg,\xreg,#9
    b .Lcolready\@
.Lnative\@:
    umull \xreg,\wreg,w8
    add \xreg,x9,\xreg,lsl #2
.Lcolready\@:
.endm

// Build a single-query membership index only when enough rows justify
// the setup. Doubly-linked slot-indexed lists store slot+1, zero is null.
.Lmembership_build:
    ldr w8,[x0,#8]
    cmp w8,#1
    b.ne 9f
    ldr w8,[x0,#48]
    cmp w8,#2
    b.lo 9f
    ldr w9,[x0,#12]
    cmp w9,#128
    b.lo 9f
    ldr w9,[x0,#24]
    cmp w9,#32
    b.lo 9f
    stp x19,x20,[sp,#-80]!
    stp x21,x22,[sp,#16]
    stp x23,x24,[sp,#32]
    stp x25,x26,[sp,#48]
    stp x27,x28,[sp,#64]
    mov x19,x17
    add x20,x19,#204
    add x20,x20,#128,lsl #12
    add x21,x20,#4,lsl #12
    ldr w25,[x0]
    add x22,x21,w25,uxtw #2
    mov w24,w8
    mov w8,#0
1:  str wzr,[x20,w8,uxtw #2]
    add w8,w8,#1
    cmp w8,w24
    b.lo 1b
    ldr w8,[x0,#32]
    ldr w9,[x19,#4]
    lsr w9,w9,w8
    tbz w9,#0,2f
    add x23,x19,w8,uxtw #3
    add x23,x23,#9
    b 3f
2:  umull x23,w8,w25
    ldr x9,[x0,#16]
    add x9,x0,x9
    add x23,x9,x23,lsl #2
3:  add x26,x0,#LIVE
    ldr w27,[x0,#12]
    mov w28,#0
4:  ldrb w8,[x26,w28,uxtw]
    cbz w8,7f
    tbz x23,#0,5f
    sub x9,x23,#1
    ldp w8,w10,[x9]
    madd w8,w28,w10,w8
    b 6f
5:  ldr w8,[x23,w28,uxtw #2]
6:  ldr w9,[x20,w8,uxtw #2]
    add w10,w28,#1
    str w9,[x21,w28,uxtw #2]
    str wzr,[x22,w28,uxtw #2]
    str w10,[x20,w8,uxtw #2]
    cbz w9,7f
    sub w9,w9,#1
    str w10,[x22,w9,uxtw #2]
7:  add w28,w28,#1
    cmp w28,w27
    b.lo 4b
    ldr w8,[x0,#28]
    orr w8,w8,#0x02000000
    str w8,[x0,#28]
    sub x8,x20,#16
    ldr x9,[x8]
    add x9,x9,#1
    str x9,[x8]
    ldp x27,x28,[sp,#64]
    ldp x25,x26,[sp,#48]
    ldp x23,x24,[sp,#32]
    ldp x21,x22,[sp,#16]
    ldp x19,x20,[sp],#80
9:  ret

#include "state_neon_dense.inc"

ENTRY FN(void_a64_state_query)
    cbz x0,9f
    ldr w3,[x0,#8]
    cmp w1,w3
    b.hs 9f
    mov w3,#20
    umull x3,w1,w3
    add x3,x3,#32
    add x3,x0,x3
    ldp w4,w5,[x3]
    ldp w6,w7,[x3,#8]
    ldr w8,[x3,#16]
    cmp w2,w8
    b.hs 9f
    // First check exact last-result cache, then optional per-query/group
    // cache with a global mutation epoch. Failure never mutates caches.
    orr w16,w2,w1,lsl #12
    orr w16,w16,#0x10000
    orr w16,w16,#0x80000000
    ldr w17,[x0,#28]
    tbz w17,#31,6f
    and w3,w17,#0x7e000000
    orr w16,w16,w3
    cmp w17,w16
    cset w3,eq
    ldp w8,w9,[x0]
    umull x17,w8,w9
    ldr x9,[x0,#16]
    add x17,x9,x17,lsl #2
    add x17,x0,x17
    cbz w3,.Lquery_group_cache
    tbz w16,#28,.Lquery_last_return
    add x3,x17,#140
    add x3,x3,#128,lsl #12
    ldr x14,[x3]
    add x14,x14,#1
    str x14,[x3]
.Lquery_last_return:
    ldr w0,[x17]
    ret
.Lquery_group_cache:
    tbz w16,#29,7f
    and w3,w16,#0x7fff
    add x3,x17,w3,uxtw #3
    add x3,x3,#140
    ldr w14,[x17,#136]
    ldp w15,w3,[x3]
    cmp w14,w15
    b.ne 7f
    mov w12,w3
    tbz w16,#28,4f
    and w3,w16,#0x7fff
    add x3,x17,w3,uxtw #3
    add x3,x3,#140
    add x3,x3,#64,lsl #12
    ldr x12,[x3] // preserve packed key in the common epilogue
    add x3,x17,#140
    add x3,x3,#128,lsl #12
    ldr x14,[x3]
    add x14,x14,#1
    str x14,[x3]
    b 4f
6:  mov x17,#0
7:  tbz w16,#26,.Lquery_index_count
    tbnz w16,#25,.Lquery_index_count
    stp x29,x30,[sp,#-16]!
    bl .Lmembership_build
    ldp x29,x30,[sp],#16
    ldr w3,[x0,#28]
    and w3,w3,#0x02000000
    orr w16,w16,w3
.Lquery_index_count:
    tbz w16,#28,.Lquery_scan_start
    add x3,x17,#140
    add x3,x3,#128,lsl #12
    ldr x14,[x3,#8]
    add x14,x14,#1
    str x14,[x3,#8]
.Lquery_scan_start:
    ldr w8,[x0]
    ldr x9,[x0,#16]
    add x9,x0,x9
    mov w3,#0
    tbz w16,#30,8f
    ldr w3,[x17,#4]
8:  QUERY_COLUMN x4,w4
    QUERY_COLUMN x5,w5
    QUERY_COLUMN x6,w6
    add x10,x0,#LIVE
    ldr w11,[x0,#12]
    neg w7,w7
    mov x12,#-1
    mov w13,#0
    cbz w11,4f
    // O(1) guarded dense affine query. With a constant virtual group,
    // unique monotone score and no u32 wrap, only an endpoint can win.
    // Constant score can use monotone tie's first endpoint instead.
    tbz x4,#0,.Lquery_scan_dispatch
    tbz x5,#0,.Lquery_scan_dispatch
    tbz x6,#0,.Lquery_scan_dispatch
    ldr w3,[x0,#24]
    cmp w3,w11
    b.ne .Lquery_scan_dispatch
    sub x3,x4,#1
    ldp w14,w15,[x3]
    cbnz w15,.Lquery_scan_dispatch
    cmp w14,w2
    b.ne 4f // all live rows are in another group
    sub x3,x5,#1
    ldp w14,w15,[x3]
    cbz w15,.Lquery_flat_score
    sub w3,w11,#1
    umaddl x15,w15,w3,x14
    lsr x15,x15,#32
    cbnz x15,.Lquery_modular
    and w13,w3,w7
    sub x3,x6,#1
    ldp w14,w15,[x3]
    madd w12,w15,w13,w14
    sub x3,x5,#1
    ldp w14,w15,[x3]
    madd w14,w15,w13,w14
    eor w14,w14,w7
    orr x12,x12,x14,lsl #32
    b 4f
.Lquery_flat_score:
    sub x3,x6,#1
    ldp w14,w15,[x3]
    sub w3,w11,#1
    umaddl x15,w15,w3,x14
    lsr x15,x15,#32
    cbnz x15,.Lquery_modular
    mov w12,w14
    sub x3,x5,#1
    ldr w14,[x3]
    eor w14,w14,w7
    orr x12,x12,x14,lsl #32
    b 4f
.Lquery_modular:
    // For a large dense affine constant-group table, use bounded
    // floor-sum binary search plus modular congruence instead of scanning
    // wrapped values. Smaller cases stay on the inexpensive scalar path.
    cmp w11,#256
    b.lo .Lquery_scan_dispatch
    stp x0,x16,[sp,#-32]!
    stp x17,x30,[sp,#16]
    mov w0,w11
    sub x3,x5,#1
    ldp w2,w1,[x3]
    sub x3,x6,#1
    ldp w4,w3,[x3]
    neg w5,w7
    bl FN(void_a64_state_affine_key)
    mov x12,x0
    ldp x17,x30,[sp,#16]
    ldp x0,x16,[sp],#32
    b 4f
.Lquery_scan_dispatch:
    tbz w16,#25,.Lquery_dense
    // Use only the requested group's live membership chain.
    add x3,x17,#204
    add x3,x3,#128,lsl #12
    ldr w13,[x3,w2,uxtw #2]
    sub x3,x3,#8
    ldr x14,[x3]
    add x14,x14,#1
    str x14,[x3]
    cbz w13,4f
    add x10,x3,#8
    add x10,x10,#4,lsl #12
    sub w13,w13,#1
    orr w11,w11,#0x80000000
    b .Lquery_score_begin
.Lquery_dense:
    STATE_NEON_DENSE_QUERY .Lquery_scalar,4f
.Lquery_scalar:
1:  ldrb w14,[x10,w13,uxtw]
    cbz w14,3f
    tbnz x4,#0,.Lquery_vgroup
    ldr w14,[x4,w13,uxtw #2]
    b .Lquery_group_ready
.Lquery_vgroup:
    sub x3,x4,#1
    ldp w14,w15,[x3]
    madd w14,w15,w13,w14
.Lquery_group_ready:
    cmp w14,w2
    b.ne 3f
.Lquery_score_begin:
    tbnz x5,#0,.Lquery_vscore
    ldr w14,[x5,w13,uxtw #2]
    b .Lquery_score_ready
.Lquery_vscore:
    sub x3,x5,#1
    ldp w14,w15,[x3]
    madd w14,w15,w13,w14
.Lquery_score_ready:
    eor w14,w14,w7
    tbnz x6,#0,.Lquery_vtie
    ldr w15,[x6,w13,uxtw #2]
    b .Lquery_tie_ready
.Lquery_vtie:
    sub x3,x6,#1
    ldp w15,w3,[x3]
    madd w15,w3,w13,w15
.Lquery_tie_ready:
    orr x14,x15,x14,lsl #32
    cmp x14,x12
    csel x12,x14,x12,lo
3:  tbnz w11,#31,.Lquery_member_next
    add w13,w13,#1
    cmp w13,w11
    b.lo 1b
    b 4f
.Lquery_member_next:
    ldr w13,[x10,w13,uxtw #2]
    cbz w13,4f
    sub w13,w13,#1
    b .Lquery_score_begin
4:  cbz x17,5f
    str w12,[x17]
    tbz w16,#28,.Lquery_control
    // First observation activates indexed maintenance. Bulk operations
    // clear it and select the cold epoch fallback until next observation.
    orr w16,w16,#0x08000000
    and w3,w16,#0x7fff
    add x3,x17,w3,uxtw #3
    add x3,x3,#140
    add x3,x3,#64,lsl #12
    str x12,[x3]
.Lquery_control:
    str w16,[x0,#28]
    tbz w16,#29,5f
    and w3,w16,#0x7fff
    add x3,x17,w3,uxtw #3
    add x3,x3,#140
    ldr w14,[x17,#136]
    stp w14,w12,[x3]
5:  mov w0,w12
    ret
9:  mov x0,#-1
    ret

// Sum_{0<=i<n} floor((a*i+b)/m), Euclidean reduction.
// Arguments and result u64. Under State bounds n<=2^17, m<=2^32,
// a<2^32, b<2^33, all intermediates fit u64.
.Lstate_floor_sum:
    mov x4,#0
1:  udiv x5,x2,x1
    msub x2,x5,x1,x2
    sub x6,x0,#1
    mul x6,x6,x0
    lsr x6,x6,#1
    madd x4,x6,x5,x4
    udiv x5,x3,x1
    msub x3,x5,x1,x3
    madd x4,x0,x5,x4
    madd x5,x2,x0,x3
    cmp x5,x1
    b.lo 2f
    udiv x0,x5,x1
    msub x3,x0,x1,x5
    mov x5,x1
    mov x1,x2
    mov x2,x5
    b 1b
2:  mov x0,x4
    ret

// Minimum of n consecutive u32 affine values (a*i+b) mod 2^32.
// For threshold t, floor_sum(a,b+M-1-t)-floor_sum(a,b) counts
// values above t. Binary search finds the least threshold with a value.
// w0=n>0, w1=a, w2=b -> w0=minimum.
.Lstate_min_mod32:
    cbnz w1,1f
    mov w0,w2
    ret
1:  stp x29,x30,[sp,#-80]!
    mov x29,sp
    stp x19,x20,[sp,#16]
    stp x21,x22,[sp,#32]
    stp x23,x24,[sp,#48]
    str x25,[sp,#64]
    mov w19,w0
    mov w20,w1
    mov w21,w2
    mov x0,x19
    mov x1,#1
    lsl x1,x1,#32
    mov x2,x20
    mov x3,x21
    bl .Lstate_floor_sum
    mov x22,x0
    mov x23,#0
    mov w24,#-1
2:  cmp x23,x24
    b.hs 4f
    add x25,x23,x24
    lsr x25,x25,#1
    mov x0,x19
    mov x1,#1
    lsl x1,x1,#32
    mov x2,x20
    mov w3,#-1
    sub x3,x3,x25
    add x3,x3,x21
    bl .Lstate_floor_sum
    sub x0,x0,x22
    cmp x0,x19
    b.lo 3f
    add x23,x25,#1
    b 2b
3:  mov x24,x25
    b 2b
4:  mov w0,w23
    ldr x25,[sp,#64]
    ldp x23,x24,[sp,#48]
    ldp x21,x22,[sp,#32]
    ldp x19,x20,[sp,#16]
    ldp x29,x30,[sp],#80
    ret

ENTRY FN(void_a64_state_affine_key)
    // Exact packed key for n affine score/tie rows, indexed 0..n-1.
    // Normalize max by complementing score. All indices attaining the
    // minimum solve a single linear congruence modulo 2^32; divide by
    // the power-of-two gcd and invert odd slope with Newton iteration.
    // Matching indices form an arithmetic progression; minimize the
    // corresponding tie values with the same modular minimum routine.
    cbz w0,9f
    cmp w0,#32,lsl #12
    b.hi 9f
    cmp w5,#1
    b.hi 9f
    stp x29,x30,[sp,#-80]!
    mov x29,sp
    stp x19,x20,[sp,#16]
    stp x21,x22,[sp,#32]
    stp x23,x24,[sp,#48]
    str x25,[sp,#64]
    mov w19,w0
    mov w20,w1
    mov w21,w2
    mov w23,w3
    mov w24,w4
    cbz w5,1f
    neg w20,w20
    mvn w21,w21
1:  mov w0,w19
    mov w1,w20
    mov w2,w21
    bl .Lstate_min_mod32
    mov w25,w0
    cbnz w20,2f
    mov w0,w19
    mov w1,w23
    mov w2,w24
    bl .Lstate_min_mod32
    b 5f
2:  rbit w8,w20
    clz w8,w8 // ctz of nonzero normalized slope
    lsr w9,w20,w8
    mov w10,w9
    // Odd number is its own inverse mod 8. Four doublings cover u32.
    mov w12,#2
.rept 4
    mul w11,w9,w10
    sub w11,w12,w11
    mul w10,w10,w11
.endr
    sub w11,w25,w21
    lsr w11,w11,w8
    mul w10,w10,w11
    mov w12,#32
    sub w12,w12,w8
    mov x11,#1
    lsl x11,x11,x12
    sub x12,x11,#1
    and x10,x10,x12
    // i0 is the least congruence solution and period is x11. The
    // modular minimum proof ensures i0<n (guard below is defensive).
    cmp x10,x19
    b.hs 8f
    sub x12,x19,#1
    sub x12,x12,x10
    udiv x12,x12,x11
    add x12,x12,#1
    madd w2,w23,w10,w24
    mul w1,w23,w11
    mov w0,w12
    bl .Lstate_min_mod32
5:  orr x0,x0,x25,lsl #32
    b 6f
8:  mov x0,#-1
6:  ldr x25,[sp,#64]
    ldp x23,x24,[sp,#48]
    ldp x21,x22,[sp,#32]
    ldp x19,x20,[sp,#16]
    ldp x29,x30,[sp],#80
    ret
9:  mov x0,#-1
    ret

ENTRY FN(void_a64_state_tune_stats)
    // Diagnostic snapshot: six cumulative counters and current policy.
    cbz x0,9f
    cbz x1,9f
    ldr w2,[x0,#28]
    tbz w2,#28,9f
    ldp w3,w4,[x0]
    umull x3,w3,w4
    ldr x4,[x0,#16]
    add x3,x4,x3,lsl #2
    add x3,x0,x3
    add x3,x3,#140
    add x3,x3,#128,lsl #12
    ldp x4,x5,[x3]
    stp x4,x5,[x1]
    ldp x4,x5,[x3,#16]
    stp x4,x5,[x1,#16]
    ldp x4,x5,[x3,#32]
    stp x4,x5,[x1,#32]
    ubfx w4,w2,#27,#1
    tst w2,#0x02000000
    mov w5,#2
    csel w4,w5,w4,ne
    str x4,[x1,#48]
    ldr x4,[x3,#56]
    str x4,[x1,#56]
    mov w0,#0
    ret
9:  mov w0,#-1
    ret

ENTRY FN(void_a64_state_each)
    mov w3,#1
    b FN(void_a64_state_drift)

ENTRY FN(void_a64_state_drift)
    // Fuse n consecutive each operations with no intervening observer.
    // Distinct src/dst: dst + n*src mod 2^32. Aliased src/dst:
    // dst * 2^n mod 2^32, including n >= 32.
    cbz x0,9f
    cbz w3,4f
    mov w13,w3
    ldp w3,w4,[x0]
    cmp w1,w4
    b.hs 9f
    cmp w2,w4
    b.hs 9f
    ldr w4,[x0,#8]
    mov w14,#0 // whether any query score is changed
    add x5,x0,#32
    cbz w4,2f
1:  ldr w6,[x5]
    cmp w1,w6
    b.eq 9f
    ldr w6,[x5,#8]
    cmp w1,w6
    b.eq 9f
    ldr w6,[x5,#4]
    cmp w1,w6
    cset w8,eq
    orr w14,w14,w8
    add x5,x5,#20
    subs w4,w4,#1
    b.ne 1b
2:  cbz w14,.Ldrift_cache_ready
    // Score-only bulk writes cannot change membership. Keep the valid
    // list even while all winner epochs are invalidated. Other plans
    // drop to cold mode until the next observation.
    CACHE_INVALID w8,1
.Ldrift_cache_ready:
    // Convert alias n to 2^n-1 before choosing virtual/materialized path.
    cmp w1,w2
    b.ne 6f
    mov w8,#1
    lsl w8,w8,w13
    sub w8,w8,#1
    cmp w13,#32
    csinv w13,w8,wzr,lo
6:  ldr w8,[x0,#28]
    tbz w8,#30,7f
    ldp w8,w9,[x0]
    umull x10,w8,w9
    ldr x11,[x0,#16]
    add x10,x11,x10,lsl #2
    add x10,x0,x10
    ldr w11,[x10,#4]
    cbz w11,7f
    lsr w12,w11,w1
    tbz w12,#0,8f
    lsr w12,w11,w2
    tbz w12,#0,8f
    add x10,x10,#8
    add x11,x10,w1,uxtw #3
    add x12,x10,w2,uxtw #3
    ldp w8,w9,[x11]
    ldp w14,w15,[x12]
    madd w8,w14,w13,w8
    madd w9,w15,w13,w9
    stp w8,w9,[x11]
    b 4f
8:  stp x13,x30,[sp,#-16]!
    bl .Lmaterialize_all
    ldp x13,x30,[sp],#16
7:  ldr x5,[x0,#16]
    add x5,x0,x5
    umull x6,w1,w3
    umull x7,w2,w3
    add x6,x5,x6,lsl #2
    add x7,x5,x7,lsl #2
    ldr w3,[x0,#12]
    cbz w3,4f
    mov w4,#0
    dup v2.4s,w13
    // Match x86 high-water semantics: dead slots' inaccessible values
    // may change; only live slots are observed and puts overwrite fields.
    // Columns are disjoint or identical. Load both before writing.
    and w10,w3,#-4
    cbz w10,3f
5:  add x11,x6,w4,uxtw #2
    add x12,x7,w4,uxtw #2
    ldr q0,[x11]
    ldr q1,[x12]
    mla v0.4s,v1.4s,v2.4s
    str q0,[x11]
    add w4,w4,#4
    cmp w4,w10
    b.lo 5b
    cmp w4,w3
    b.hs 4f
3:  ldr w8,[x6,w4,uxtw #2]
    ldr w9,[x7,w4,uxtw #2]
    madd w8,w9,w13,w8
    str w8,[x6,w4,uxtw #2]
    add w4,w4,#1
    cmp w4,w3
    b.lo 3b
4:  mov w0,#0
    ret
9:  mov w0,#-1
    ret

// Virtual state is optional and uses a mask followed by 16 affine pairs
// in the arena tail. Materialize before ordinary observers/partial writes.
// Preserve x0..x7; no nested calls; x18 is reserved on Darwin.
.Lmaterialize_all:
    ldr w8,[x0,#28]
    tbz w8,#30,9f
    ldp w8,w9,[x0]
    umull x10,w8,w9
    ldr x11,[x0,#16]
    add x10,x11,x10,lsl #2
    add x10,x0,x10
    ldr w12,[x10,#4]
    cbz w12,9f
    add x11,x0,x11
    add x13,x10,#8
    ldr w14,[x0,#12]
    mov w15,#0
1:  tbz w12,#0,4f
    ldp w16,w17,[x13]
    mov w9,#0
    cbz w14,4f
2:  str w16,[x11,w9,uxtw #2]
    add w16,w16,w17
    add w9,w9,#1
    cmp w9,w14
    b.lo 2b
4:  add x11,x11,w8,uxtw #2
    add x13,x13,#8
    lsr w12,w12,#1
    cbnz w12,1b
    str wzr,[x10,#4]
9:  ret

ENTRY FN(void_a64_state_try_virtualize)
    // Candidate discovery: require two live adjacent slots at the origin.
    // Existing virtual columns never inspect stale materialized memory.
    cbz x0,9f
    ldr w8,[x0,#28]
    tbz w8,#30,9f
    ldp w8,w9,[x0]
    cmp w1,w9
    b.hs 9f
    umull x10,w8,w9
    ldr x11,[x0,#16]
    add x10,x11,x10,lsl #2
    add x10,x0,x10
    ldr w12,[x10,#4]
    lsr w12,w12,w1
    tbnz w12,#0,8f
    cmp w8,#2
    b.lo 9f
    ldrb w12,[x0,#LIVE]
    cbz w12,9f
    ldrb w12,[x0,#LIVE+1]
    cbz w12,9f
    add x11,x0,x11
    umull x12,w1,w8
    add x11,x11,x12,lsl #2
    ldp w2,w3,[x11]
    sub w3,w3,w2
    b FN(void_a64_state_virtualize)
8:  mov w0,#0
    ret
9:  mov w0,#-1
    ret

ENTRY FN(void_a64_state_virtualize)
    // Introduce an affine representation only after checking every live
    // row. Never assume an affine pattern from caller hints alone.
    cbz x0,9f
    ldr w8,[x0,#28]
    tbz w8,#30,9f
    ldp w8,w9,[x0]
    cmp w1,w9
    b.hs 9f
    umull x10,w8,w9
    ldr x11,[x0,#16]
    add x10,x11,x10,lsl #2
    add x10,x0,x10
    add x11,x0,x11
    umull x12,w1,w8
    add x11,x11,x12,lsl #2
    ldr w12,[x10,#4]
    add x13,x10,#8
    add x13,x13,w1,uxtw #3
    mov w14,#1
    lsl w14,w14,w1
    tst w12,w14
    b.eq 1f
    ldp w15,w16,[x13]
    cmp w15,w2
    b.ne 9f
    cmp w16,w3
    b.ne 9f
    b 5f
1:  ldr w15,[x0,#12]
    add x16,x0,#LIVE
    mov w17,#0
    cbz w15,4f
2:  ldrb w8,[x16,w17,uxtw]
    cbz w8,3f
    ldr w8,[x11,w17,uxtw #2]
    madd w9,w17,w3,w2
    cmp w8,w9
    b.ne 9f
3:  add w17,w17,#1
    cmp w17,w15
    b.lo 2b
4:  stp w2,w3,[x13]
    orr w12,w12,w14
    str w12,[x10,#4]
5:  mov w0,#0
    ret
9:  mov w0,#-1
    ret

ENTRY FN(void_a64_state_dump)
    cbz x0,9f
    cbz x1,9f
    mov x7,x30
    bl .Lmaterialize_all
    mov x30,x7
    stp x29,x30,[sp,#-128]!
    mov x29,sp
    stp x19,x20,[sp,#16]
    stp x21,x22,[sp,#32]
    stp x23,x24,[sp,#48]
    mov x19,x0
    mov x20,x1
    mov x21,x2
    mov w22,#0
    ldr w23,[x19,#12]
    ldr w24,[x19,#4]
    cbz w23,5f
1:  add x3,x19,#LIVE
    ldrb w4,[x3,w22,uxtw]
    cbz w4,4f
    ldr x3,[x19,#16]
    add x3,x19,x3
    add x3,x3,w22,uxtw #2
    ldr w4,[x19]
    lsl x4,x4,#2
    add x5,sp,#64
    mov w6,w24
2:  ldr w7,[x3]
    str w7,[x5],#4
    add x3,x3,x4
    subs w6,w6,#1
    b.ne 2b
    mov x0,x21
    mov w1,w22
    add x2,sp,#64
    mov w3,w24
    blr x20
    cbnz w0,6f
4:  add w22,w22,#1
    cmp w22,w23
    b.lo 1b
5:  mov w0,#0
6:  ldp x23,x24,[sp,#48]
    ldp x21,x22,[sp,#32]
    ldp x19,x20,[sp,#16]
    ldp x29,x30,[sp],#128
    ret
9:  mov w0,#-1
    ret


// MT19937 scalar reference. Twisting in place follows original recurrence.
ENTRY FN(void_a64_state_seed)
    mov w2,#624
    str w2,[x0]
    add x0,x0,#4
    str w1,[x0],#4
    mov w2,#1
    movz w3,#0x8965
    movk w3,#0x6c07,lsl #16
1:  eor w1,w1,w1,lsr #30
    madd w1,w1,w3,w2
    str w1,[x0],#4
    add w2,w2,#1
    cmp w2,#624
    b.lo 1b
    ret

ENTRY FN(void_a64_state_rand)
    ldr w1,[x0]
    add x2,x0,#4
    cmp w1,#624
    b.lo 4f
    mov w1,#0
    movz w9,#0xb0df
    movk w9,#0x9908,lsl #16
1:  add w3,w1,#1
    cmp w3,#624
    csel w3,w3,wzr,lo
    ldr w4,[x2,w1,uxtw #2]
    ldr w5,[x2,w3,uxtw #2]
    and w4,w4,#0x80000000
    and w6,w5,#0x7fffffff
    orr w4,w4,w6
    and w5,w5,#1
    neg w5,w5
    and w5,w5,w9
    add w6,w1,#397
    sub w7,w6,#624
    cmp w6,#624
    csel w6,w6,w7,lo
    ldr w7,[x2,w6,uxtw #2]
    eor w7,w7,w4,lsr #1
    eor w7,w7,w5
    str w7,[x2,w1,uxtw #2]
    add w1,w1,#1
    cmp w1,#624
    b.lo 1b
    mov w1,#0
4:  ldr w3,[x2,w1,uxtw #2]
    add w1,w1,#1
    str w1,[x0]
    eor w3,w3,w3,lsr #11
    movz w4,#0x5680
    movk w4,#0x9d2c,lsl #16
    and w5,w4,w3,lsl #7
    eor w3,w3,w5
    // mask EF C6 00 00 is not a logical immediate
    movz w4,#0xefc6,lsl #16
    and w5,w4,w3,lsl #15
    eor w3,w3,w5
    eor w0,w3,w3,lsr #18
    ret

ENTRY FN(void_a64_state_stream)
    cbz x3,8f
    cbz x0,9f
    cbz x2,9f
    stp x29,x30,[sp,#-48]!
    mov x29,sp
    stp x19,x20,[sp,#16]
    stp x21,x22,[sp,#32]
    mov x19,x0
    mov w20,w1
    mov x21,x2
    mov x22,x3
1:  ldp w1,w3,[x21],#8
    mov x0,x19
    mov w2,w20
    bl FN(void_a64_state_update)
    cbnz w0,2f
    subs x22,x22,#1
    b.ne 1b
2:  ldp x21,x22,[sp,#32]
    ldp x19,x20,[sp,#16]
    ldp x29,x30,[sp],#48
    ret
8:  mov w0,#0
    ret
9:  mov w0,#-1
    ret

ENTRY FN(void_a64_state_scatter)
    cbz x5,8f
    cbz x0,9f
    cbz x2,9f
    stp x29,x30,[sp,#-80]!
    mov x29,sp
    stp x19,x20,[sp,#16]
    stp x21,x22,[sp,#32]
    stp x23,x24,[sp,#48]
    str x25,[sp,#64]
    mov x19,x0
    mov w20,w1
    mov x21,x2
    mov w22,w3
    mov w23,w4
    mov x24,x5
1:  mov x0,x21
    bl FN(void_a64_state_rand)
    and w25,w0,w22
    mov x0,x21
    bl FN(void_a64_state_rand)
    and w3,w0,w23
    mov x0,x19
    mov w1,w25
    mov w2,w20
    bl FN(void_a64_state_update)
    cbnz w0,2f
    subs x24,x24,#1
    b.ne 1b
2:  ldr x25,[sp,#64]
    ldp x23,x24,[sp,#48]
    ldp x21,x22,[sp,#32]
    ldp x19,x20,[sp,#16]
    ldp x29,x30,[sp],#80
    ret
8:  mov w0,#0
    ret
9:  mov w0,#-1
    ret

ENTRY FN(void_a64_state_fold)
    cbz x0,9f
    cbz w1,9f
    cmp w1,#1,lsl #12
    b.hi 9f
    cmp w2,#1
    b.hi 9f
    cbz x4,1f
    cbz x3,9f
1:  mov w5,#0
    mov x6,#-1
2:  str x6,[x0,w5,uxtw #3]
    add w5,w5,#1
    cmp w5,w1
    b.lo 2b
    neg w2,w2
    cbz x4,5f
3:  ldp w5,w6,[x3],#8
    ldr w7,[x3],#4
    cmp w5,w1
    b.hs 9f
    cmn w7,#1
    b.eq 9f
    eor w6,w6,w2
    orr x6,x7,x6,lsl #32
    ldr x8,[x0,w5,uxtw #3]
    cmp x6,x8
    csel x6,x6,x8,lo
    str x6,[x0,w5,uxtw #3]
    subs x4,x4,#1
    b.ne 3b
5:  mov w0,#0
    ret
9:  mov w0,#-1
    ret
#if !defined(__APPLE__)
.section .note.GNU-stack,"",%progbits
#endif
