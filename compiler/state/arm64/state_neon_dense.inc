// Inline native AArch64 dense physical grouped lexicographic reduction.
// Contract at call site: x0=table (live count at +24), x4=group,
// x5=score, x6=tie pointers (bit 0 marks virtual), w2=group requested,
// w7=0 for min or UINT32_MAX for max, w11=high-water, w13=0, x12=-1.
// On fallback, x12 and w13 are not changed. x3 may be clobbered.
// On success x12 is normalized score:tie packed key, or UINT64_MAX for
// an empty group. The cache epilogue can consume it unchanged.
// Preserves x0,x1,x2,x4..x11,x16,x17. Clobbers x3,x12..x15,v0..v7,v16..v18.
// The proof live==high-water relies on table invariants: live slots are
// all strictly below high-water, and live count is exact. All columns must
// be physical, not stale values under virtual descriptors. Vector filtering
// supports mixed groups as well as a single group, and tie-breaking exactly
// matches scalar unsigned packed key comparison.
.macro STATE_NEON_DENSE_QUERY fallback, done
    cmp w11,#4
    b.lo \fallback
    ldr w3,[x0,#24]
    cmp w3,w11
    b.ne \fallback
    orr x3,x4,x5
    orr x3,x3,x6
    tbnz x3,#0,\fallback
    movi v0.16b,#255
    movi v1.16b,#255
    dup v2.4s,w2
    dup v3.4s,w7
.Lneon_dense_vec\@:
    lsl x3,x13,#2
    ldr q4,[x4,x3]
    ldr q5,[x5,x3]
    ldr q6,[x6,x3]
    cmeq v7.4s,v4.4s,v2.4s
    eor v5.16b,v5.16b,v3.16b
    cmhi v16.4s,v0.4s,v5.4s
    cmeq v17.4s,v0.4s,v5.4s
    cmhi v18.4s,v1.4s,v6.4s
    and v17.16b,v17.16b,v18.16b
    orr v16.16b,v16.16b,v17.16b
    and v16.16b,v16.16b,v7.16b
    bit v0.16b,v5.16b,v16.16b
    bit v1.16b,v6.16b,v16.16b
    add w13,w13,#4
    sub w3,w11,w13
    cmp w3,#4
    b.hs .Lneon_dense_vec\@
    // Choose minimum score across lanes; mask other lanes' ties out.
    uminv s4,v0.4s
    dup v5.4s,v4.s[0]
    cmeq v7.4s,v0.4s,v5.4s
    orn v1.16b,v1.16b,v7.16b
    uminv s1,v1.4s
    umov w14,v4.s[0]
    umov w15,v1.s[0]
    orr x12,x15,x14,lsl #32
    cmp w13,w11
    b.hs \done
.Lneon_dense_tail\@:
    ldr w14,[x4,w13,uxtw #2]
    cmp w14,w2
    b.ne .Lneon_dense_next\@
    ldr w14,[x5,w13,uxtw #2]
    eor w14,w14,w7
    ldr w15,[x6,w13,uxtw #2]
    orr x14,x15,x14,lsl #32
    cmp x14,x12
    csel x12,x14,x12,lo
.Lneon_dense_next\@:
    add w13,w13,#1
    cmp w13,w11
    b.lo .Lneon_dense_tail\@
    b \done
.endm
