%ifndef VOID_A64_ENCODER_INC
%define VOID_A64_ENCODER_INC
%include "compiler/state/arm64/registers.inc"
%macro A64_CHECK_REG 1
    %if (%1) < 0 || (%1) > 31
    %error Invalid AArch64 register
    %endif
%endmacro
%macro A64_CHECK_UIMM 2
    %if (%1) < 0 || (%1) >= (1 << (%2))
    %error Unsigned immediate out of range
    %endif
%endmacro
%macro A64_CHECK_SIMM 2
    %if (%1) < -(1 << ((%2)-1)) || (%1) >= (1 << ((%2)-1))
    %error Signed immediate out of range
    %endif
%endmacro
%macro A64_WORD 1
    dd (%1)
%endmacro
%macro A64_RRR 4
    A64_CHECK_REG %2
    A64_CHECK_REG %3
    A64_CHECK_REG %4
    A64_WORD ((%1) | ((%4)<<16) | ((%3)<<5) | (%2))
%endmacro
%macro A64_MOVZ 3
    A64_CHECK_REG %1
    A64_CHECK_UIMM %2,16
    A64_CHECK_UIMM %3,2
    A64_WORD (0xd2800000 | ((%3)<<21) | ((%2)<<5) | (%1))
%endmacro
%macro A64_MOVK 3
    A64_CHECK_REG %1
    A64_CHECK_UIMM %2,16
    A64_CHECK_UIMM %3,2
    A64_WORD (0xf2800000 | ((%3)<<21) | ((%2)<<5) | (%1))
%endmacro
%macro A64_MOVN 3
    A64_CHECK_REG %1
    A64_CHECK_UIMM %2,16
    A64_CHECK_UIMM %3,2
    A64_WORD (0x92800000 | ((%3)<<21) | ((%2)<<5) | (%1))
%endmacro
%macro A64_MOV_IMM64 2
    A64_MOVZ %1, ((%2)&0xffff),0
    %if (((%2)>>16)&0xffff)
    A64_MOVK %1, (((%2)>>16)&0xffff),1
    %endif
    %if (((%2)>>32)&0xffff)
    A64_MOVK %1, (((%2)>>32)&0xffff),2
    %endif
    %if (((%2)>>48)&0xffff)
    A64_MOVK %1, (((%2)>>48)&0xffff),3
    %endif
%endmacro
%macro A64_MOV 2
    A64_RRR 0xaa000000,%1,A64_XZR,%2
%endmacro
%macro A64_ADD 3
    A64_RRR 0x8b000000,%1,%2,%3
%endmacro
%macro A64_SUB 3
    A64_RRR 0xcb000000,%1,%2,%3
%endmacro
%macro A64_ADDS 3
    A64_RRR 0xab000000,%1,%2,%3
%endmacro
%macro A64_SUBS 3
    A64_RRR 0xeb000000,%1,%2,%3
%endmacro
%macro A64_MUL 3
    A64_RRR 0x9b007c00,%1,%2,%3
%endmacro
%macro A64_UDIV 3
    A64_RRR 0x9ac00800,%1,%2,%3
%endmacro
%macro A64_SDIV 3
    A64_RRR 0x9ac00c00,%1,%2,%3
%endmacro
%macro A64_AND 3
    A64_RRR 0x8a000000,%1,%2,%3
%endmacro
%macro A64_ORR 3
    A64_RRR 0xaa000000,%1,%2,%3
%endmacro
%macro A64_EOR 3
    A64_RRR 0xca000000,%1,%2,%3
%endmacro
%macro A64_LSLV 3
    A64_RRR 0x9ac02000,%1,%2,%3
%endmacro
%macro A64_LSRV 3
    A64_RRR 0x9ac02400,%1,%2,%3
%endmacro
%macro A64_ASRV 3
    A64_RRR 0x9ac02800,%1,%2,%3
%endmacro
%macro A64_ADDI 3
    A64_CHECK_REG %1
    A64_CHECK_REG %2
    A64_CHECK_UIMM %3,12
    A64_WORD (0x91000000 | ((%3)<<10) | ((%2)<<5) | (%1))
