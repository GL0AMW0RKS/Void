// Native AArch64 implementation of the existing State bootstrap I/O ABI.
#ifdef __APPLE__
#define FN(n) _##n
#else
#define FN(n) n
#endif
.text
.globl FN(main),FN(raw),FN(cell),FN(savecell),FN(patternbyte),FN(emitbyte),FN(failplan),FN(literal)
.globl FN(show),FN(object_mode),FN(ir_mode),FN(ir_record),FN(ir_finish),FN(ir_unsupported)
.globl FN(a64_nested_expr),FN(vsi_nested_expr)
.macro adrdata reg,sym
#ifdef __APPLE__
 adrp \reg,\sym@PAGE
 add \reg,\reg,\sym@PAGEOFF
#else
 adrp \reg,\sym
 add \reg,\reg,:lo12:\sym
#endif
.endm
FN(a64_nested_expr): b FN(a64_expr)
FN(vsi_nested_expr): b FN(vsi_expr)

FN(main):
 stp x29,x30,[sp,#-48]!
 mov x29,sp
 stp x19,x20,[sp,#16]
 stp x21,x22,[sp,#32]
 cmp w0,#1
 b.eq Lstart
 cmp w0,#2
 b.ne FN(failplan)
 ldr x19,[x1,#8]
 mov x0,x19
 adrdata x1,Lir
 bl FN(strcmp)
 cbnz w0,Ltryobj
 adrdata x8,Lirmode
 mov x9,#1
 str x9,[x8]
 b Lstart
Ltryobj:
 mov x0,x19
 adrdata x1,Lirobj
 bl FN(strcmp)
 cbnz w0,Lobj
 adrdata x8,Lirmode
 mov x9,#1
 str x9,[x8]
 b Lsetobj
Lobj:
 mov x0,x19
 adrdata x1,Lobjstr
 bl FN(strcmp)
 cbnz w0,FN(failplan)
Lsetobj:
 adrdata x8,Lobjmode
 mov x9,#1
 str x9,[x8]
Lstart:
 adrdata x19,Lsource
 mov x20,#65536
Lread:
 mov w0,#0
 mov x1,x19
 mov x2,x20
 bl FN(read)
 cmp x0,#0
 b.lt FN(failplan)
 cbz x0,Lready
 mov x8,#0
Lnul:
 cmp x8,x0
 b.eq Lreadmore
 ldrb w9,[x19,x8]
 cbz w9,FN(failplan)
 add x8,x8,#1
 b Lnul
Lreadmore:
 add x19,x19,x0
 subs x20,x20,x0
 b.ne Lread
 b FN(failplan)
Lready:
 bl FN(compile_state_source)
 adrdata x8,Lirmode
 ldr x8,[x8]
 cbz x8,Ltextout
 adrdata x19,Lirheader
 movz x8,#0x5356
 movk x8,#0x3649,lsl #16
 movk x8,#0x4934,lsl #32
 movk x8,#0x3152,lsl #48
 str x8,[x19]
 adrdata x8,Lrecord_count
 ldr x9,[x8]
 str x9,[x19,#8]
 adrdata x8,Lrecord_regs
 ldr x9,[x8]
 str x9,[x19,#16]
 adrdata x8,Lrecord_blocks
 ldr x9,[x8]
 str x9,[x19,#24]
 mov w21,#3
 mov x20,#32
 bl Lwriteall
 adrdata x8,Lrecords_ptr
 ldr x19,[x8]
 adrdata x8,Lrecord_count
 ldr x20,[x8]
 lsl x20,x20,#5
 bl Lwriteall
Ltextout:
 adrdata x19,Loutbuf
 adrdata x8,Loutpos
 ldr x20,[x8]
 mov w21,#1
 bl Lwriteall
 mov w0,#0
 ldp x21,x22,[sp,#32]
 ldp x19,x20,[sp,#16]
 ldp x29,x30,[sp],#48
 ret
Lwriteall:
 stp x29,x30,[sp,#-16]!
 mov x29,sp
Lwrite:
 cbz x20,Lwritten
 mov w0,w21
 mov x1,x19
 mov x2,x20
 bl FN(write)
 cmp x0,#0
 b.le FN(failplan)
 add x19,x19,x0
 sub x20,x20,x0
 b Lwrite
Lwritten:
 ldp x29,x30,[sp],#16
 ret

FN(ir_unsupported):
 mov w0,#77
 b FN(exit)
FN(failplan):
 mov w0,#2
 b FN(exit)
FN(raw):
 cmp x0,#65536
 b.hi FN(failplan)
 adrdata x8,Lsource
 ldrb w0,[x8,x0]
 ret
FN(cell):
 cmp x0,#1024
 b.hs FN(failplan)
 adrdata x8,Lcells
 ldr x0,[x8,x0,lsl #3]
 ret
FN(savecell):
 cmp x0,#1024
 b.hs FN(failplan)
 adrdata x8,Lcells
 str x1,[x8,x0,lsl #3]
 ret
FN(object_mode):
 adrdata x8,Lobjmode
 ldr x0,[x8]
 ret
FN(ir_mode):
 adrdata x8,Lirmode
 ldr x0,[x8]
 ret
FN(ir_record):
 stp x29,x30,[sp,#-64]!
 mov x29,sp
 stp x0,x1,[sp,#16]
 stp x2,x3,[sp,#32]
 str x4,[sp,#48]
 adrdata x8,Lrecord_count
 ldr x9,[x8]
 adrdata x10,Lrecords_cap
 ldr x11,[x10]
 cmp x9,x11
 b.lo Lir_have_cap
 // Dynamic capacity growth: start at 4096 records, double via realloc up to 1048576.
 cmp x11,#0
 b.ne Lir_double
 mov x11,#4096
 b Lir_grow
Lir_double:
 lsl x11,x11,#1
 mov x12,#1048576
 cmp x11,x12
 b.hi FN(ir_unsupported)
Lir_grow:
 stp x9,x11,[sp,#-16]!
 adrdata x8,Lrecords_ptr
 ldr x0,[x8]
 lsl x1,x11,#5
 bl FN(realloc)
 cbz x0,FN(failplan)
 ldp x9,x11,[sp],#16
 adrdata x8,Lrecords_ptr
 str x0,[x8]
 adrdata x10,Lrecords_cap
 str x11,[x10]
Lir_have_cap:
 ldp x0,x1,[sp,#16]
 ldp x2,x3,[sp,#32]
 ldr x4,[sp,#48]
 adrdata x8,Lrecords_ptr
 ldr x10,[x8]
 add x10,x10,x9,lsl #5
 stp w0,w1,[x10]
 stp x2,x3,[x10,#8]
 str x4,[x10,#24]
 add x9,x9,#1
 adrdata x8,Lrecord_count
 str x9,[x8]
 mov x0,#0
 ldp x29,x30,[sp],#64
 ret
FN(ir_finish):
 cmp x0,#6
 b.lo FN(failplan)
 mov x12,#4096
 cmp x0,x12
 b.hi FN(ir_unsupported)
 mov x12,#16384
 cmp x1,x12
 b.hi FN(ir_unsupported)
 adrdata x8,Lrecord_regs
 str x0,[x8]
 adrdata x8,Lrecord_blocks
 str x1,[x8]
 adrdata x8,Lrecord_count
 ldr x9,[x8]
 cmp x9,#65
 b.lo FN(failplan)
 cmp x0,#64
 b.hs Lirdone
 mov x10,#64
 subs x10,x10,x0
 b.eq Lirdone
 sub x11,x9,x10
 str x11,[x8]
 sub x9,x9,#65
 adrdata x8,Lrecords_ptr
 ldr x8,[x8]
 add x0,x0,#1
 add x10,x8,x0,lsl #5
 add x11,x8,#2080
Lircopy:
 cbz x9,Lirdone
 ldp x12,x13,[x11],#16
 stp x12,x13,[x10],#16
 ldp x12,x13,[x11],#16
 stp x12,x13,[x10],#16
 sub x9,x9,#1
 b Lircopy
Lirdone:
 mov x0,#0
 ret
FN(patternbyte):
 adrdata x8,Lprefix
 cbz x0,Lpattern
 adrdata x8,Lsuffix
Lpattern:
 ldrb w0,[x8,x1]
 ret
FN(emitbyte):
 adrdata x8,Loutpos
 ldr x9,[x8]
 cmp x9,#4194304
 b.hs FN(failplan)
 adrdata x10,Loutbuf
 strb w0,[x10,x9]
 add x9,x9,#1
 str x9,[x8]
 ret
FN(literal):
 ldrb w0,[x0,x1]
 ret
FN(show):
 sub sp,sp,#64
 stp x1,x2,[sp]
 str x3,[sp,#16]
 mov x4,sp
 adrdata x5,Loutbuf
 adrdata x6,Loutpos
 ldr x7,[x6]
 add x7,x5,x7
 add x8,x5,#4194304
 sub x8,x8,#128
Lfmt:
 cmp x7,x8
 b.hs FN(failplan)
 ldrb w9,[x0],#1
 cbz w9,Lfmtdone
 cmp w9,#37
 b.ne Ltilde
 ldr x9,[x4],#8
 b Lfmtchar
Ltilde:
 cmp w9,#126
 b.eq Lnumber
Lfmtchar:
 strb w9,[x7],#1
 b Lfmt
Lnumber:
 ldr x9,[x4],#8
 tbz x9,#63,Ldigits
 mov w10,#45
 strb w10,[x7],#1
 neg x9,x9
Ldigits:
 add x10,sp,#64
 mov x11,#10
Ldigit:
 udiv x12,x9,x11
 msub x13,x12,x11,x9
 add w13,w13,#48
 strb w13,[x10,#-1]!
 mov x9,x12
 cbnz x9,Ldigit
 add x12,sp,#64
Ldigitcopy:
 ldrb w13,[x10],#1
 strb w13,[x7],#1
 cmp x10,x12
 b.lo Ldigitcopy
 b Lfmt
Lfmtdone:
 sub x7,x7,x5
 str x7,[x6]
 add sp,sp,#64
 ret

#ifdef __APPLE__
.section __TEXT,__const
#else
.section .rodata
#endif
Lir: .asciz "ir"
Lirobj: .asciz "ir-object"
Lobjstr: .asciz "object"
Lprefix: .incbin "compiler/state/arm64/state_frontend_prefix.S.in"
.byte 0
Lsuffix: .incbin "compiler/state/arm64/state_frontend_suffix.S.in"
.byte 0
#ifdef __APPLE__
.zerofill __DATA,__bss,Lsource,65537,3
.zerofill __DATA,__bss,Loutbuf,4194304,3
.zerofill __DATA,__bss,Lcells,8192,3
.zerofill __DATA,__bss,Lobjmode,8,3
.zerofill __DATA,__bss,Lirmode,8,3
.zerofill __DATA,__bss,Loutpos,8,3
.zerofill __DATA,__bss,Lrecord_count,8,3
.zerofill __DATA,__bss,Lrecord_regs,8,3
.zerofill __DATA,__bss,Lrecord_blocks,8,3
.zerofill __DATA,__bss,Lrecords_ptr,8,3
.zerofill __DATA,__bss,Lrecords_cap,8,3
.zerofill __DATA,__bss,Lirheader,32,3
#else
.bss
.p2align 3
Lsource: .space 65537
.p2align 3
Loutbuf: .space 4194304
.p2align 3
Lcells: .space 8192
.p2align 3
Lobjmode: .space 8
.p2align 3
Lirmode: .space 8
.p2align 3
Loutpos: .space 8
.p2align 3
Lrecord_count: .space 8
.p2align 3
Lrecord_regs: .space 8
.p2align 3
Lrecord_blocks: .space 8
.p2align 3
Lrecords_ptr: .space 8
.p2align 3
Lrecords_cap: .space 8
.p2align 3
Lirheader: .space 32
.section .note.GNU-stack,"",%progbits
#endif
