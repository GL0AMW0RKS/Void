// U4/U5: Win64 AMD64 instruction selection patterns for the unified Void SSA IR.
// Calling convention: RCX, RDX, R8, R9 (4 int regs), XMM0..XMM3 (4 fp regs),
// 32-byte shadow space, 16-byte stack alignment, 7 callee-saved GPRs
// (RBX, R12, R13, R14, R15, RSI, RDI).
.macro LinBegin name,frame
.p2align 2
.globl \name
\name:
 push rbp
 mov rbp,rsp
 sub rsp,(\frame+32)
.endm
.macro LinEnd frame
 leave
 ret
.endm
.macro LinMove d,s
 .ifnc \d,\s
 mov \d,\s
 .endif
.endm
.macro LinImm d,n
 movabs \d,\n
.endm
.macro LinReload d,off
 mov \d,[rbp-8-\off]
.endm
.macro LinSpill s,off
 mov [rbp-8-\off],\s
.endm
.macro LinArg n,off
 .if \n==0
 LinReload rcx,\off
 .elseif \n==1
 LinReload rdx,\off
 .elseif \n==2
 LinReload r8,\off
 .elseif \n==3
 LinReload r9,\off
 .else
 LinReload rax,\off
 mov [rsp+\n*8],rax
 .endif
.endm
.macro LinFArg n,off
 movsd xmm\n,[rbp-8-\off]
.endm
.macro LinItof d,s
 cvtsi2sd xmm0,\s
 movq \d,xmm0
.endm
.macro LinFtoi d,s
 movq xmm0,\s
 cvttsd2si \d,xmm0
.endm
.macro LinFsqrt d,s
 movq xmm0,\s
 sqrtsd xmm0,xmm0
 movq \d,xmm0
.endm
.macro LinFBin op,d,l,r
 movq xmm0,\l
 movq xmm1,\r
 .if \op==1
 addsd xmm0,xmm1
 movq \d,xmm0
 .elseif \op==2
 subsd xmm0,xmm1
 movq \d,xmm0
 .elseif \op==3
 mulsd xmm0,xmm1
 movq \d,xmm0
 .elseif \op==4
 divsd xmm0,xmm1
 movq \d,xmm0
 .elseif \op>=5 && \op<=10
 ucomisd xmm0,xmm1
 .if \op==5
 sete al
 .elseif \op==6
 setne al
 .elseif \op==7
 setb al
 .elseif \op==8
 setbe al
 .elseif \op==9
 seta al
 .else
 setae al
 .endif
 movzx rax,al
 LinMove \d,rax
 .endif
.endm
.macro LinBranch r,label,nonzero
 test \r,\r
 .if \nonzero
 jnz Lv\label
 .else
 jz Lv\label
 .endif
.endm
.macro LinBool d,s
 test \s,\s
 setne al
 movzx \d,al
.endm
.macro LinWidth d,s,t
 LinMove rax,\s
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
 LinMove \d,rax
.endm
.macro LinBinImm op,d,l,r
 LinMove \d,\l
 .if \op==1
 add \d,\r
 .elseif \op==2
 sub \d,\r
 .elseif \op==15
 shl \d,\r
 .elseif \op==16
 sar \d,\r
 .endif
.endm
.macro LinBin op,d,l,r
 LinMove rax,\l
 LinMove r10,\r
 .if \op==1
 add rax,r10
 .elseif \op==2
 sub rax,r10
 .elseif \op==3
 imul rax,r10
 .elseif \op==4
 cqo
 idiv r10
 .elseif \op>=5 && \op<=10
 cmp rax,r10
 .if \op==5
 sete al
 .elseif \op==6
 setne al
 .elseif \op==7
 setl al
 .elseif \op==8
 setle al
 .elseif \op==9
 setg al
 .else
 setge al
 .endif
 movzx rax,al
 .elseif \op==11
 cqo
 idiv r10
 mov rax,rdx
 .elseif \op==12
 and rax,r10
 .elseif \op==13
 or rax,r10
 .elseif \op==14
 xor rax,r10
 .elseif \op==15
 mov rcx,r10
 shl rax,cl
 .elseif \op==16
 mov rcx,r10
 sar rax,cl
 .endif
 LinMove \d,rax
.endm
.macro LinUBin op,d,l,r
 LinMove rax,\l
 LinMove r10,\r
 .if \op==4
 xor edx,edx
 div r10
 .elseif \op==11
 xor edx,edx
 div r10
 mov rax,rdx
 .elseif \op==16
 mov rcx,r10
 shr rax,cl
 .elseif \op>=7 && \op<=10
 cmp rax,r10
 .if \op==7
 setb al
 .elseif \op==8
 setbe al
 .elseif \op==9
 seta al
 .else
 setae al
 .endif
 movzx rax,al
 .endif
 LinMove \d,rax
.endm
.macro LinMemLoad d,p,sz
 .if \sz==8
 mov \d,[\p]
 .elseif \sz==1
 movzx \d,byte ptr [\p]
 .elseif \sz==2
 movzx \d,word ptr [\p]
 .else
 mov eax,[\p]
 LinMove \d,rax
 .endif
.endm
.macro LinMemStore p,v,sz
 .if \sz==8
 mov [\p],\v
 .else
 LinMove rax,\v
 mov [\p],al
 .endif
.endm
