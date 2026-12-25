BITS 64
section .text
%include "compiler/state/arm64/emitter.inc"
%macro EXPORT 1
%ifidn __OUTPUT_FORMAT__,macho64
 global _%1
 _%1:
%else
 global %1
 %1:
%endif
 jmp a64_%1
%endmacro
EXPORT emit_word
EXPORT emit_rrr
EXPORT emit_imm64
EXPORT new_label
EXPORT bind_label
EXPORT emit_branch
EXPORT resolve_branches
%ifidn __OUTPUT_FORMAT__,elf64
section .note.GNU-stack noalloc noexec nowrite progbits
%endif