%endmacro
%macro A64_SUBI 3
    A64_CHECK_REG %1
    A64_CHECK_REG %2
    A64_CHECK_UIMM %3,12
    A64_WORD (0xd1000000 | ((%3)<<10) | ((%2)<<5) | (%1))
%endmacro
%macro A64_MSUB 4
    A64_CHECK_REG %1
    A64_CHECK_REG %2
    A64_CHECK_REG %3
    A64_CHECK_REG %4
    A64_WORD (0x9b008000 | ((%3)<<16) | ((%4)<<10) | ((%2)<<5) | (%1))
%endmacro
%macro A64_CMP 2
    A64_SUBS A64_XZR,%1,%2
%endmacro
%macro A64_CMPI 2
    A64_CHECK_REG %1
    A64_CHECK_UIMM %2,12
    A64_WORD (0xf100001f | ((%2)<<10) | ((%1)<<5))
%endmacro
%macro A64_CSEL 4
    A64_CHECK_REG %1
    A64_CHECK_REG %2
    A64_CHECK_REG %3
    A64_CHECK_UIMM %4,4
    A64_WORD (0x9a800000 | ((%3)<<16) | ((%4)<<12) | ((%2)<<5) | (%1))
%endmacro
%macro A64_MEM 5
    A64_CHECK_REG %2
    A64_CHECK_REG %3
    %if ((%4) % (%5)) != 0
    %error Unaligned memory offset
    %endif
    A64_CHECK_UIMM ((%4)/(%5)),12
    A64_WORD ((%1) | (((%4)/(%5))<<10) | ((%3)<<5) | (%2))
%endmacro
%macro A64_STR64 3
    A64_MEM 0xf9000000,%1,%2,%3,8
%endmacro
%macro A64_LDR64 3
    A64_MEM 0xf9400000,%1,%2,%3,8
%endmacro
%macro A64_STR32 3
    A64_MEM 0xb9000000,%1,%2,%3,4
%endmacro
%macro A64_LDR32 3
    A64_MEM 0xb9400000,%1,%2,%3,4
%endmacro
%macro A64_STR16 3
    A64_MEM 0x79000000,%1,%2,%3,2
%endmacro
%macro A64_LDR16 3
    A64_MEM 0x79400000,%1,%2,%3,2
%endmacro
%macro A64_STR8 3
    A64_MEM 0x39000000,%1,%2,%3,1
%endmacro
%macro A64_LDR8 3
    A64_MEM 0x39400000,%1,%2,%3,1
%endmacro
%macro A64_B 1
    %if ((%1)&3) != 0
    %error Unaligned branch
    %endif
    A64_CHECK_SIMM ((%1)//4),26
    A64_WORD (0x14000000 | (((%1)//4)&0x3ffffff))
%endmacro
%macro A64_BL 1
    %if ((%1)&3) != 0
    %error Unaligned branch
    %endif
    A64_CHECK_SIMM ((%1)//4),26
    A64_WORD (0x94000000 | (((%1)//4)&0x3ffffff))
%endmacro
%macro A64_BCOND 2
    A64_CHECK_UIMM %1,4
    %if ((%2)&3) != 0
    %error Unaligned branch
    %endif
    A64_CHECK_SIMM ((%2)//4),19
    A64_WORD (0x54000000 | ((((%2)//4)&0x7ffff)<<5) | (%1))
%endmacro
%macro A64_BR 1
    A64_CHECK_REG %1
    A64_WORD (0xd61f0000 | ((%1)<<5))
%endmacro
%macro A64_BLR 1
    A64_CHECK_REG %1
    A64_WORD (0xd63f0000 | ((%1)<<5))
%endmacro
%macro A64_RET 0
    A64_WORD 0xd65f03c0
%endmacro
%macro A64_NOP 0
    A64_WORD 0xd503201f
%endmacro
%macro A64_SVC 1
    A64_CHECK_UIMM %1,16
    A64_WORD (0xd4000001 | ((%1)<<5))
%endmacro
%macro A64_BRK 1
    A64_CHECK_UIMM %1,16
    A64_WORD (0xd4200000 | ((%1)<<5))
%endmacro
%endif
