// x86-64 SysV patterns for the allocated single-definition value IR.
.macro LinBegin name,frame
.p2align 2
#ifdef __APPLE__
.globl _\name
_\name:
#else
.globl \name
\name:
#endif
 push rbp
 mov rbp,rsp
 sub rsp,\frame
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
 LinReload rdi,\off
 .elseif \n==1
 LinReload rsi,\off
 .elseif \n==2
 LinReload rdx,\off
 .elseif \n==3
 LinReload rcx,\off
 .elseif \n==4
 LinReload r8,\off
 .elseif \n==5
 LinReload r9,\off
 .endif
.endm
.macro LinFArg n,off
 movsd xmm\n,[rbp-8-\off]
.endm
.macro LinFRet
 movq xmm0,rax
.endm
.macro LinFRes
 movq rax,xmm0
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
 // rax/rcx/rdx are assembler-owned, never allocated live SSA registers.
 LinMove rax,\l
 LinMove rcx,\r
 .if \op==1
 add rax,rcx
 .elseif \op==2
 sub rax,rcx
 .elseif \op==3
 imul rax,rcx
 .elseif \op==4
 cqo
 idiv rcx
 .elseif \op>=5 && \op<=10
 cmp rax,rcx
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
 idiv rcx
 mov rax,rdx
 .elseif \op==12
 and rax,rcx
 .elseif \op==13
 or rax,rcx
 .elseif \op==14
 xor rax,rcx
 .elseif \op==15
 shl rax,cl
 .elseif \op==16
 sar rax,cl
 .endif
 LinMove \d,rax
.endm
.macro LinUBin op,d,l,r
 LinMove rax,\l
 LinMove rcx,\r
 .if \op==4
 xor edx,edx
 div rcx
 .elseif \op==11
 xor edx,edx
 div rcx
 mov rax,rdx
 .elseif \op==16
 shr rax,cl
 .elseif \op>=7 && \op<=10
 cmp rax,rcx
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
.macro LinGaddr d,off
 lea \d,[rip+Lglobals+\off]
.endm
.macro LinGload d,off
 mov \d,[rip+Lglobals+\off]
.endm
.macro LinGstore s,off
 mov [rip+Lglobals+\off],\s
.endm
.macro LinString d,off
 lea \d,[rip+Lstrings+\off]
.endm
.macro LinAddr d,off
 lea \d,[rbp-8-\off]
.endm
.macro LinVecGet
 cmp rsi,[rdi]
 jb 1f
 ud2
1: mov rax,[rdi+16]
 mov rax,[rax+rsi*8]
.endm
.macro LinVecSet
 cmp rsi,[rdi+8]
 jb 1f
 ud2
1: cmp rsi,[rdi]
 jb 2f
 lea rax,[rsi+1]
 mov [rdi],rax
2: mov rax,[rdi+16]
 mov [rax+rsi*8],rdx
 mov rax,rdi
.endm
.macro LinVecPush
 mov rax,[rdi]
 cmp rax,[rdi+8]
 je 1f
 mov rcx,[rdi+16]
 mov [rcx+rax*8],rsi
 inc rax
 mov [rdi],rax
 jmp 2f
1: Vcall voidrt_push,0,0
2:
.endm
.macro LinVecLength
 mov rax,[rdi]
.endm
// SSE2 equivalent: packed 64-bit arithmetic, four independently accumulated pairs.
.macro LinVecImm d,n
 movabs r11,\n
 movq xmm\d,r11
 punpcklqdq xmm\d,xmm\d
.endm
.macro LinVecIndex d
 movdqa xmm\d,xmm0
.endm
.macro LinVecBin op,d,r
 .if \op==1
 paddq xmm\d,xmm\r
 .elseif \op==2
 psubq xmm\d,xmm\r
 .elseif \op==3
 movdqa xmm12,xmm\d
 pmuludq xmm12,xmm\r
 movdqa xmm13,xmm\d
 psrlq xmm13,32
 pmuludq xmm13,xmm\r
 movdqa xmm14,xmm\r
 psrlq xmm14,32
 pmuludq xmm14,xmm\d
 paddq xmm13,xmm14
 psllq xmm13,32
 paddq xmm12,xmm13
 movdqa xmm\d,xmm12
 .elseif \op==30 || \op==31
 movq r10,xmm\d
 movq r11,xmm\r
 cmp r10,r11
 .if \op==30
 cmovg r10,r11
 .else
 cmovl r10,r11
 .endif
 movq xmm12,r10
 pshufd xmm13,xmm\d,0x4e
 pshufd xmm14,xmm\r,0x4e
 movq r10,xmm13
 movq r11,xmm14
 cmp r10,r11
 .if \op==30
 cmovg r10,r11
 .else
 cmovl r10,r11
 .endif
 movq xmm13,r10
 punpcklqdq xmm12,xmm13
 movdqa xmm\d,xmm12
 .elseif \op==12
 pand xmm\d,xmm\r
 .elseif \op==13
 por xmm\d,xmm\r
 .elseif \op==14
 pxor xmm\d,xmm\r
 .endif
