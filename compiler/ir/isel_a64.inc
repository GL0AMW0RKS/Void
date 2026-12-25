// AArch64 patterns for the allocated single-definition value IR.
.macro LinBegin name,frame
.p2align 2
#ifdef __APPLE__
.globl _\name
_\name:
#else
.globl \name
\name:
#endif
 stp x29,x30,[sp,#-16]!
 mov x16,#\frame
 sub sp,sp,x16
 mov x29,sp
.endm
.macro LinEnd frame
 mov sp,x29
 mov x16,#\frame
 add sp,sp,x16
 ldp x29,x30,[sp],#16
 ret
.endm
.macro LinMove d,s
 .ifnc \d,\s
 mov \d,\s
 .endif
.endm
.macro LinImm d,n
 movz \d,#((\n)&65535)
 .if (((\n)>>16)&65535)
 movk \d,#(((\n)>>16)&65535),lsl #16
 .endif
 .if (((\n)>>32)&65535)
 movk \d,#(((\n)>>32)&65535),lsl #32
 .endif
 .if (((\n)>>48)&65535)
 movk \d,#(((\n)>>48)&65535),lsl #48
 .endif
.endm
.macro LinReload d,off
 ldr \d,[x29,#\off]
.endm
.macro LinSpill s,off
 str \s,[x29,#\off]
.endm
.macro LinArg n,off
 ldr x\n,[x29,#\off]
.endm
.macro LinFArg n,off
 ldr d\n,[x29,#\off]
.endm
.macro LinItof d,s
 scvtf d0,\s
 fmov \d,d0
.endm
.macro LinFtoi d,s
 fmov d0,\s
 fcvtzs \d,d0
.endm
.macro LinFsqrt d,s
 fmov d0,\s
 fsqrt d0,d0
 fmov \d,d0
.endm
.macro LinFBin op,d,l,r
 fmov d0,\l
 fmov d1,\r
 .if \op==1
 fadd d0,d0,d1
 fmov \d,d0
 .elseif \op==2
 fsub d0,d0,d1
 fmov \d,d0
 .elseif \op==3
 fmul d0,d0,d1
 fmov \d,d0
 .elseif \op==4
 fdiv d0,d0,d1
 fmov \d,d0
 .elseif \op>=5 && \op<=10
 fcmp d0,d1
 .if \op==5
 cset \d,eq
 .elseif \op==6
 cset \d,ne
 .elseif \op==7
 cset \d,mi
 .elseif \op==8
 cset \d,ls
 .elseif \op==9
 cset \d,gt
 .else
 cset \d,ge
 .endif
 .endif
.endm
.macro LinBranch r,label,nonzero
 .if \nonzero
 cbnz \r,Lv\label
 .else
 cbz \r,Lv\label
 .endif
.endm
.macro LinBool d,s
 cmp \s,#0
 cset \d,ne
.endm
.macro LinWidth d,s,t
 LinMove x0,\s
 .if \t==20
 sxtb x0,w0
 .elseif \t==21
 sxth x0,w0
 .elseif \t==22
 sxtw x0,w0
 .elseif \t==23
 uxtb w0,w0
 .elseif \t==24
 uxth w0,w0
 .elseif \t==25
 mov w0,w0
 .endif
 LinMove \d,x0
.endm
.macro LinBinImm op,d,l,r
 .if \op==1
 add \d,\l,#\r
 .elseif \op==2
 sub \d,\l,#\r
 .elseif \op==15
 lsl \d,\l,#\r
 .elseif \op==16
 asr \d,\l,#\r
 .endif
.endm
.macro LinBin op,d,l,r
 .if \op==1
 add \d,\l,\r
 .elseif \op==2
 sub \d,\l,\r
 .elseif \op==3
 mul \d,\l,\r
 .elseif \op==4
 cbnz \r,1f
 brk #0
1: sdiv \d,\l,\r
 .elseif \op>=5 && \op<=10
 cmp \l,\r
 .if \op==5
 cset \d,eq
 .elseif \op==6
 cset \d,ne
 .elseif \op==7
 cset \d,lt
 .elseif \op==8
 cset \d,le
 .elseif \op==9
 cset \d,gt
 .else
 cset \d,ge
 .endif
 .elseif \op==11
 cbnz \r,1f
 brk #0
1: sdiv x16,\l,\r
 msub \d,x16,\r,\l
 .elseif \op==12
 and \d,\l,\r
 .elseif \op==13
 orr \d,\l,\r
 .elseif \op==14
 eor \d,\l,\r
 .elseif \op==15
 lsl \d,\l,\r
 .elseif \op==16
 asr \d,\l,\r
 .endif
.endm
.macro LinUBin op,d,l,r
 .if \op==4
 cbnz \r,1f
 brk #0
1: udiv \d,\l,\r
 .elseif \op==11
 cbnz \r,1f
 brk #0
1: udiv x16,\l,\r
 msub \d,x16,\r,\l
 .elseif \op==16
 lsr \d,\l,\r
 .elseif \op>=7 && \op<=10
 cmp \l,\r
 .if \op==7
 cset \d,lo
 .elseif \op==8
 cset \d,ls
 .elseif \op==9
 cset \d,hi
 .else
 cset \d,hs
 .endif
 .endif
.endm
.macro LinMemLoad d,p,sz
 .if \sz==8
 ldr \d,[\p]
 .else
 .if \sz==1
 ldrb w0,[\p]
 .elseif \sz==2
 ldrh w0,[\p]
 .else
 ldr w0,[\p]
 .endif
 LinMove \d,x0
 .endif
.endm
.macro LinMemStore p,v,sz
 .if \sz==8
 str \v,[\p]
 .else
 LinMove x0,\v
 strb w0,[\p]
 .endif
.endm
.macro LinGaddr d,off
#ifdef __APPLE__
 adrp x16,Lglobals@PAGE
 add x16,x16,Lglobals@PAGEOFF
#else
 adrp x16,Lglobals
 add x16,x16,:lo12:Lglobals
#endif
 LinImm x17,\off
 add \d,x16,x17
.endm
.macro LinGload d,off
 LinGaddr x16,\off
 ldr \d,[x16]
.endm
.macro LinGstore s,off
 LinGaddr x16,\off
 str \s,[x16]
.endm
.macro LinString d,off
#ifdef __APPLE__
 adrp x16,Lstrings@PAGE
 add x16,x16,Lstrings@PAGEOFF
#else
 adrp x16,Lstrings
 add x16,x16,:lo12:Lstrings
#endif
 LinImm x17,\off
 add \d,x16,x17
.endm
.macro LinAddr d,off
 add \d,x29,#\off
.endm
.macro LinVecGet
 ldr x16,[x0]
 cmp x1,x16
 b.lo 1f
 brk #1
1: ldr x16,[x0,#16]
 ldr x0,[x16,x1,lsl #3]
.endm
.macro LinVecSet
 ldr x16,[x0,#8]
 cmp x1,x16
 b.lo 1f
 brk #1
1: ldr x16,[x0]
 cmp x1,x16
 b.lo 2f
 add x16,x1,#1
 str x16,[x0]
2: ldr x16,[x0,#16]
 str x2,[x16,x1,lsl #3]
.endm
.macro LinVecPush
 ldp x16,x17,[x0]
 cmp x16,x17
 b.eq 1f
 ldr x17,[x0,#16]
 str x1,[x17,x16,lsl #3]
 add x16,x16,#1
 str x16,[x0]
 mov x0,x16
 b 2f
1: Vcall voidrt_push,0,0
2:
.endm
.macro LinVecLength
 ldr x0,[x0]
.endm
.macro LinVecGetB
 ldr x16,[x0]
 cmp x1,x16
 b.lo 1f
 brk #1
1: ldr x16,[x0,#16]
 ldrb w0,[x16,x1]
.endm
.macro LinVecSetB
 ldr x16,[x0,#8]
 cmp x1,x16
 b.lo 1f
 brk #1
1: ldr x16,[x0]
 cmp x1,x16
 b.lo 2f
 add x16,x1,#1
 str x16,[x0]
2: ldr x16,[x0,#16]
 strb w2,[x16,x1]
.endm
.macro LinVecPushB
 ldp x16,x17,[x0]
 cmp x16,x17
 b.eq 1f
 ldr x17,[x0,#16]
 strb w1,[x17,x16]
 add x16,x16,#1
 str x16,[x0]
 mov x0,x16
 b 2f
1: Vcall voidrt_push_u8,0,0
2:
.endm
// Four independent 128-bit accumulators, 8 induction values per iteration.
.macro LinVecImm d,n
 LinImm x6,\n
 dup v\d\().2d,x6
.endm
.macro LinVecIndex d
 mov v\d\().16b,v0.16b
.endm
.macro LinVecBin op,d,r
 .if \op==1
 add v\d\().2d,v\d\().2d,v\r\().2d
 .elseif \op==2
 sub v\d\().2d,v\d\().2d,v\r\().2d
 .elseif \op==3
 xtn v28.2s,v\d\().2d
 xtn v29.2s,v\r\().2d
 shrn v30.2s,v\d\().2d,#32
 shrn v31.2s,v\r\().2d,#32
 umull v26.2d,v28.2s,v29.2s
 umull v27.2d,v30.2s,v29.2s
 umlal v27.2d,v28.2s,v31.2s
 shl v27.2d,v27.2d,#32
 add v\d\().2d,v26.2d,v27.2d
 .elseif \op==30
 cmgt v31.2d,v\d\().2d,v\r\().2d
 bsl v31.16b,v\r\().16b,v\d\().16b
 mov v\d\().16b,v31.16b
 .elseif \op==31
 cmgt v31.2d,v\d\().2d,v\r\().2d
 bsl v31.16b,v\d\().16b,v\r\().16b
 mov v\d\().16b,v31.16b
 .elseif \op==12
 and v\d\().16b,v\d\().16b,v\r\().16b
 .elseif \op==13
 orr v\d\().16b,v\d\().16b,v\r\().16b
 .elseif \op==14
 eor v\d\().16b,v\d\().16b,v\r\().16b
 .endif
.endm
.macro LinVecShift op,d,n
 .if \n!=0
 .if \op==15
 shl v\d\().2d,v\d\().2d,#\n
 .else
 sshr v\d\().2d,v\d\().2d,#\n
 .endif
 .endif
.endm
.macro LinRedInit off,op
 LinReload x1,\off
 LinReload x2,(\off+8)
 LinReload x4,(\off+16)
 .if \op==12
 movi v16.16b,#255
 .elseif \op==3
 LinVecImm 16,1
 .elseif \op==30
 LinVecImm 16,0x7fffffffffffffff
 .elseif \op==31
 LinVecImm 16,0x8000000000000000
 .else
 movi v16.16b,#0
 .endif
 mov v17.16b,v16.16b
 mov v18.16b,v16.16b
 mov v19.16b,v16.16b
.endm
.macro LinRedHead header,tail
Lv\header:
 cmp x1,x2
 b.ge Lv\tail
 sub x5,x2,x1
 cmp x5,#8
 b.lo Lv\tail
.endm
.macro LinRedIndex off
 add x3,x1,#\off
 dup v0.2d,x3
 add x3,x3,#1
 ins v0.d[1],x3
 sub x3,x3,#1
.endm
.macro LinRedAcc lane,op
 .if \lane==0
 LinVecBin \op,16,1
 .elseif \lane==1
 LinVecBin \op,17,1
 .elseif \lane==2
 LinVecBin \op,18,1
 .else
 LinVecBin \op,19,1
 .endif
.endm
.macro LinRedNext header
 add x1,x1,#8
 b Lv\header
.endm
.macro LinRedScalar op
 .if \op==1
 add x4,x4,x5
 .elseif \op==3
 mul x4,x4,x5
 .elseif \op==30
 cmp x4,x5
 csel x4,x4,x5,le
 .elseif \op==31
 cmp x4,x5
 csel x4,x4,x5,ge
 .elseif \op==12
 and x4,x4,x5
 .elseif \op==13
 orr x4,x4,x5
 .else
 eor x4,x4,x5
 .endif
.endm
.macro LinRedTailInit tail,op
Lv\tail:
 LinVecBin \op,16,17
 LinVecBin \op,18,19
 LinVecBin \op,16,18
 ext v17.16b,v16.16b,v16.16b,#8
 LinVecBin \op,16,17
 umov x5,v16.d[0]
 LinRedScalar \op
.endm
.macro LinRedTailHead remain,done
Lv\remain:
 cmp x1,x2
 b.ge Lv\done
.endm
.macro LinRedTailAcc op,remain
 umov x5,v1.d[0]
 LinRedScalar \op
 add x1,x1,#1
 b Lv\remain
.endm
.macro LinRedEnd done,off
Lv\done:
 LinSpill x4,\off
 LinSpill x1,(\off+8)
.endm
.macro LinStridedFill off
 LinReload x1,\off
 LinReload x2,(\off+8)
 LinReload x3,(\off+16)
 LinReload x4,(\off+32)
 add x5,x3,x3
 add x6,x5,x3
 cmp x2,x6
 b.lo 2f
 sub x7,x2,x6
1:
 cmp x1,x7
 b.hi 2f
 str x4,[x1]
 str x4,[x1,x3]
 str x4,[x1,x5]
 str x4,[x1,x6]
 add x1,x1,x3,lsl #2
 b 1b
2:
 cmp x1,x2
 b.hi 3f
 str x4,[x1]
 add x1,x1,x3
 b 2b
3:
 mov x0,x1
.endm
.macro LinVecCountEq off,isne
 LinReload x1,\off
 LinReload x2,(\off+8)
 LinReload x3,(\off+16)
 mov x4,x2
 dup v0.2d,x3
 movi v16.2d,#0
 movi v17.2d,#0
 movi v18.2d,#0
 movi v19.2d,#0
1:
 cmp x2,#8
 b.lo 2f
 ldp q1,q2,[x1]
 ldp q3,q4,[x1,#32]
 add x1,x1,#64
 cmeq v1.2d,v1.2d,v0.2d
 cmeq v2.2d,v2.2d,v0.2d
 cmeq v3.2d,v3.2d,v0.2d
 cmeq v4.2d,v4.2d,v0.2d
 sub v16.2d,v16.2d,v1.2d
 sub v17.2d,v17.2d,v2.2d
 sub v18.2d,v18.2d,v3.2d
 sub v19.2d,v19.2d,v4.2d
 sub x2,x2,#8
 b 1b
2:
 add v16.2d,v16.2d,v17.2d
 add v18.2d,v18.2d,v19.2d
 add v16.2d,v16.2d,v18.2d
 addp d16,v16.2d
 fmov x0,d16
3:
 cbz x2,4f
 ldr x5,[x1],#8
 cmp x5,x3
 cinc x0,x0,eq
 sub x2,x2,#1
 b 3b
4:
 .if \isne
 sub x0,x4,x0
 .endif
.endm
.macro LinStridedFillB off
 LinReload x1,\off
 LinReload x2,(\off+8)
 LinReload x3,(\off+16)
 LinReload x4,(\off+32)
 cmp x3,#2
 b.ne 10f
 and x4,x4,#0xff
 orr x8,x4,x4,lsl #16
 orr x8,x8,x8,lsl #32
 movz x9,#0xff00
 movk x9,#0xff00,lsl #16
 movk x9,#0xff00,lsl #32
 movk x9,#0xff00,lsl #48
 sub x7,x2,#7
11:
 cmp x1,x7
 b.hi 2f
 ldr x10,[x1]
 and x10,x10,x9
 orr x10,x10,x8
 str x10,[x1],#8
 b 11b
10:
 add x5,x3,x3
 add x6,x5,x3
 cmp x2,x6
 b.lo 2f
 sub x7,x2,x6
1:
 cmp x1,x7
 b.hi 2f
 strb w4,[x1]
 strb w4,[x1,x3]
 strb w4,[x1,x5]
 strb w4,[x1,x6]
 add x1,x1,x3,lsl #2
 b 1b
2:
 cmp x1,x2
 b.hi 3f
 strb w4,[x1]
 add x1,x1,x3
 b 2b
3:
 mov x0,x1
.endm
.macro LinVecCountEqB off,isne
 LinReload x1,\off
 LinReload x2,(\off+8)
 LinReload x3,(\off+16)
 mov x4,x2
 mov x0,#0
 cmp x3,#255
 b.hi 4f
 dup v0.16b,w3
 movi v16.2d,#0
1:
 cmp x2,#64
 b.lo 2f
 ldp q1,q2,[x1]
 ldp q3,q4,[x1,#32]
 add x1,x1,#64
 cmeq v1.16b,v1.16b,v0.16b
 cmeq v2.16b,v2.16b,v0.16b
 cmeq v3.16b,v3.16b,v0.16b
 cmeq v4.16b,v4.16b,v0.16b
 add v1.16b,v1.16b,v2.16b
 add v3.16b,v3.16b,v4.16b
 add v1.16b,v1.16b,v3.16b
 neg v1.16b,v1.16b
 uaddlp v1.8h,v1.16b
 uadalp v16.4s,v1.8h
 sub x2,x2,#64
 b 1b
2:
 uaddlv d16,v16.4s
 fmov x0,d16
3:
 cbz x2,4f
 ldrb w5,[x1],#1
 cmp x5,x3
 cinc x0,x0,eq
 sub x2,x2,#1
 b 3b
4:
 .if \isne
 sub x0,x4,x0
 .endif
.endm

.macro LinRedArray off
 LinReload x7,\off
 ldr x7,[x7,#16]
.endm
.macro LinRedCapture off
 LinReload x6,\off
 dup v7.2d,x6
.endm
.macro LinVecCapture d
 mov v\d\().16b,v7.16b
.endm
.macro LinVecLoad d
 add x6,x7,x3,lsl #3
 ldr q\d,[x6]
.endm
.macro LinVecLoadTail d
 ldr x6,[x7,x3,lsl #3]
 dup v\d\().2d,x6
.endm
