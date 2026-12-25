; Direct little-endian AArch64 ELF64/Mach-O object serialization.
; NASM is used only as a binary data assembler; code.bin holds already
; emitted ARM64 instructions. The checked launcher generates the two lists.
BITS 64
ORG 0
%include "manifest.inc"
%if NSYMS < 1 || NSYMS > 65535 || NEXPORTS < 1 || NEXPORTS > NSYMS || NRELOCS > 65535
 %error object manifest out of range
%endif

%ifdef OBJECT_MACHO
; mach_header_64
dd 0xfeedfacf,0x0100000c,0,1,4
dd commands_end-commands,0,0
commands:
; LC_SEGMENT_64 with one executable __TEXT,__text section.
dd 0x19,152
times 16 db 0
dq 0,text_end-text_start,text_start,text_end-text_start
dd 7,7,1,0
db "__text",0
times 9 db 0
db "__TEXT",0
times 9 db 0
dq 0,text_end-text_start
dd text_start,2
%if NRELOCS > 0
 dd rel_start
%else
 dd 0
%endif
dd NRELOCS,0x80000400,0,0,0
; LC_BUILD_VERSION (macOS 11, standard ARM64 minimum)
dd 0x32,24,1,0x000b0000,0x000b0000,0
; LC_SYMTAB / LC_DYSYMTAB.
dd 2,24,sym_start,NSYMS,str_start,str_end-str_start
dd 0xb,80,0,0,0,NEXPORTS,NEXPORTS,NSYMS-NEXPORTS
times 12 dd 0
commands_end:
align 4,db 0
text_start: incbin "code.bin"
text_end:
align 4,db 0
rel_start:
%macro OBJ_REL 5
 dd %1,(%2) | ((%5)<<24) | (2<<25) | (1<<27) | ((%4)<<28)
%endmacro
%include "relocs_desc.inc"
%unmacro OBJ_REL 5
rel_end:
align 8,db 0
sym_start:
%macro OBJ_SYM 4
 dd sym_name_%+%1-str_start
 %if %1 < NEXPORTS
  db 0x0f,1
 %else
  db 1,0
 %endif
 dw 0
 dq %3
%endmacro
%include "symbols.inc"
%unmacro OBJ_SYM 4
sym_end:
%else
; ELF64 ET_REL, EM_AARCH64.
db 0x7f,"ELF",2,1,1
times 16-($-$$) db 0
dw 1,183
dd 1
dq 0,0,sh_start
dd 0
dw 64,0,0,64,7,5
align 4,db 0
text_start: incbin "code.bin"
text_end:
align 8,db 0
rel_start:
%macro OBJ_REL 5
 dq %1,((%2+2)<<32) | (%3),0
%endmacro
%include "relocs.inc"
%unmacro OBJ_REL 5
rel_end:
align 8,db 0
sym_start:
times 24 db 0 ; STN_UNDEF
dd 0
db 3,0
dw 1
dq 0,0 ; local STT_SECTION
%macro OBJ_SYM 4
 dd sym_name_%+%1-str_start
 %if %1 < NEXPORTS
  db 0x12,0
  dw 1
  dq %3,%4
 %else
  db 0x10,0
  dw 0
  dq 0,0
 %endif
%endmacro
%include "symbols.inc"
%unmacro OBJ_SYM 4
sym_end:
%endif

str_start:
db 0
%macro OBJ_SYM 4
 sym_name_%+%1: db %2,0
%endmacro
%include "symbols.inc"
%unmacro OBJ_SYM 4
str_end:

%ifndef OBJECT_MACHO
shstr_start:
db 0
n_text: db ".text",0
n_rela: db ".rela.text",0
n_sym: db ".symtab",0
n_str: db ".strtab",0
n_shstr: db ".shstrtab",0
n_stack: db ".note.GNU-stack",0
shstr_end:
align 8,db 0
sh_start:
times 64 db 0
; name,type,flags,offset,size,link,info,alignment,entry_size
%macro SHDR 9
 dd %1-shstr_start,%2
 dq %3,0,%4,%5
 dd %6,%7
 dq %8,%9
%endmacro
SHDR n_text,1,6,text_start,text_end-text_start,0,0,4,0
SHDR n_rela,4,0x40,rel_start,rel_end-rel_start,3,1,8,24
SHDR n_sym,2,0,sym_start,sym_end-sym_start,4,2,8,24
SHDR n_str,3,0,str_start,str_end-str_start,0,0,1,0
SHDR n_shstr,3,0,shstr_start,shstr_end-shstr_start,0,0,1,0
SHDR n_stack,1,0,shstr_end,0,0,0,1,0
%endif