.endm
.macro LinVecShift op,d,n
 .if \n!=0
 .if \op==15
 psllq xmm\d,\n
 .else
 movdqa xmm15,xmm\d
 psrad xmm15,31
 pshufd xmm15,xmm15,0xf5
 psrlq xmm\d,\n
 psllq xmm15,(64-\n)
 por xmm\d,xmm15
 .endif
 .endif
.endm
.macro LinRedInit off,op
 LinReload r8,\off
 LinReload r9,(\off+8)
 LinReload rdi,(\off+16)
 .if \op==12
 pcmpeqd xmm8,xmm8
 .elseif \op==3
 LinVecImm 8,1
 .elseif \op==30
 LinVecImm 8,0x7fffffffffffffff
 .elseif \op==31
 LinVecImm 8,0x8000000000000000
 .else
 pxor xmm8,xmm8
 .endif
 movdqa xmm9,xmm8
 movdqa xmm10,xmm8
 movdqa xmm11,xmm8
.endm
.macro LinRedHead header,tail
Lv\header:
 cmp r8,r9
 jge Lv\tail
 mov r10,r9
 sub r10,r8
 cmp r10,8
 jb Lv\tail
.endm
.macro LinRedIndex off
 lea r10,[r8+\off]
 movq xmm0,r10
 inc r10
 movq xmm15,r10
 punpcklqdq xmm0,xmm15
 dec r10
.endm
.macro LinRedAcc lane,op
 .if \lane==0
 LinVecBin \op,8,1
 .elseif \lane==1
 LinVecBin \op,9,1
 .elseif \lane==2
 LinVecBin \op,10,1
 .else
 LinVecBin \op,11,1
 .endif
.endm
.macro LinRedNext header
 add r8,8
 jmp Lv\header
.endm
.macro LinRedScalar op
 .if \op==1
 add rdi,r10
 .elseif \op==3
 imul rdi,r10
 .elseif \op==30
 cmp rdi,r10
 cmovg rdi,r10
 .elseif \op==31
 cmp rdi,r10
 cmovl rdi,r10
 .elseif \op==12
 and rdi,r10
 .elseif \op==13
 or rdi,r10
 .else
 xor rdi,r10
 .endif
.endm
.macro LinRedTailInit tail,op
Lv\tail:
 LinVecBin \op,8,9
 LinVecBin \op,10,11
 LinVecBin \op,8,10
 pshufd xmm15,xmm8,0x4e
 LinVecBin \op,8,15
 movq r10,xmm8
 LinRedScalar \op
.endm
.macro LinRedTailHead remain,done
Lv\remain:
 cmp r8,r9
 jge Lv\done
.endm
.macro LinRedTailAcc op,remain
 movq r10,xmm1
 LinRedScalar \op
 inc r8
 jmp Lv\remain
.endm
.macro LinRedEnd done,off
Lv\done:
 LinSpill rdi,\off
 LinSpill r8,(\off+8)
.endm

.macro LinRedArray off
 LinReload rsi,\off
 mov rsi,[rsi+16]
.endm
.macro LinRedCapture off
 LinReload r11,\off
 movq xmm7,r11
 punpcklqdq xmm7,xmm7
.endm
.macro LinVecCapture d
 movdqa xmm\d,xmm7
.endm
.macro LinVecLoad d
 movdqu xmm\d,[rsi+r10*8]
.endm
.macro LinVecLoadTail d
 movq xmm\d,[rsi+r10*8]
 punpcklqdq xmm\d,xmm\d
.endm
.macro LinStridedFill off
 LinReload rdi,\off
 LinReload rsi,(\off+8)
 LinReload rcx,(\off+16)
 LinReload rax,(\off+32)
 lea r8,[rcx+rcx]
 lea r9,[r8+rcx]
 cmp rsi,r9
 jb 2f
 mov r10,rsi
 sub r10,r9
1:
 cmp rdi,r10
 ja 2f
 mov [rdi],rax
 mov [rdi+rcx],rax
 mov [rdi+r8],rax
 mov [rdi+r9],rax
 lea rdi,[rdi+rcx*4]
 jmp 1b
2:
 cmp rdi,rsi
 ja 3f
 mov [rdi],rax
 add rdi,rcx
 jmp 2b
3:
 mov rax,rdi
.endm
.macro LinVecCountEq off,isne
 LinReload rdi,\off
 LinReload rcx,(\off+8)
 LinReload rdx,(\off+16)
 mov r11,rcx
 xor eax,eax
1:
 cmp rcx,4
 jb 2f
 xor r8d,r8d
 cmp [rdi],rdx
 sete r8b
 add rax,r8
 xor r9d,r9d
 cmp [rdi+8],rdx
 sete r9b
 add rax,r9
 xor r10d,r10d
 cmp [rdi+16],rdx
 sete r10b
 add rax,r10
 xor r8d,r8d
 cmp [rdi+24],rdx
 sete r8b
 add rax,r8
 add rdi,32
 sub rcx,4
 jmp 1b
2:
 test rcx,rcx
 jz 3f
 xor r8d,r8d
 cmp [rdi],rdx
 sete r8b
 add rax,r8
 add rdi,8
 dec rcx
 jmp 2b
3:
 .if \isne
 mov r8,r11
 sub r8,rax
 mov rax,r8
 .endif
.endm
