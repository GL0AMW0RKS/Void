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
.macro LinFRet
 fmov d0,x0
.endm
.macro LinFRes
 fmov x0,d0
.endm
.macro LinFMove d,s
 .ifnc \d,\s
 fmov \d,\s
 .endif
.endm
.macro LinFReload d,off
 .if \off < 32760
 ldr \d,[x29,#\off]
 .else
 LinImm x16,\off
 add x16,x29,x16
 ldr \d,[x16]
 .endif
.endm
.macro LinFSpill s,off
 .if \off < 32760
 str \s,[x29,#\off]
 .else
 LinImm x16,\off
 add x16,x29,x16
 str \s,[x16]
 .endif
.endm
.macro LinGtoF d,s
 fmov \d,\s
.endm
.macro LinFtoG d,s
 fmov \d,\s
.endm
.macro LinFImm d,n
 .if \n==0
 fmov \d,xzr
 .else
 LinImm x16,\n
 fmov \d,x16
 .endif
.endm
.macro LinFGload d,off
 LinGaddr x16,\off
 ldr \d,[x16]
.endm
.macro LinFGstore s,off
 LinGaddr x16,\off
 str \s,[x16]
.endm
.macro LinFRegItof d,s
 scvtf \d,\s
.endm
.macro LinFRegFtoi d,s
 fcvtzs \d,\s
.endm
.macro LinFRegSqrt d,s
 fsqrt \d,\s
.endm
.macro LinFRegBin op,d,l,r
 .if \op==1
 fadd \d,\l,\r
 .elseif \op==2
 fsub \d,\l,\r
 .elseif \op==3
 fmul \d,\l,\r
 .elseif \op==4
 fdiv \d,\l,\r
 .elseif \op>=5 && \op<=10
 fcmp \l,\r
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
.macro LinFMAdd d,a,b,c
 fmadd \d,\a,\b,\c
.endm
.macro LinMAdd d,a,b,c
 madd \d,\a,\b,\c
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
.macro LinCmpBranch op,l,r,label,nonzero
 cmp \l,\r
 .if \op==5
  .if \nonzero
   b.eq Lv\label
  .else
   b.ne Lv\label
  .endif
 .elseif \op==6
  .if \nonzero
   b.ne Lv\label
  .else
   b.eq Lv\label
  .endif
 .elseif \op==7
  .if \nonzero
   b.lt Lv\label
  .else
   b.ge Lv\label
  .endif
 .elseif \op==8
  .if \nonzero
   b.le Lv\label
  .else
   b.gt Lv\label
  .endif
 .elseif \op==9
  .if \nonzero
   b.gt Lv\label
  .else
   b.le Lv\label
  .endif
 .else
  .if \nonzero
   b.ge Lv\label
  .else
   b.lt Lv\label
  .endif
 .endif
.endm
.macro LinCmpImmBranch op,l,imm,label,nonzero
 cmp \l,#\imm
 .if \op==5
  .if \nonzero
   b.eq Lv\label
  .else
   b.ne Lv\label
  .endif
 .elseif \op==6
  .if \nonzero
   b.ne Lv\label
  .else
   b.eq Lv\label
  .endif
 .elseif \op==7
  .if \nonzero
   b.lt Lv\label
  .else
   b.ge Lv\label
  .endif
 .elseif \op==8
  .if \nonzero
   b.le Lv\label
  .else
   b.gt Lv\label
  .endif
 .elseif \op==9
  .if \nonzero
   b.gt Lv\label
  .else
   b.le Lv\label
  .endif
 .else
  .if \nonzero
   b.ge Lv\label
  .else
   b.lt Lv\label
  .endif
 .endif
.endm
.macro LinFCmpBranch op,l,r,label,nonzero
 fcmp \l,\r
 .if \op==5
  .if \nonzero
   b.eq Lv\label
  .else
   b.ne Lv\label
  .endif
 .elseif \op==6
  .if \nonzero
   b.ne Lv\label
  .else
   b.eq Lv\label
  .endif
 .elseif \op==7
  .if \nonzero
   b.mi Lv\label
  .else
   b.pl Lv\label
  .endif
 .elseif \op==8
  .if \nonzero
   b.ls Lv\label
  .else
   b.hi Lv\label
  .endif
 .elseif \op==9
  .if \nonzero
   b.gt Lv\label
  .else
   b.le Lv\label
  .endif
 .else
  .if \nonzero
   b.ge Lv\label
  .else
   b.lt Lv\label
  .endif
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
.macro LinVecGet1
 ldr x16,[x0]
 cmp x1,x16
 b.lo 1f
 brk #1
1: ldr x16,[x0,#16]
 lsr x17,x1,#6
 ldr x0,[x16,x17,lsl #3]
 lsr x0,x0,x1
 and x0,x0,#1
.endm
.macro LinVecSet1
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
 lsr x17,x1,#6
 ldr x3,[x16,x17,lsl #3]
 mov x4,#1
 lsl x4,x4,x1
 cbz x2,3f
 orr x3,x3,x4
 b 4f
3: bic x3,x3,x4
4: str x3,[x16,x17,lsl #3]
.endm
.macro LinVecPush1
 ldp x16,x17,[x0]
 cmp x16,x17
 b.eq 1f
 ldr x17,[x0,#16]
 lsr x3,x16,#6
 ldr x4,[x17,x3,lsl #3]
 mov x5,#1
 lsl x5,x5,x16
 cbz x1,3f
 orr x4,x4,x5
 b 4f
3: bic x4,x4,x5
4: str x4,[x17,x3,lsl #3]
 add x16,x16,#1
 str x16,[x0]
 mov x0,x16
 b 2f
1: Vcall voidrt_push_u1,0,0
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
 .elseif \op==41
 fadd v\d\().2d,v\d\().2d,v\r\().2d
 .elseif \op==42
 fsub v\d\().2d,v\d\().2d,v\r\().2d
 .elseif \op==43
 fmul v\d\().2d,v\d\().2d,v\r\().2d
 .elseif \op==44
 fdiv v\d\().2d,v\d\().2d,v\r\().2d
 .endif
.endm
.macro LinVecItof d
 scvtf v\d\().2d,v\d\().2d
.endm
.macro LinVecSqrt d
 fsqrt v\d\().2d,v\d\().2d
.endm
.macro LinVecRsqrt d
 frsqrte v27.2d,v\d\().2d
 fmul v29.2d,v\d\().2d,v27.2d
 frsqrts v29.2d,v29.2d,v27.2d
 fmul v28.2d,v27.2d,v29.2d
 fmul v29.2d,v\d\().2d,v28.2d
 frsqrts v29.2d,v29.2d,v28.2d
 fmul v28.2d,v28.2d,v29.2d
 fmul v29.2d,v\d\().2d,v28.2d
 frsqrts v29.2d,v29.2d,v28.2d
 fmul v28.2d,v28.2d,v29.2d
 fcmeq v\d\().2d,v\d\().2d,#0.0
 bsl v\d\().16b,v27.16b,v28.16b
.endm
.macro LinVecItof2 d,s
 scvtf v\d\().2d,v\s\().2d
.endm
.macro LinVecSqrt2 d,s
 fsqrt v\d\().2d,v\s\().2d
.endm
.macro LinVecBin3 op,d,l,r
 .if \op==1
 add v\d\().2d,v\l\().2d,v\r\().2d
 .elseif \op==2
 sub v\d\().2d,v\l\().2d,v\r\().2d
 .elseif \op==3
 xtn v28.2s,v\l\().2d
 xtn v29.2s,v\r\().2d
 shrn v30.2s,v\l\().2d,#32
 shrn v31.2s,v\r\().2d,#32
 umull v26.2d,v28.2s,v29.2s
 umull v27.2d,v30.2s,v29.2s
 umlal v27.2d,v28.2s,v31.2s
 shl v27.2d,v27.2d,#32
 add v\d\().2d,v26.2d,v27.2d
 .elseif \op==12
 and v\d\().16b,v\l\().16b,v\r\().16b
 .elseif \op==13
 orr v\d\().16b,v\l\().16b,v\r\().16b
 .elseif \op==14
 eor v\d\().16b,v\l\().16b,v\r\().16b
 .elseif \op==41
 fadd v\d\().2d,v\l\().2d,v\r\().2d
 .elseif \op==42
 fsub v\d\().2d,v\l\().2d,v\r\().2d
 .elseif \op==43
 fmul v\d\().2d,v\l\().2d,v\r\().2d
 .elseif \op==44
 fdiv v\d\().2d,v\l\().2d,v\r\().2d
 .endif
.endm
.macro LinVecShift3 op,d,s,n
 .if \n==0
  .if \d!=\s
  mov v\d\().16b,v\s\().16b
  .endif
 .elseif \op==15
 shl v\d\().2d,v\s\().2d,#\n
 .else
 sshr v\d\().2d,v\s\().2d,#\n
 .endif
.endm
.macro LinVecFMAdd d,a,b,c
 .if \d!=\c
 mov v\d\().16b,v\c\().16b
 .endif
 fmla v\d\().2d,v\a\().2d,v\b\().2d
.endm
.macro LinRedCapReg dst,off
 LinReload x6,\off
 dup v\dst\().2d,x6
.endm
.macro LinRedAccReg lane,op,src
 .if \lane==0
 LinVecBin \op,16,\src
 .elseif \lane==1
 LinVecBin \op,17,\src
 .elseif \lane==2
 LinVecBin \op,18,\src
 .else
 LinVecBin \op,19,\src
 .endif
.endm
.macro LinRedTailAccReg op,remain,src
 umov x5,v\src\().d[0]
 LinRedScalar \op
 add x1,x1,#1
 add v20.2d,v20.2d,v21.2d
 b Lv\remain
.endm
.macro LinVecMove d,s
 .if \d!=\s
 mov v\d\().16b,v\s\().16b
 .endif
.endm
.macro LinVecFCmp op,d,l,r
 .if \op==5
 fcmeq v\d\().2d,v\l\().2d,v\r\().2d
 .elseif \op==6
 fcmeq v\d\().2d,v\l\().2d,v\r\().2d
 not v\d\().16b,v\d\().16b
 .elseif \op==7
 fcmgt v\d\().2d,v\r\().2d,v\l\().2d
 .elseif \op==8
 fcmge v\d\().2d,v\r\().2d,v\l\().2d
 .elseif \op==9
 fcmgt v\d\().2d,v\l\().2d,v\r\().2d
 .else
 fcmge v\d\().2d,v\l\().2d,v\r\().2d
 .endif
.endm
.macro LinSpmdHead base,outer_lbl,done_lbl
 LinReload x1,\base
 LinReload x2,(\base+8)
 LinReload x3,(\base+16)
 LinReload x4,(\base+24)
 cmp x3,#0
 b.le Lv\done_lbl
Lv\outer_lbl:
 cmp x1,x2
 b.ge Lv\done_lbl
 sub x6,x2,x1
 cmp x6,#4
 b.lo Lv\done_lbl
 dup v22.2d,x1
 add x6,x1,#1
 ins v22.d[1],x6
 add x6,x1,#2
 dup v26.2d,x6
 add x6,x1,#3
 ins v26.d[1],x6
.endm
.macro LinSpmdInnerInit inner_lbl
 movi v0.16b,#255
 movi v1.16b,#255
 movi v2.2d,#0
 movi v3.2d,#0
 mov x5,x3
Lv\inner_lbl:
.endm
.macro LinSpmdBreak fop,lA,rA,lB,rB,exit_lbl
 LinVecFCmp \fop,30,\lA,\rA
 LinVecFCmp \fop,31,\lB,\rB
 bic v0.16b,v0.16b,v30.16b
 bic v1.16b,v1.16b,v31.16b
 orr v30.16b,v0.16b,v1.16b
 umaxp v30.4s,v30.4s,v30.4s
 fmov x6,d30
 cbz x6,Lv\exit_lbl
 sub v2.2d,v2.2d,v0.2d
 sub v3.2d,v3.2d,v1.2d
.endm
.macro LinSpmdInnerEnd inner_lbl,exit_lbl,outer_lbl,done_lbl,base
 subs x5,x5,#1
 b.ne Lv\inner_lbl
Lv\exit_lbl:
 add v2.2d,v2.2d,v3.2d
 addp d2,v2.2d
 fmov x6,d2
 add x4,x4,x6
 add x1,x1,#4
 b Lv\outer_lbl
Lv\done_lbl:
 LinSpill x1,\base
 LinSpill x4,(\base+24)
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
 .elseif \op==43
 LinVecImm 16,0x3ff0000000000000
 .else
 movi v16.16b,#0
 .endif
 mov v17.16b,v16.16b
 mov v18.16b,v16.16b
 mov v19.16b,v16.16b
 dup v20.2d,x1
 add x5,x1,#1
 ins v20.d[1],x5
 mov x5,#2
 dup v21.2d,x5
 mov x5,#8
 dup v22.2d,x5
.endm
.macro LinStoreInit off
 LinReload x1,\off
 LinReload x2,(\off+8)
 LinReload x4,(\off+16)
 dup v20.2d,x1
 add x5,x1,#1
 ins v20.d[1],x5
 mov x5,#2
 dup v21.2d,x5
 mov x5,#8
 dup v22.2d,x5
.endm
.macro LinStoreLane
 add x6,x4,x3,lsl #3
 str q1,[x6]
.endm
.macro LinStoreTailInit tail
Lv\tail:
 mov x5,#1
 dup v21.2d,x5
.endm
.macro LinStoreTailAcc remain
 str d1,[x4,x1,lsl #3]
 add x1,x1,#1
 add v20.2d,v20.2d,v21.2d
 b Lv\remain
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
 .if \off==0
 mov v0.16b,v20.16b
 .else
 add v0.2d,v0.2d,v21.2d
 .endif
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
 add v20.2d,v20.2d,v22.2d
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
 .elseif \op==41
 fmov d0,x4
 fmov d1,x5
 fadd d0,d0,d1
 fmov x4,d0
 .elseif \op==43
 fmov d0,x4
 fmov d1,x5
 fmul d0,d0,d1
 fmov x4,d0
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
 mov x5,#1
 dup v21.2d,x5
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
 add v20.2d,v20.2d,v21.2d
 b Lv\remain
.endm
.macro LinRedEnd done,off
Lv\done:
 LinSpill x4,\off
 LinSpill x1,(\off+8)
.endm
.macro LinVecDot off,mode
 LinReload x1,\off
 LinReload x2,(\off+8)
 LinReload x3,(\off+16)
 .if \mode==0
 LinReload x0,(\off+32)
 mov x5,#0
 mov x6,#0
 mov x7,#0
1:
 cmp x2,#4
 b.lo 2f
 ldp x8,x9,[x1]
 ldp x10,x11,[x1,#16]
 add x1,x1,#32
 ldp x12,x13,[x3]
 ldp x14,x15,[x3,#16]
 add x3,x3,#32
 madd x0,x8,x12,x0
 madd x5,x9,x13,x5
 madd x6,x10,x14,x6
 madd x7,x11,x15,x7
 sub x2,x2,#4
 b 1b
2:
 add x0,x0,x5
 add x6,x6,x7
 add x0,x0,x6
3:
 cbz x2,4f
 ldr x8,[x1],#8
 ldr x9,[x3],#8
 madd x0,x8,x9,x0
 sub x2,x2,#1
 b 3b
4:
 .else
 LinReload x4,(\off+32)
 movi v16.2d,#0
 movi v17.2d,#0
 movi v18.2d,#0
 movi v19.2d,#0
 fmov d16,x4
1:
 cmp x2,#8
 b.lo 2f
 ldp q0,q1,[x1]
 ldp q2,q3,[x1,#32]
 add x1,x1,#64
 ldp q4,q5,[x3]
 ldp q6,q7,[x3,#32]
 add x3,x3,#64
 scvtf v0.2d,v0.2d
 scvtf v1.2d,v1.2d
 scvtf v2.2d,v2.2d
 scvtf v3.2d,v3.2d
 scvtf v4.2d,v4.2d
 scvtf v5.2d,v5.2d
 scvtf v6.2d,v6.2d
 scvtf v7.2d,v7.2d
 fmla v16.2d,v0.2d,v4.2d
 fmla v17.2d,v1.2d,v5.2d
 fmla v18.2d,v2.2d,v6.2d
 fmla v19.2d,v3.2d,v7.2d
 sub x2,x2,#8
 b 1b
2:
 fadd v16.2d,v16.2d,v17.2d
 fadd v18.2d,v18.2d,v19.2d
 fadd v16.2d,v16.2d,v18.2d
 faddp d16,v16.2d
3:
 cbz x2,4f
 ldr x8,[x1],#8
 ldr x9,[x3],#8
 scvtf d0,x8
 scvtf d1,x9
 fmadd d16,d0,d1,d16
 sub x2,x2,#1
 b 3b
4:
 fmov x0,d16
 .endif
.endm
.macro LinVecMap off,mode
 LinReload x1,\off
 LinReload x2,(\off+8)
 LinReload x3,(\off+16)
 .if \mode<=4
 LinReload x4,(\off+24)
1:
 cmp x2,#8
 b.lo 2f
 ldp q0,q1,[x3]
 ldp q2,q3,[x3,#32]
 add x3,x3,#64
 ldp q4,q5,[x4]
 ldp q6,q7,[x4,#32]
 add x4,x4,#64
 .if \mode==0
 add v0.2d,v0.2d,v4.2d
 add v1.2d,v1.2d,v5.2d
 add v2.2d,v2.2d,v6.2d
 add v3.2d,v3.2d,v7.2d
 .elseif \mode==1
 sub v0.2d,v0.2d,v4.2d
 sub v1.2d,v1.2d,v5.2d
 sub v2.2d,v2.2d,v6.2d
 sub v3.2d,v3.2d,v7.2d
 .elseif \mode==2
 and v0.16b,v0.16b,v4.16b
 and v1.16b,v1.16b,v5.16b
 and v2.16b,v2.16b,v6.16b
 and v3.16b,v3.16b,v7.16b
 .elseif \mode==3
 orr v0.16b,v0.16b,v4.16b
 orr v1.16b,v1.16b,v5.16b
 orr v2.16b,v2.16b,v6.16b
 orr v3.16b,v3.16b,v7.16b
 .else
 eor v0.16b,v0.16b,v4.16b
 eor v1.16b,v1.16b,v5.16b
 eor v2.16b,v2.16b,v6.16b
 eor v3.16b,v3.16b,v7.16b
 .endif
 stp q0,q1,[x1]
 stp q2,q3,[x1,#32]
 add x1,x1,#64
 sub x2,x2,#8
 b 1b
2:
 cbz x2,3f
 ldr x8,[x3],#8
 ldr x9,[x4],#8
 .if \mode==0
 add x8,x8,x9
 .elseif \mode==1
 sub x8,x8,x9
 .elseif \mode==2
 and x8,x8,x9
 .elseif \mode==3
 orr x8,x8,x9
 .else
 eor x8,x8,x9
 .endif
 str x8,[x1],#8
 sub x2,x2,#1
 b 2b
3:
 .elseif \mode==5 || \mode==6
 LinReload x4,(\off+24)
 .if \mode==6
 LinReload x5,(\off+32)
 .endif
1:
 cmp x2,#4
 b.lo 2f
 ldp x8,x9,[x3]
 ldp x10,x11,[x3,#16]
 add x3,x3,#32
 ldp x12,x13,[x4]
 ldp x14,x15,[x4,#16]
 add x4,x4,#32
 .if \mode==5
 mul x8,x8,x12
 mul x9,x9,x13
 mul x10,x10,x14
 mul x11,x11,x15
 .else
 madd x8,x8,x5,x12
 madd x9,x9,x5,x13
 madd x10,x10,x5,x14
 madd x11,x11,x5,x15
 .endif
 stp x8,x9,[x1]
 stp x10,x11,[x1,#16]
 add x1,x1,#32
 sub x2,x2,#4
 b 1b
2:
 cbz x2,3f
 ldr x8,[x3],#8
 ldr x9,[x4],#8
 .if \mode==5
 mul x8,x8,x9
 .else
 madd x8,x8,x5,x9
 .endif
 str x8,[x1],#8
 sub x2,x2,#1
 b 2b
3:
 .elseif \mode>=10 && \mode<=14
 LinReload x5,(\off+32)
 dup v7.2d,x5
1:
 cmp x2,#8
 b.lo 2f
 ldp q0,q1,[x3]
 ldp q2,q3,[x3,#32]
 add x3,x3,#64
 .if \mode==10
 add v0.2d,v0.2d,v7.2d
 add v1.2d,v1.2d,v7.2d
 add v2.2d,v2.2d,v7.2d
 add v3.2d,v3.2d,v7.2d
 .elseif \mode==11
 sub v0.2d,v0.2d,v7.2d
 sub v1.2d,v1.2d,v7.2d
 sub v2.2d,v2.2d,v7.2d
 sub v3.2d,v3.2d,v7.2d
 .elseif \mode==12
 and v0.16b,v0.16b,v7.16b
 and v1.16b,v1.16b,v7.16b
 and v2.16b,v2.16b,v7.16b
 and v3.16b,v3.16b,v7.16b
 .elseif \mode==13
 orr v0.16b,v0.16b,v7.16b
 orr v1.16b,v1.16b,v7.16b
 orr v2.16b,v2.16b,v7.16b
 orr v3.16b,v3.16b,v7.16b
 .else
 eor v0.16b,v0.16b,v7.16b
 eor v1.16b,v1.16b,v7.16b
 eor v2.16b,v2.16b,v7.16b
 eor v3.16b,v3.16b,v7.16b
 .endif
 stp q0,q1,[x1]
 stp q2,q3,[x1,#32]
 add x1,x1,#64
 sub x2,x2,#8
 b 1b
2:
 cbz x2,3f
 ldr x8,[x3],#8
 .if \mode==10
 add x8,x8,x5
 .elseif \mode==11
 sub x8,x8,x5
 .elseif \mode==12
 and x8,x8,x5
 .elseif \mode==13
 orr x8,x8,x5
 .else
 eor x8,x8,x5
 .endif
 str x8,[x1],#8
 sub x2,x2,#1
 b 2b
3:
 .endif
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
