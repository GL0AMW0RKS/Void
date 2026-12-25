BITS 64
section .text
%include "compiler/state/ir/builder.inc"
%include "compiler/state/arm64/emitter.inc"
%include "compiler/state/arm64/operands.inc"
; Export aliases with distinct internal labels on ELF.
%macro ALIAS 2
%ifidn __OUTPUT_FORMAT__,macho64
 global _%1
 _%1:
%else
 global %1
 %1:
%endif
 jmp %2
%endmacro
%include "compiler/state/arm64/instruction_select.inc"
%include "compiler/state/arm64/cfg_select.inc"
ALIAS compile_cfg,si_compile_cfg
ALIAS ir_reg,si_new_reg
ALIAS ir_block,si_new_block
ALIAS ir_append,si_append
ALIAS emit_mem,a64_emit_mem
ALIAS emit_addsub,a64_emit_addsub_imm
%ifidn __OUTPUT_FORMAT__,elf64
section .note.GNU-stack noalloc noexec nowrite progbits
%endif
