BITS 64
section .text
%include "compiler/state/ir/optimizer.inc"
%include "compiler/state/arm64/emitter.inc"
%include "compiler/state/arm64/operands.inc"
%include "compiler/state/arm64/cfg_select.inc"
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
ALIAS optimize,si_optimize
ALIAS compile_cfg,si_compile_cfg
%ifidn __OUTPUT_FORMAT__,elf64
section .note.GNU-stack noalloc noexec nowrite progbits
%endif
