// The stack has 16-byte expression spills and a separate aligned call area.
// Register locations 0..7 are integer, 8..15 FP, 16+ stack slots.
#ifndef __aarch64__
.intel_syntax noprefix
#endif
.macro Vbegin name,frame
.p2align 2
#ifdef __APPLE__
.globl _\name
_\name:
#else
.globl \name
\name:
#endif
#ifdef __aarch64__
 stp x29,x30,[sp,#-16]!
 sub sp,sp,#\frame
 mov x29,sp
#else
 push rbp
 mov rbp,rsp
 sub rsp,\frame
#endif
.endm
.macro Vend frame,t
#ifdef __aarch64__
 .if \t==4
 fmov d0,x0
 .endif
 mov sp,x29
 add sp,sp,#\frame
 ldp x29,x30,[sp],#16
#else
 .if \t==4
 movq xmm0,rax
 .endif
 leave
#endif
 ret
.endm
.macro Vreserve n
#ifdef __aarch64__
 sub sp,sp,#\n
#else
 sub rsp,\n
#endif
.endm
.macro Vcall name,n,fp
#ifdef __aarch64__
#ifdef __APPLE__
 bl _\name
#else
 bl \name
#endif
 add sp,sp,#\n
#else
 mov eax,\fp
#ifdef __APPLE__
 call _\name
#else
 // AT&T parses an unprefixed identifier as a symbol (not an Intel
 // register or reserved word such as offset).
 .att_syntax prefix
 call \name
 .intel_syntax noprefix
#endif
 add rsp,\n
#endif
.endm
.macro Vtest label,nonzero
#ifdef __aarch64__
 .if \nonzero
 cbnz x0,Lv\label
 .else
 cbz x0,Lv\label
 .endif
#else
 test rax,rax
 .if \nonzero
 jnz Lv\label
 .else
 jz Lv\label
 .endif
#endif
.endm
.macro Vrodata
#ifdef __APPLE__
.section __TEXT,__const
#else
.section .rodata
#endif
Lstrings:
.endm
.macro Vstring off
#ifdef __aarch64__
#ifdef __APPLE__
 adrp x0,Lstrings@PAGE
 add x0,x0,Lstrings@PAGEOFF
#else
 adrp x0,Lstrings
 add x0,x0,:lo12:Lstrings
#endif
 mov x9,#\off
 add x0,x0,x9
#else
 lea rax,[rip+Lstrings+\off]
#endif
.endm
.macro Vimm value
#ifdef __aarch64__
 movz x0,#((\value)&65535)
 movk x0,#(((\value)>>16)&65535),lsl #16
 movk x0,#(((\value)>>32)&65535),lsl #32
 movk x0,#(((\value)>>48)&65535),lsl #48
#else
 movabs rax,\value
#endif
.endm
.macro Vpush
#ifdef __aarch64__
 str x0,[sp,#-16]!
#else
 sub rsp,16
 mov [rsp],rax
#endif
.endm
.macro Vaddr off
#ifdef __aarch64__
 add x0,x29,#\off
#else
 lea rax,[rbp-8-\off]
#endif
.endm
.macro Vderef
#ifdef __aarch64__
 ldr x0,[x0]
#else
 mov rax,[rax]
#endif
.endm
.macro Vderef1
#ifdef __aarch64__
 ldrb w0,[x0]
#else
 movzx rax,byte [rax]
#endif
.endm
.macro Vderef2
#ifdef __aarch64__
 ldrh w0,[x0]
#else
 movzx rax,word [rax]
#endif
.endm
.macro Vderef4
#ifdef __aarch64__
 ldr w0,[x0]
#else
 mov eax,[rax]
#endif
.endm
.macro Vpoke
#ifdef __aarch64__
 ldr x1,[sp],#16
 str x0,[x1]
#else
 mov rcx,[rsp]
 add rsp,16
 mov [rcx],rax
#endif
.endm
.macro Vpair
#ifdef __aarch64__
 ldr x9,[x0,#16]
 ldr x0,[x9]
 Vpush
 ldr x0,[x9,#8]
#else
 mov r10,[rax+16]
 mov rax,[r10]
 Vpush
 mov rax,[r10+8]
#endif
.endm
.macro Vload off
#ifdef __aarch64__
 ldr x0,[x29,#\off]
#else
 mov rax,[rbp-8-\off]
#endif
.endm
.macro Vstore off
#ifdef __aarch64__
 str x0,[x29,#\off]
#else
 mov [rbp-8-\off],rax
#endif
.endm
.macro Vjump label
#ifdef __aarch64__
 b Lv\label
#else
 jmp Lv\label
#endif
.endm
.macro Vstep off
#ifdef __aarch64__
 Vload \off
 add x0,x0,#1
 Vstore \off
#else
 inc qword ptr [rbp-8-\off]
#endif
.endm
.macro Vlimit off,label
#ifdef __aarch64__
 ldr x1,[x29,#\off]
 cmp x1,x0
 b.ge Lv\label
#else
 cmp [rbp-8-\off],rax
 jge Lv\label
#endif
.endm
.macro Vbool
#ifdef __aarch64__
 cmp x0,#0
 cset x0,ne
#else
 test rax,rax
 setne al
 movzx eax,al
#endif
.endm
.macro Vgetfp
#ifdef __aarch64__
 fmov x0,d0
#else
 movq rax,xmm0
#endif
.endm
.macro Vitof
#ifdef __aarch64__
 scvtf d0,x0
 Vgetfp
#else
 cvtsi2sd xmm0,rax
 Vgetfp
#endif
.endm
.macro Vftoi
#ifdef __aarch64__
 fmov d0,x0
 fcvtzs x0,d0
#else
 movq xmm0,rax
 cvttsd2si rax,xmm0
#endif
.endm
.macro Vsqrt
#ifdef __aarch64__
 fmov d0,x0
 fsqrt d0,d0
 Vgetfp
#else
 movq xmm0,rax
 sqrtsd xmm0,xmm0
 Vgetfp
#endif
.endm
.macro Vin loc,off,frame
#ifdef __aarch64__
 .if \loc==0
 str x0,[x29,#\off]
 .else
 .if \loc==1
 str x1,[x29,#\off]
 .else
 .if \loc==2
 str x2,[x29,#\off]
 .else
 .if \loc==3
 str x3,[x29,#\off]
 .else
 .if \loc==4
 str x4,[x29,#\off]
 .else
 .if \loc==5
 str x5,[x29,#\off]
 .else
 .if \loc==6
 str x6,[x29,#\off]
 .else
 .if \loc==7
 str x7,[x29,#\off]
 .else
 .if \loc==8
 str d0,[x29,#\off]
 .else
 .if \loc==9
 str d1,[x29,#\off]
 .else
 .if \loc==10
 str d2,[x29,#\off]
 .else
 .if \loc==11
 str d3,[x29,#\off]
 .else
 .if \loc==12
 str d4,[x29,#\off]
 .else
 .if \loc==13
 str d5,[x29,#\off]
 .else
 .if \loc==14
 str d6,[x29,#\off]
 .else
 .if \loc==15
 str d7,[x29,#\off]
 .else
 ldr x9,[x29,#(\frame+16+(\loc-16)*8)]
 str x9,[x29,#\off]
 .endif
 .endif
 .endif
 .endif
 .endif
 .endif
 .endif
 .endif
 .endif
 .endif
 .endif
 .endif
 .endif
 .endif
 .endif
 .endif
#else
 .if \loc==0
 mov [rbp-8-\off],rdi
 .else
 .if \loc==1
 mov [rbp-8-\off],rsi
 .else
 .if \loc==2
 mov [rbp-8-\off],rdx
 .else
 .if \loc==3
 mov [rbp-8-\off],rcx
 .else
 .if \loc==4
 mov [rbp-8-\off],r8
 .else
 .if \loc==5
 mov [rbp-8-\off],r9
 .else
 .if \loc==6
 mov [rbp-8-\off],INVALID
 .else
 .if \loc==7
 mov [rbp-8-\off],INVALID
 .else
 .if \loc==8
 movq [rbp-8-\off],xmm0
 .else
 .if \loc==9
 movq [rbp-8-\off],xmm1
 .else
 .if \loc==10
 movq [rbp-8-\off],xmm2
 .else
 .if \loc==11
 movq [rbp-8-\off],xmm3
 .else
 .if \loc==12
 movq [rbp-8-\off],xmm4
 .else
 .if \loc==13
 movq [rbp-8-\off],xmm5
 .else
 .if \loc==14
 movq [rbp-8-\off],xmm6
 .else
 .if \loc==15
 movq [rbp-8-\off],xmm7
 .else
 mov rax,[rbp+16+(\loc-16)*8]
 mov [rbp-8-\off],rax
 .endif
 .endif
 .endif
 .endif
 .endif
 .endif
 .endif
 .endif
 .endif
 .endif
 .endif
 .endif
 .endif
 .endif
 .endif
 .endif
#endif
.endm
.macro Vout loc,off
#ifdef __aarch64__
 .if \loc==0
 ldr x0,[sp,#\off]
 .else
 .if \loc==1
 ldr x1,[sp,#\off]
 .else
 .if \loc==2
 ldr x2,[sp,#\off]
 .else
 .if \loc==3
 ldr x3,[sp,#\off]
 .else
 .if \loc==4
 ldr x4,[sp,#\off]
 .else
 .if \loc==5
 ldr x5,[sp,#\off]
 .else
 .if \loc==6
 ldr x6,[sp,#\off]
 .else
 .if \loc==7
 ldr x7,[sp,#\off]
 .else
 .if \loc==8
 ldr d0,[sp,#\off]
 .else
 .if \loc==9
 ldr d1,[sp,#\off]
 .else
 .if \loc==10
 ldr d2,[sp,#\off]
 .else
 .if \loc==11
 ldr d3,[sp,#\off]
 .else
 .if \loc==12
 ldr d4,[sp,#\off]
 .else
 .if \loc==13
 ldr d5,[sp,#\off]
 .else
 .if \loc==14
 ldr d6,[sp,#\off]
 .else
 .if \loc==15
 ldr d7,[sp,#\off]
 .else
 ldr x9,[sp,#\off]
 str x9,[sp,#((\loc-16)*8)]
 .endif
 .endif
 .endif
 .endif
 .endif
 .endif
 .endif
 .endif
 .endif
 .endif
 .endif
 .endif
 .endif
 .endif
 .endif
 .endif
#else
 .if \loc==0
 mov rdi,[rsp+\off]
 .else
 .if \loc==1
 mov rsi,[rsp+\off]
 .else
 .if \loc==2
 mov rdx,[rsp+\off]
 .else
 .if \loc==3
 mov rcx,[rsp+\off]
 .else
 .if \loc==4
 mov r8,[rsp+\off]
 .else
 .if \loc==5
 mov r9,[rsp+\off]
 .else
 .if \loc==6
 mov INVALID,[rsp+\off]
 .else
 .if \loc==7
 mov INVALID,[rsp+\off]
 .else
 .if \loc==8
 movq xmm0,[rsp+\off]
 .else
 .if \loc==9
 movq xmm1,[rsp+\off]
 .else
 .if \loc==10
 movq xmm2,[rsp+\off]
 .else
 .if \loc==11
 movq xmm3,[rsp+\off]
 .else
 .if \loc==12
 movq xmm4,[rsp+\off]
 .else
 .if \loc==13
 movq xmm5,[rsp+\off]
 .else
 .if \loc==14
 movq xmm6,[rsp+\off]
 .else
 .if \loc==15
 movq xmm7,[rsp+\off]
 .else
 mov rax,[rsp+\off]
 mov [rsp+(\loc-16)*8],rax
 .endif
 .endif
 .endif
 .endif
 .endif
 .endif
 .endif
 .endif
 .endif
 .endif
 .endif
 .endif
 .endif
 .endif
 .endif
 .endif
#endif
.endm
.macro Vop code,fp
#ifdef __aarch64__
 ldr x1,[sp],#16
 .if \fp
 fmov d0,x1
 fmov d1,x0
 .if \code==0
 .error "invalid operator"
 .else
 .if \code==1
 fadd d0,d0,d1
 Vgetfp
 .else
 .if \code==2
 fsub d0,d0,d1
 Vgetfp
 .else
 .if \code==3
 fmul d0,d0,d1
 Vgetfp
 .else
 .if \code==4
 fdiv d0,d0,d1
 Vgetfp
 .else
 .if \code==5
 fcmp d0,d1
 cset x0,eq
 .else
 .if \code==6
 fcmp d0,d1
 cset x0,ne
 .else
 .if \code==7
 fcmp d0,d1
 cset x0,mi
 .else
 .if \code==8
 fcmp d0,d1
 cset x0,ls
 .else
 .if \code==9
 fcmp d0,d1
 cset x0,gt
 .else
 .if \code==10
 fcmp d0,d1
 cset x0,ge
 .else
 brk #0
 .endif
 .endif
 .endif
 .endif
 .endif
 .endif
 .endif
 .endif
 .endif
 .endif
 .endif
 .else
 .if \code==0
 .error "invalid operator"
 .else
 .if \code==1
 add x0,x1,x0
 .else
 .if \code==2
 sub x0,x1,x0
 .else
 .if \code==3
 mul x0,x1,x0
 .else
 .if \code==4
 cbnz x0,1f
 brk #0
 1: sdiv x2,x1,x0
 mov x0,x2
 .else
 .if \code==5
 cmp x1,x0
 cset x0,eq
 .else
 .if \code==6
 cmp x1,x0
 cset x0,ne
 .else
 .if \code==7
 cmp x1,x0
 cset x0,lt
 .else
 .if \code==8
 cmp x1,x0
 cset x0,le
 .else
 .if \code==9
 cmp x1,x0
 cset x0,gt
 .else
 .if \code==10
 cmp x1,x0
 cset x0,ge
 .else
 .if \code==11
 cbnz x0,1f
 brk #0
 1: sdiv x2,x1,x0
 msub x0,x2,x0,x1
 .else
 .if \code==12
 and x0,x1,x0
 .else
 .if \code==13
 orr x0,x1,x0
 .else
 .if \code==14
 eor x0,x1,x0
 .else
 .if \code==15
 lsl x0,x1,x0
 .else
 .if \code==16
 asr x0,x1,x0
 .else
 brk #0
 .endif
 .endif
 .endif
 .endif
 .endif
 .endif
 .endif
 .endif
 .endif
 .endif
 .endif
 .endif
 .endif
 .endif
 .endif
 .endif
 .endif
 .endif
#else
 mov rcx,rax
 mov rax,[rsp]
 add rsp,16
 .if \fp
 movq xmm0,rax
 movq xmm1,rcx
 .if \code==0
 .error "invalid operator"
 .else
 .if \code==1
 addsd xmm0,xmm1
 Vgetfp
 .else
 .if \code==2
 subsd xmm0,xmm1
 Vgetfp
 .else
 .if \code==3
 mulsd xmm0,xmm1
 Vgetfp
 .else
 .if \code==4
 divsd xmm0,xmm1
 Vgetfp
 .else
 .if \code==5
 ucomisd xmm0,xmm1
 sete al
 setnp cl
 and al,cl
 movzx eax,al
 .else
 .if \code==6
 ucomisd xmm0,xmm1
 setne al
 setp cl
 or al,cl
 movzx eax,al
 .else
 .if \code==7
 ucomisd xmm0,xmm1
 setb al
 setnp cl
 and al,cl
 movzx eax,al
 .else
 .if \code==8
 ucomisd xmm0,xmm1
 setbe al
 setnp cl
 and al,cl
 movzx eax,al
 .else
 .if \code==9
 ucomisd xmm0,xmm1
 seta al
 movzx eax,al
 .else
 .if \code==10
 ucomisd xmm0,xmm1
 setae al
 movzx eax,al
 .else
 ud2
 .endif
 .endif
 .endif
 .endif
 .endif
 .endif
 .endif
 .endif
 .endif
 .endif
 .endif
 .else
 .if \code==0
 .error "invalid operator"
 .else
 .if \code==1
 add rax,rcx
 .else
 .if \code==2
 sub rax,rcx
 .else
 .if \code==3
 imul rax,rcx
 .else
 .if \code==4
 cqo
 idiv rcx
 nop
 .else
 .if \code==5
 cmp rax,rcx
 sete al
 movzx eax,al
 .else
 .if \code==6
 cmp rax,rcx
 setne al
 movzx eax,al
 .else
 .if \code==7
 cmp rax,rcx
 setl al
 movzx eax,al
 .else
 .if \code==8
 cmp rax,rcx
 setle al
 movzx eax,al
 .else
 .if \code==9
 cmp rax,rcx
 setg al
 movzx eax,al
 .else
 .if \code==10
 cmp rax,rcx
 setge al
 movzx eax,al
 .else
 .if \code==11
 cqo
 idiv rcx
 mov rax,rdx
 .else
 .if \code==12
 and rax,rcx
 .else
 .if \code==13
 or rax,rcx
 .else
 .if \code==14
 xor rax,rcx
 .else
 .if \code==15
 shl rax,cl
 .else
 .if \code==16
 sar rax,cl
 .else
 ud2
 .endif
 .endif
 .endif
 .endif
 .endif
 .endif
 .endif
 .endif
 .endif
 .endif
 .endif
 .endif
 .endif
 .endif
 .endif
 .endif
 .endif
 .endif
#endif
.endm

.macro Vaffine op
#ifdef __aarch64__
 .if \op==0
 add x0,x0,#1
 .else
 .if \op==1
 sub x0,x0,#1
 .else
 .if \op==2
 neg x0,x0
 .else
 .if \op==3
 add x0,x0,x0
 .else
 .if \op==4
 add x0,x0,x1
 .else
 .if \op==5
 sub x0,x0,x1
 .else
 mov x1,x0
 .endif
 .endif
 .endif
 .endif
 .endif
 .endif
#else
 .if \op==0
 inc rax
 .else
 .if \op==1
 dec rax
 .else
 .if \op==2
 neg rax
 .else
 .if \op==3
 add rax,rax
 .else
 .if \op==4
 add rax,rcx
 .else
 .if \op==5
 sub rax,rcx
 .else
 mov rcx,rax
 .endif
 .endif
 .endif
 .endif
 .endif
 .endif
#endif
.endm

.macro Vglobals bytes
.bss
.p2align 3
Lglobals:
 .space \bytes
.text
.endm
.macro Vgaddr off
#ifdef __aarch64__
#ifdef __APPLE__
 adrp x0,Lglobals@PAGE
 add x0,x0,Lglobals@PAGEOFF
#else
 adrp x0,Lglobals
 add x0,x0,:lo12:Lglobals
#endif
 mov x9,#\off
 add x0,x0,x9
#else
 lea rax,[rip+Lglobals+\off]
#endif
.endm
.macro Vgload off
 Vgaddr \off
 Vderef
.endm
.macro Vgstore off
#ifdef __aarch64__
#ifdef __APPLE__
 adrp x9,Lglobals@PAGE
 add x9,x9,Lglobals@PAGEOFF
#else
 adrp x9,Lglobals
 add x9,x9,:lo12:Lglobals
#endif
 mov x11,#\off
 str x0,[x9,x11]
#else
 mov [rip+Lglobals+\off],rax
#endif
.endm
.macro Vglimit off,label
#ifdef __aarch64__
 mov x11,x0
 Vgload \off
 cmp x0,x11
 b.ge Lv\label
#else
 cmp qword ptr [rip+Lglobals+\off],rax
 jge Lv\label
#endif
.endm
.macro Vgstep off
 Vgload \off
#ifdef __aarch64__
 add x0,x0,#1
#else
 inc rax
#endif
 Vgstore \off
.endm
.macro Vinitargs
#ifdef __aarch64__
#ifdef __APPLE__
 bl _voidrt_init_args
#else
 bl voidrt_init_args
#endif
#else
#ifdef __APPLE__
 call _voidrt_init_args
#else
 call voidrt_init_args
#endif
#endif
.endm
.macro Vabs
#ifdef __aarch64__
 cmp x0,#0
 cneg x0,x0,lt
#else
 cqo
 xor rax,rdx
 sub rax,rdx
#endif
.endm
.macro Verr
#ifdef __aarch64__
 lsl x0,x0,#1
 orr x0,x0,#1
#else
 shl rax,1
 or rax,1
#endif
.endm
.macro Vok
#ifdef __aarch64__
 lsl x0,x0,#1
#else
 shl rax,1
#endif
.endm
.macro Visok
#ifdef __aarch64__
 eor x0,x0,#1
 and x0,x0,#1
#else
 xor rax,1
 and rax,1
#endif
.endm
.macro Verrcode
#ifdef __aarch64__
 lsr x0,x0,#1
#else
 shr rax,1
#endif
.endm
.macro Vtry retlabel
#ifdef __aarch64__
 tst x0,#1
 b.ne Lv\retlabel
 lsr x0,x0,#1
#else
 test rax,1
 jnz Lv\retlabel
 shr rax,1
#endif
.endm
.macro Vfnaddr name
#ifdef __aarch64__
#ifdef __APPLE__
 adrp x0,_\name@PAGE
 add x0,x0,_\name@PAGEOFF
#else
 adrp x0,\name
 add x0,x0,:lo12:\name
#endif
#else
#ifdef __APPLE__
 lea rax,[rip+_\name]
#else
 .att_syntax prefix
 lea \name(%rip),%rax
 .intel_syntax noprefix
#endif
#endif
.endm
.macro Vloadenv
#ifdef __aarch64__
 mov x0,x10
#else
 mov rax,r11
#endif
.endm
.macro Vicall envoff,n,fp
#ifdef __aarch64__
 ldr x10,[sp,#\envoff]
 ldr x11,[x10,#16]
 ldr x11,[x11]
 blr x11
 add sp,sp,#\n
#else
 mov r11,[rsp+\envoff]
 mov r10,[r11+16]
 mov r10,[r10]
 mov eax,\fp
 call r10
 add rsp,\n
#endif
.endm
.macro Vdataptr
#ifdef __aarch64__
 ldr x0,[x0,#16]
#else
 mov rax,[rax+16]
#endif
.endm

// Keep n and the accumulated prefixes in caller-saved registers.
// T(x) is the low word of the unsigned 128-bit product x*(x-1) >> 1.
.macro Vqrstart
#ifdef __aarch64__
 mov x8,x0
#else
 mov r8,rax
#endif
.endm
.macro Vqroffset
#ifdef __aarch64__
 mov x9,x0
#else
 mov r9,rax
#endif
.endm
.macro Vqrterm op
#ifdef __aarch64__
 udiv x1,x8,x0
 msub x2,x1,x0,x8
 sub x3,x1,#1
 mul x4,x1,x3
 umulh x5,x1,x3
 extr x4,x5,x4,#1
 mul x4,x4,x0
 madd x4,x1,x2,x4
 .if \op==11
 msub x9,x4,x0,x9
 sub x3,x8,#1
 mul x4,x8,x3
 umulh x5,x8,x3
 extr x4,x5,x4,#1
 .endif
 add x9,x9,x4
#else
 mov rcx,rax
 mov rax,r8
 xor edx,edx
 div rcx
 imul rdx,rax
 mov r10,rdx
 lea r11,[rax-1]
 mul r11
 shrd rax,rdx,1
 imul rax,rcx
 add rax,r10
 .if \op==11
 imul rax,rcx
 sub r9,rax
 mov rax,r8
 lea r11,[rax-1]
 mul r11
 shrd rax,rdx,1
 .endif
 add r9,rax
#endif
.endm
.macro Vqrfinish
#ifdef __aarch64__
 add x0,x0,x9
#else
 add rax,r9
#endif
.endm

// Entry end > start. Preserve end, return the count in x9/r9.
// No speculative loads past the end of the caller's range.
.macro Vscan index,base,limit
#ifdef __aarch64__
 ldr x1,[x29,#\index]
 ldr x2,[x29,#\base]
 ldr x3,[x29,#\limit]
 add x2,x2,x1,lsl #3
 sub x1,x0,x1
 mov x9,#0
 cmp x1,#8
 b.lo 2f
 dup v0.2d,x3
 movi v1.2d,#0
 movi v2.2d,#0
 movi v3.2d,#0
 movi v4.2d,#0
1:
 ldp q16,q17,[x2]
 ldp q18,q19,[x2,#32]
 add x2,x2,#64
 cmgt v16.2d,v16.2d,v0.2d
 cmgt v17.2d,v17.2d,v0.2d
 cmgt v18.2d,v18.2d,v0.2d
 cmgt v19.2d,v19.2d,v0.2d
 sub v1.2d,v1.2d,v16.2d
 sub v2.2d,v2.2d,v17.2d
 sub v3.2d,v3.2d,v18.2d
 sub v4.2d,v4.2d,v19.2d
 sub x1,x1,#8
 cmp x1,#8
 b.hs 1b
 add v1.2d,v1.2d,v2.2d
 add v3.2d,v3.2d,v4.2d
 add v1.2d,v1.2d,v3.2d
 addp d1,v1.2d
 fmov x9,d1
 cbz x1,3f
2:
 ldr x4,[x2],#8
 cmp x4,x3
 cinc x9,x9,gt
 subs x1,x1,#1
 b.ne 2b
3:
#else
 mov rcx,[rbp-8-\index]
 mov rdx,[rbp-8-\base]
 mov r8,[rbp-8-\limit]
 lea rdx,[rdx+rcx*8]
 mov r10,rax
 sub r10,rcx
 xor r9d,r9d
1:
 xor ecx,ecx
 cmp [rdx],r8
 setg cl
 add r9,rcx
 add rdx,8
 dec r10
 jnz 1b
#endif
.endm

// Canonicalize narrow C arguments, results and Void arithmetic.
.macro Vwidth t
#ifdef __aarch64__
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
#else
 .if \t==20
 movsx rax,al
 .elseif \t==21
 movsx rax,ax
 .elseif \t==22
 movsxd rax,eax
 .elseif \t==23
 movzx eax,al
 .elseif \t==24
 movzx eax,ax
 .elseif \t==25
 mov eax,eax
 .endif
#endif
.endm

.macro Vuop op
#ifdef __aarch64__
 ldr x1,[sp],#16
 .if \op==4
 udiv x0,x1,x0
 .elseif \op==11
 udiv x2,x1,x0
 msub x0,x2,x0,x1
 .elseif \op==16
 lsr x0,x1,x0
 .else
 cmp x1,x0
 .if \op==7
 cset x0,lo
 .elseif \op==8
 cset x0,ls
 .elseif \op==9
 cset x0,hi
 .elseif \op==10
 cset x0,hs
 .endif
 .endif
#else
 mov rcx,rax
 mov rax,[rsp]
 add rsp,16
 .if \op==4 || \op==11
 xor edx,edx
 div rcx
 .if \op==11
 mov rax,rdx
 .endif
 .elseif \op==16
 shr rax,cl
 .else
 cmp rax,rcx
 .if \op==7
 setb al
 .elseif \op==8
 setbe al
 .elseif \op==9
 seta al
 .elseif \op==10
 setae al
 .endif
 movzx eax,al
 .endif
#endif
.endm

.macro Vstatus
#ifdef __aarch64__
 lsr x1,x0,#1
 cmp x1,#0
 csinv x1,x1,xzr,ne
 tst x0,#1
 csel x0,x1,xzr,ne
#else
 mov rcx,rax
 shr rax,1
 mov rdx,-1
 cmovz rax,rdx
 xor edx,edx
 test cl,1
 cmovz rax,rdx
#endif
.endm

#ifdef __aarch64__
#include "../../ir/isel_a64.inc"
#else
#include "../../ir/isel_x64.inc"
#endif
