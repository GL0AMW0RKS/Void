; voidlink (multi-object) — 100% hand-written x86-64 COFF (.obj) to PE32+ (.exe) linker.
;
; Links N Win64 AMD64 COFF objects (up to 16), merges .text / .rdata+.data / .bss,
; resolves intra-object and cross-object symbols, synthesizes a kernel32.dll Import
; Directory + ILT + IAT + Hint/Name table + 6-byte IAT jump thunks, applies all
; AMD64 relocations (ADDR64, ADDR32, ADDR32NB, REL32..REL32_5), and writes a runnable
; PE32+ executable with ZERO Python and ZERO link.exe.

BITS 64
DEFAULT REL

global multilink_main
extern read_entire_file
extern file_open_write
extern file_write
extern file_close
extern GetStdHandle
extern WriteFile
extern ExitProcess

%define IMAGE_BASE       0x140000000
%define SECT_ALIGN       0x1000
%define FILE_ALIGN       0x200
%define MAX_OBJS         16
%define MAX_SECS_PER_OBJ 16
%define MAX_GSYMS        2048
%define MAX_IMPORTS      64

section .data
    ml_dll_name      db "kernel32.dll", 0
    ml_entry_start   db "_start", 0
    ml_entry_main    db "main", 0
    ml_imp_prefix    db "__imp_", 0
    ml_s_text        db ".text", 0
    ml_s_data        db ".data", 0
    ml_s_rdata       db ".rdata", 0
    ml_s_bss         db ".bss", 0
    ml_s_idata       db ".idata", 0

    ; Summary output strings
    ml_msg_head      db "multilink: objects=", 0
    ml_msg_relocs    db " relocs=", 0
    ml_msg_imports   db " imports=", 0
    ml_msg_entry     db " entry=", 0
    ml_msg_pe        db " pe=", 0
    ml_msg_imp_line  db "IMP ", 0
    ml_msg_space     db " ", 0
    ml_msg_nl        db 10, 0
    ml_msg_err_read  db "multilink: failed to read object", 10, 0
    ml_msg_err_unres db "multilink: unresolved symbol: ", 0
    ml_msg_err_write db "multilink: failed to write PE", 10, 0
    ml_hex_digits    db "0123456789abcdef"

    ; Allowed kernel32.dll exports (NUL-separated, double-NUL terminated)
    ml_k32_list:
        db "GetStdHandle", 0
        db "WriteFile", 0
        db "ReadFile", 0
        db "ExitProcess", 0
        db "CreateFileA", 0
        db "GetFileSize", 0
        db "CloseHandle", 0
        db "GetCommandLineA", 0
        db "GetProcessHeap", 0
        db "HeapAlloc", 0
        db "HeapFree", 0
        db "VirtualAlloc", 0
        db "VirtualFree", 0
        db "LoadLibraryA", 0
        db "GetProcAddress", 0
        db 0

section .bss
    ml_stdout_h      resq 1
    ml_out_path      resb 256
    ml_in_paths      resb MAX_OBJS * 256
    ml_num_objs      resq 1

    ; Raw COFF input pool (1 MiB)
    ml_obj_pool      resb 1048576
    ml_obj_pool_pos  resq 1

    ; Per-object metadata (16 objects)
    ml_obj_base      resq MAX_OBJS
    ml_obj_size      resq MAX_OBJS
    ml_obj_nsec      resq MAX_OBJS
    ml_obj_sec_hdr   resq MAX_OBJS
    ml_obj_symtab    resq MAX_OBJS
    ml_obj_nsym      resq MAX_OBJS
    ml_obj_strtab    resq MAX_OBJS

    ; Section placement: indexed by (oi * MAX_SECS_PER_OBJ + si)
    ; kind: 0=none, 1=text, 2=data, 3=bss
    ml_sec_kind      resq MAX_OBJS * MAX_SECS_PER_OBJ
    ml_sec_off       resq MAX_OBJS * MAX_SECS_PER_OBJ

    ; Merged section buffers
    ml_merged_text   resb 524288
    ml_text_len      resq 1
    ml_merged_data   resb 262144
    ml_data_len      resq 1
    ml_bss_total     resq 1

    ; Section RVAs
    ml_text_rva      resq 1
    ml_data_rva      resq 1
    ml_bss_rva       resq 1
    ml_idata_rva     resq 1
    ml_entry_rva     resq 1
    ml_image_size    resq 1

    ; Global symbol table (defined externals across all objects)
    ml_gsym_count    resq 1
    ml_gsym_name_ptr resq MAX_GSYMS
    ml_gsym_kind     resq MAX_GSYMS
    ml_gsym_off      resq MAX_GSYMS
    ml_gsym_names    resb 65536
    ml_gsym_name_pos resq 1

    ; Kernel32 import table
    ml_imp_count     resq 1
    ml_imp_name_ptr  resq MAX_IMPORTS
    ml_imp_iat_rva   resq MAX_IMPORTS
    ml_imp_thunk_rva resq MAX_IMPORTS
    ml_imp_hint_rva  resq MAX_IMPORTS
    ml_imp_names     resb 4096
    ml_imp_name_pos  resq 1

    ; .idata buffer
    ml_idata_buf     resb 8192
    ml_idata_len     resq 1

    ; Output PE buffer (1 MiB)
    ml_pe_buf        resb 1048576
    ml_pe_len        resq 1
    ml_reloc_count   resq 1

    ; Scratch buffers
    ml_sym_tmp       resb 256
    ml_num_buf       resb 32
    ml_written_tmp   resq 1

section .text

; ---------------------------------------------------------------------------
; Utility helpers
; ---------------------------------------------------------------------------

; ml_print_str(rdi = cstr)
ml_print_str:
    push rbx
    push rsi
    mov rsi, rdi
    xor rbx, rbx
.len_loop:
    cmp byte [rsi + rbx], 0
    je .len_done
    inc rbx
    jmp .len_loop
.len_done:
    test rbx, rbx
    jz .ret
    mov rcx, [ml_stdout_h]
    mov rdx, rsi
    mov r8, rbx
    lea r9, [ml_written_tmp]
    sub rsp, 40
    mov qword [rsp + 32], 0
    call WriteFile
    add rsp, 40
.ret:
    pop rsi
    pop rbx
    ret

; ml_print_dec(rdi = unsigned int64)
ml_print_dec:
    push rbx
    push r12
    mov rax, rdi
    lea rbx, [ml_num_buf + 31]
    mov byte [rbx], 0
    test rax, rax
    jnz .loop
    dec rbx
    mov byte [rbx], '0'
    jmp .emit
.loop:
    test rax, rax
    jz .emit
    xor rdx, rdx
    mov rcx, 10
    div rcx
    add dl, '0'
    dec rbx
    mov [rbx], dl
    jmp .loop
.emit:
    mov rdi, rbx
    call ml_print_str
    pop r12
    pop rbx
    ret

; ml_print_hex(rdi = unsigned int64)
ml_print_hex:
    push rbx
    push r12
    mov rax, rdi
    lea rbx, [ml_num_buf + 31]
    mov byte [rbx], 0
    lea r12, [ml_hex_digits]
    test rax, rax
    jnz .loop
    dec rbx
    mov byte [rbx], '0'
    jmp .emit
.loop:
    test rax, rax
    jz .emit
    mov rcx, rax
    and rcx, 15
    mov dl, [r12 + rcx]
    dec rbx
    mov [rbx], dl
    shr rax, 4
    jmp .loop
.emit:
    mov rdi, rbx
    call ml_print_str
    pop r12
    pop rbx
    ret

; ml_streq(rdi = s1, rsi = s2) -> rax = 1 if equal, 0 else
ml_streq:
    xor rcx, rcx
.lp:
    mov al, [rdi + rcx]
    mov dl, [rsi + rcx]
    cmp al, dl
    jne .no
    test al, al
    jz .yes
    inc rcx
    jmp .lp
.yes:
    mov rax, 1
    ret
.no:
    xor rax, rax
    ret

; ml_starts_with(rdi = s, rsi = prefix) -> rax = 1 if s starts with prefix
ml_starts_with:
    xor rcx, rcx
.lp:
    mov dl, [rsi + rcx]
    test dl, dl
    jz .yes
    mov al, [rdi + rcx]
    cmp al, dl
    jne .no
    inc rcx
    jmp .lp
.yes:
    mov rax, 1
    ret
.no:
    xor rax, rax
    ret

; ml_strlen(rdi = s) -> rax = len
ml_strlen:
    xor rax, rax
.lp:
    cmp byte [rdi + rax], 0
    je .done
    inc rax
    jmp .lp
.done:
    ret

; ml_memcpy(rdi = dst, rsi = src, rdx = count)
ml_memcpy:
    test rdx, rdx
    jz .done
    mov rcx, rdx
    rep movsb
.done:
    ret

; ml_memset(rdi = dst, sil = byte, rdx = count)
ml_memset:
    test rdx, rdx
    jz .done
    mov al, sil
    mov rcx, rdx
    rep stosb
.done:
    ret

; ml_extract_sym_name(rdi = sym_entry_ptr, rsi = strtab_ptr, rdx = dst_buf)
; Iron Law 10: inline 8-byte names are NOT guaranteed NUL-terminated!
ml_extract_sym_name:
    push rbx
    push r12
    mov rbx, rdi
    mov r12, rdx
    mov eax, [rbx]
    test eax, eax
    jnz .inline
    ; Long name in string table at offset [rbx+4]
    mov eax, [rbx + 4]
    lea rcx, [rsi + rax]
    xor r8, r8
.copy_long:
    cmp r8, 254
    jae .term
    mov al, [rcx + r8]
    mov [r12 + r8], al
    test al, al
    jz .done
    inc r8
    jmp .copy_long
.inline:
    xor r8, r8
.copy_short:
    cmp r8, 8
    jae .term
    mov al, [rbx + r8]
    mov [r12 + r8], al
    test al, al
    jz .done
    inc r8
    jmp .copy_short
.term:
    mov byte [r12 + r8], 0
.done:
    pop r12
    pop rbx
    ret

; ml_find_gsym(rdi = name) -> rax = index or -1
ml_find_gsym:
    push rbx
    push r12
    push r13
    push r14
    mov r12, rdi
    mov r13, [ml_gsym_count]
    lea r14, [ml_gsym_name_ptr]
    xor rbx, rbx
.lp:
    cmp rbx, r13
    jae .not_found
    mov rdi, r12
    mov rsi, [r14 + rbx*8]
    call ml_streq
    test rax, rax
    jnz .found
    inc rbx
    jmp .lp
.found:
    mov rax, rbx
    pop r14
    pop r13
    pop r12
    pop rbx
    ret
.not_found:
    mov rax, -1
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ml_add_gsym(rdi = name, rsi = kind, rdx = off_in_kind)
ml_add_gsym:
    push rbx
    push r12
    push r13
    push r14
    mov r12, rdi
    mov r13, rsi
    mov r14, rdx
    ; Check duplicate (keep first definition, matching setdefault)
    call ml_find_gsym
    cmp rax, 0
    jge .done
    mov rbx, [ml_gsym_count]
    cmp rbx, MAX_GSYMS
    jae .done
    ; Copy name into ml_gsym_names pool
    mov rdi, r12
    call ml_strlen
    inc rax
    mov rcx, [ml_gsym_name_pos]
    lea r8, [ml_gsym_names]
    lea r9, [r8 + rcx]
    mov rdi, r9
    mov rsi, r12
    mov rdx, rax
    push r9
    push rax
    call ml_memcpy
    pop rax
    pop r9
    add [ml_gsym_name_pos], rax
    ; Store metadata
    lea r8, [ml_gsym_name_ptr]
    mov [r8 + rbx*8], r9
    lea r8, [ml_gsym_kind]
    mov [r8 + rbx*8], r13
    lea r8, [ml_gsym_off]
    mov [r8 + rbx*8], r14
    inc qword [ml_gsym_count]
.done:
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ml_is_k32_export(rdi = name) -> rax = 1 if known kernel32 export, 0 else
ml_is_k32_export:
    push rbx
    push r12
    mov r12, rdi
    lea rbx, [ml_k32_list]
.lp:
    cmp byte [rbx], 0
    je .no
    mov rdi, r12
    mov rsi, rbx
    call ml_streq
    test rax, rax
    jnz .yes
    mov rdi, rbx
    call ml_strlen
    add rbx, rax
    inc rbx
    jmp .lp
.yes:
    mov rax, 1
    pop r12
    pop rbx
    ret
.no:
    xor rax, rax
    pop r12
    pop rbx
    ret

; ml_find_import(rdi = name) -> rax = index or -1
ml_find_import:
    push rbx
    push r12
    push r13
    push r14
    mov r12, rdi
    mov r13, [ml_imp_count]
    lea r14, [ml_imp_name_ptr]
    xor rbx, rbx
.lp:
    cmp rbx, r13
    jae .not_found
    mov rdi, r12
    mov rsi, [r14 + rbx*8]
    call ml_streq
    test rax, rax
    jnz .found
    inc rbx
    jmp .lp
.found:
    mov rax, rbx
    pop r14
    pop r13
    pop r12
    pop rbx
    ret
.not_found:
    mov rax, -1
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

; ml_add_import(rdi = name) -> rax = index
ml_add_import:
    push rbx
    push r12
    mov r12, rdi
    call ml_find_import
    cmp rax, 0
    jge .done
    mov rbx, [ml_imp_count]
    mov rdi, r12
    call ml_strlen
    inc rax
    mov rcx, [ml_imp_name_pos]
    lea r8, [ml_imp_names]
    lea r9, [r8 + rcx]
    mov rdi, r9
    mov rsi, r12
    mov rdx, rax
    push r9
    push rax
    call ml_memcpy
    pop rax
    pop r9
    add [ml_imp_name_pos], rax
    lea r8, [ml_imp_name_ptr]
    mov [r8 + rbx*8], r9
    inc qword [ml_imp_count]
    mov rax, rbx
.done:
    pop r12
    pop rbx
    ret

; ml_kind_rva(rdi = kind 1/2/3) -> rax = base RVA
ml_kind_rva:
    cmp rdi, 1
    je .t
    cmp rdi, 2
    je .d
    mov rax, [ml_bss_rva]
    ret
.t:
    mov rax, [ml_text_rva]
    ret
.d:
    mov rax, [ml_data_rva]
    ret

; ---------------------------------------------------------------------------
; Parse command line: "multilink /o0.obj,/o1.obj,... /out.exe"
; rdi = cmdline ptr
; ---------------------------------------------------------------------------
ml_parse_cmdline:
    push rbx
    push r12
    push r13
    mov rsi, rdi
    ; Skip program name token
.skip_prog:
    mov al, [rsi]
    test al, al
    jz .done
    cmp al, ' '
    je .skip_sp1
    inc rsi
    jmp .skip_prog
.skip_sp1:
    cmp byte [rsi], ' '
    jne .read_objs
    inc rsi
    jmp .skip_sp1
.read_objs:
    xor r12, r12                    ; obj index
.obj_loop:
    mov al, [rsi]
    test al, al
    jz .done
    cmp al, ' '
    je .skip_sp2
    cmp r12, MAX_OBJS
    jae .skip_to_sp2
    ; dst = ml_in_paths + r12 * 256
    mov rax, r12
    shl rax, 8
    lea rbx, [ml_in_paths]
    add rbx, rax
    xor r13, r13
.copy_obj:
    mov al, [rsi]
    test al, al
    jz .end_obj
    cmp al, ','
    je .comma_obj
    cmp al, ' '
    je .end_obj
    mov [rbx + r13], al
    inc r13
    inc rsi
    jmp .copy_obj
.comma_obj:
    mov byte [rbx + r13], 0
    inc r12
    inc rsi
    jmp .obj_loop
.end_obj:
    mov byte [rbx + r13], 0
    test r13, r13
    jz .skip_sp2
    inc r12
    jmp .skip_sp2
.skip_to_sp2:
    mov al, [rsi]
    test al, al
    jz .done
    cmp al, ' '
    je .skip_sp2
    inc rsi
    jmp .skip_to_sp2
.skip_sp2:
    mov [ml_num_objs], r12
.sp2_lp:
    cmp byte [rsi], ' '
    jne .read_out
    inc rsi
    jmp .sp2_lp
.read_out:
    lea rbx, [ml_out_path]
    xor r13, r13
.copy_out:
    mov al, [rsi]
    test al, al
    jz .end_out
    cmp al, ' '
    je .end_out
    cmp al, 10
    je .end_out
    cmp al, 13
    je .end_out
    mov [rbx + r13], al
    inc r13
    inc rsi
    jmp .copy_out
.end_out:
    mov byte [rbx + r13], 0
.done:
    pop r13
    pop r12
    pop rbx
    ret

; ---------------------------------------------------------------------------
; Main linker entry: multilink_main(rcx = cmdline)
; ---------------------------------------------------------------------------
multilink_main:
    push rbp
    mov rbp, rsp
    push rbx
    push r12
    push r13
    push r14
    push r15

    mov r12, rcx                    ; save cmdline

    ; Get stdout handle
    mov ecx, -11
    sub rsp, 40
    call GetStdHandle
    add rsp, 40
    mov [ml_stdout_h], rax

    ; Parse command line
    mov rdi, r12
    call ml_parse_cmdline

    ; -----------------------------------------------------------------------
    ; Phase 1: Read all COFF objects & merge sections
    ; -----------------------------------------------------------------------
    xor r12, r12                    ; oi = 0
.read_loop:
    cmp r12, [ml_num_objs]
    jae .read_done

    ; path = ml_in_paths + oi * 256
    mov rax, r12
    shl rax, 8
    lea rdi, [ml_in_paths]
    add rdi, rax
    mov rcx, [ml_obj_pool_pos]
    lea rsi, [ml_obj_pool]
    add rsi, rcx
    mov rdx, 1048576
    sub rdx, rcx
    call read_entire_file
    test rax, rax
    jz .err_read

    ; Save object base & size
    mov rcx, [ml_obj_pool_pos]
    lea rbx, [ml_obj_pool]
    add rbx, rcx                    ; rbx = obj_base
    lea r8, [ml_obj_base]
    mov [r8 + r12*8], rbx
    lea r8, [ml_obj_size]
    mov [r8 + r12*8], rax
    ; Advance pool pos aligned to 16
    add rax, 15
    and rax, ~15
    add [ml_obj_pool_pos], rax

    ; Parse COFF header at [rbx]
    movzx r13, word [rbx + 2]       ; nsec
    lea r8, [ml_obj_nsec]
    mov [r8 + r12*8], r13
    mov eax, [rbx + 8]              ; PointerToSymbolTable
    lea r9, [rbx + rax]
    lea r8, [ml_obj_symtab]
    mov [r8 + r12*8], r9
    mov eax, [rbx + 12]             ; NumberOfSymbols
    lea r8, [ml_obj_nsym]
    mov [r8 + r12*8], rax
    imul rax, 18
    add r9, rax                     ; r9 = strtab
    lea r8, [ml_obj_strtab]
    mov [r8 + r12*8], r9
    movzx eax, word [rbx + 16]      ; SizeOfOptionalHeader
    lea r14, [rbx + 20 + rax]       ; r14 = first section header
    lea r8, [ml_obj_sec_hdr]
    mov [r8 + r12*8], r14

    ; Iterate sections si = 0 .. nsec-1
    xor r15, r15
.sec_merge_loop:
    cmp r15, r13
    jae .next_obj_read
    ; sh = r14 + si * 40
    mov rax, r15
    imul rax, 40
    lea rcx, [r14 + rax]            ; rcx = section header ptr

    ; Classify section: check name / characteristics at [rcx+36]
    mov edx, [rcx + 36]             ; chars
    ; Default kind = 0
    xor r8, r8
    ; Check .text or CNT_CODE (0x20)
    cmp dword [rcx], 0x7865742e     ; ".tex"
    je .is_text
    test edx, 0x20
    jnz .is_text
    ; Check .bss or CNT_UNINITIALIZED_DATA (0x80)
    cmp dword [rcx], 0x7373622e     ; ".bss"
    je .is_bss
    test edx, 0x80
    jnz .is_bss
    ; Check .data / .rdata or CNT_INITIALIZED_DATA (0x40)
    cmp dword [rcx], 0x7461642e     ; ".dat"
    je .is_data
    cmp dword [rcx], 0x6164722e     ; ".rda"
    je .is_data
    test edx, 0x40
    jnz .is_data
    jmp .next_sec_merge

.is_text:
    mov rax, [ml_text_len]
    mov r9, rax
    add r9, 15
    and r9, ~15                     ; aligned offset
    mov rdx, r9
    sub rdx, rax
    test rdx, rdx
    jz .text_pad_done
    lea rdi, [ml_merged_text]
    add rdi, rax
    mov sil, 0x90
    push rcx
    push r9
    call ml_memset
    pop r9
    pop rcx
.text_pad_done:
    ; Record placement [oi*16 + si]
    mov rax, r12
    shl rax, 4
    add rax, r15
    lea r8, [ml_sec_kind]
    mov qword [r8 + rax*8], 1
    lea r8, [ml_sec_off]
    mov [r8 + rax*8], r9
    ; Copy raw bytes if rawsize > 0 && rawptr > 0
    mov edx, [rcx + 16]             ; SizeOfRawData
    mov eax, [rcx + 20]             ; PointerToRawData
    test edx, edx
    jz .text_len_upd
    test eax, eax
    jz .text_len_upd
    lea rdi, [ml_merged_text]
    add rdi, r9
    lea rsi, [rbx + rax]
    push r9
    push rdx
    call ml_memcpy
    pop rdx
    pop r9
.text_len_upd:
    add r9, rdx
    mov [ml_text_len], r9
    jmp .next_sec_merge

.is_data:
    mov rax, [ml_data_len]
    mov r9, rax
    add r9, 15
    and r9, ~15
    mov rdx, r9
    sub rdx, rax
    test rdx, rdx
    jz .data_pad_done
    lea rdi, [ml_merged_data]
    add rdi, rax
    xor sil, sil
    push rcx
    push r9
    call ml_memset
    pop r9
    pop rcx
.data_pad_done:
    mov rax, r12
    shl rax, 4
    add rax, r15
    lea r8, [ml_sec_kind]
    mov qword [r8 + rax*8], 2
    lea r8, [ml_sec_off]
    mov [r8 + rax*8], r9
    mov edx, [rcx + 16]             ; SizeOfRawData
    mov eax, [rcx + 20]             ; PointerToRawData
    test edx, edx
    jz .data_len_upd
    test eax, eax
    jz .data_len_upd
    lea rdi, [ml_merged_data]
    add rdi, r9
    lea rsi, [rbx + rax]
    push r9
    push rdx
    call ml_memcpy
    pop rdx
    pop r9
.data_len_upd:
    add r9, rdx
    mov [ml_data_len], r9
    jmp .next_sec_merge

.is_bss:
    mov r9, [ml_bss_total]
    add r9, 15
    and r9, ~15
    mov rax, r12
    shl rax, 4
    add rax, r15
    lea r8, [ml_sec_kind]
    mov qword [r8 + rax*8], 3
    lea r8, [ml_sec_off]
    mov [r8 + rax*8], r9
    mov eax, [rcx + 8]              ; VirtualSize
    mov edx, [rcx + 16]             ; SizeOfRawData
    cmp eax, edx
    cmovb eax, edx
    add r9, rax
    mov [ml_bss_total], r9
    jmp .next_sec_merge

.next_sec_merge:
    inc r15
    jmp .sec_merge_loop

.next_obj_read:
    inc r12
    jmp .read_loop
.read_done:

    ; -----------------------------------------------------------------------
    ; Phase 2: Collect all defined external global symbols
    ; -----------------------------------------------------------------------
    xor r12, r12                    ; oi = 0
.gsym_obj_loop:
    cmp r12, [ml_num_objs]
    jae .gsym_done
    lea r8, [ml_obj_symtab]
    mov r13, [r8 + r12*8]           ; symtab
    lea r8, [ml_obj_nsym]
    mov r14, [r8 + r12*8]           ; nsym
    lea r8, [ml_obj_strtab]
    mov r15, [r8 + r12*8]           ; strtab
    xor rbx, rbx                    ; sym idx
.gsym_loop:
    cmp rbx, r14
    jae .gsym_next_obj
    mov rax, rbx
    imul rax, 18
    lea rcx, [r13 + rax]            ; sym entry
    movsx edx, word [rcx + 12]      ; secnum (signed 16-bit)
    movzx r8d, byte [rcx + 16]      ; sclass
    movzx r9d, byte [rcx + 17]      ; naux
    cmp edx, 0
    jle .gsym_skip
    cmp r8d, 2                      ; IMAGE_SYM_CLASS_EXTERNAL
    jne .gsym_skip
    ; Check placement of (oi, secnum-1)
    dec edx
    mov rax, r12
    shl rax, 4
    add rax, rdx
    lea r10, [ml_sec_kind]
    mov rsi, [r10 + rax*8]          ; kind
    test rsi, rsi
    jz .gsym_skip
    lea r10, [ml_sec_off]
    mov rdx, [r10 + rax*8]          ; sec_off
    mov eax, [rcx + 8]              ; sym.value
    add rdx, rax                    ; off_in_kind
    push r9
    push rsi
    push rdx
    mov rdi, rcx
    mov rsi, r15
    lea rdx, [ml_sym_tmp]
    call ml_extract_sym_name
    pop rdx
    pop rsi
    lea rdi, [ml_sym_tmp]
    call ml_add_gsym
    pop r9
.gsym_skip:
    inc rbx
    add rbx, r9
    jmp .gsym_loop
.gsym_next_obj:
    inc r12
    jmp .gsym_obj_loop
.gsym_done:

    ; -----------------------------------------------------------------------
    ; Phase 3: Collect unresolved external symbols (kernel32 imports)
    ; -----------------------------------------------------------------------
    xor r12, r12                    ; oi
.imp_obj_loop:
    cmp r12, [ml_num_objs]
    jae .imp_done
    lea r8, [ml_obj_nsec]
    mov r13, [r8 + r12*8]
    xor r14, r14                    ; si
.imp_sec_loop:
    cmp r14, r13
    jae .imp_next_obj
    mov rax, r12
    shl rax, 4
    add rax, r14
    lea r8, [ml_sec_kind]
    cmp qword [r8 + rax*8], 0
    je .imp_next_sec

    lea r8, [ml_obj_sec_hdr]
    mov rcx, [r8 + r12*8]
    mov rax, r14
    imul rax, 40
    add rcx, rax
    movzx r15d, word [rcx + 32]     ; NumberOfRelocations
    mov eax, [rcx + 24]             ; PointerToRelocations
    test r15d, r15d
    jz .imp_next_sec
    lea r8, [ml_obj_base]
    mov rbx, [r8 + r12*8]
    add rbx, rax                    ; reloc array ptr
    xor rcx, rcx                    ; r = 0
.imp_rel_loop:
    cmp rcx, r15
    jae .imp_next_sec
    push rcx
    mov rax, rcx
    imul rax, 10
    mov edx, [rbx + rax + 4]        ; symidx
    ; sym = symtab + symidx * 18
    lea r8, [ml_obj_symtab]
    mov rdi, [r8 + r12*8]
    imul rdx, 18
    add rdi, rdx
    movsx eax, word [rdi + 12]      ; secnum
    test eax, eax
    jnz .imp_rel_next               ; defined in this object
    lea r8, [ml_obj_strtab]
    mov rsi, [r8 + r12*8]
    lea rdx, [ml_sym_tmp]
    call ml_extract_sym_name
    ; Check global_syms
    lea rdi, [ml_sym_tmp]
    call ml_find_gsym
    cmp rax, 0
    jge .imp_rel_next
    ; Strip __imp_ if present
    lea rdi, [ml_sym_tmp]
    lea rsi, [ml_imp_prefix]
    call ml_starts_with
    lea rdi, [ml_sym_tmp]
    test rax, rax
    jz .imp_chk_base
    add rdi, 6
.imp_chk_base:
    push rdi
    call ml_find_gsym
    pop rdi
    cmp rax, 0
    jge .imp_rel_next
    ; Check kernel32 export
    push rdi
    call ml_is_k32_export
    pop rdi
    test rax, rax
    jz .err_unres
    call ml_add_import
.imp_rel_next:
    pop rcx
    inc rcx
    jmp .imp_rel_loop
.imp_next_sec:
    inc r14
    jmp .imp_sec_loop
.imp_next_obj:
    inc r12
    jmp .imp_obj_loop
.imp_done:

    ; -----------------------------------------------------------------------
    ; Phase 4: Compute section RVAs, build .idata, emit IAT jump thunks
    ; -----------------------------------------------------------------------
    mov qword [ml_text_rva], SECT_ALIGN
    mov rax, [ml_text_len]
    mov rcx, [ml_imp_count]
    imul rcx, 6
    add rax, rcx
    cmp rax, 1
    jae .t_nz
    mov rax, 1
.t_nz:
    add rax, SECT_ALIGN + SECT_ALIGN - 1
    and rax, ~(SECT_ALIGN - 1)
    mov [ml_data_rva], rax

    mov rcx, [ml_data_len]
    cmp rcx, 1
    jae .d_nz
    mov rcx, 1
.d_nz:
    add rax, rcx
    add rax, SECT_ALIGN - 1
    and rax, ~(SECT_ALIGN - 1)
    mov [ml_bss_rva], rax

    mov rcx, [ml_bss_total]
    cmp rcx, 1
    jae .b_nz
    mov rcx, 1
.b_nz:
    add rax, rcx
    add rax, SECT_ALIGN - 1
    and rax, ~(SECT_ALIGN - 1)
    mov [ml_idata_rva], rax

    ; Build .idata if ml_imp_count > 0
    mov r12, [ml_imp_count]
    test r12, r12
    jz .idata_done

    ; Layout:
    ;   ilt_off = 40
    ;   iat_off = 40 + (N+1)*8
    ;   str_off = iat_off + (N+1)*8
    mov r13, r12
    inc r13
    shl r13, 3                      ; (N+1)*8
    mov r14, 40                     ; ilt_off
    lea r15, [r14 + r13]            ; iat_off
    lea rbx, [r15 + r13]            ; str_off (cursor inside idata_buf)

    ; Write "kernel32.dll\0" at str_off
    lea rdi, [ml_idata_buf]
    add rdi, rbx
    lea rsi, [ml_dll_name]
    mov rdx, 13
    call ml_memcpy
    mov r8, rbx                     ; dll_name_off
    add rbx, 13

    ; Write Hint/Name entries for each import
    xor rcx, rcx
.hint_loop:
    cmp rcx, r12
    jae .hint_done
    ; 2-byte align rbx
    test rbx, 1
    jz .hint_aligned
    lea rdi, [ml_idata_buf]
    mov byte [rdi + rbx], 0
    inc rbx
.hint_aligned:
    mov rax, [ml_idata_rva]
    add rax, rbx
    lea r9, [ml_imp_hint_rva]
    mov [r9 + rcx*8], rax
    ; 2 zero bytes (hint = 0)
    lea rdi, [ml_idata_buf]
    mov word [rdi + rbx], 0
    add rbx, 2
    ; Copy import name + NUL
    lea r9, [ml_imp_name_ptr]
    mov rsi, [r9 + rcx*8]
    push rcx
    push r8
    push rsi
    mov rdi, rsi
    call ml_strlen
    inc rax
    pop rsi
    lea rdi, [ml_idata_buf]
    add rdi, rbx
    mov rdx, rax
    push rax
    call ml_memcpy
    pop rax
    pop r8
    pop rcx
    add rbx, rax
    inc rcx
    jmp .hint_loop
.hint_done:
    mov [ml_idata_len], rbx

    ; Write Import Descriptor [0] at idata_buf[0..20] + null descriptor [20..40]
    lea rdi, [ml_idata_buf]
    mov rax, [ml_idata_rva]
    lea rdx, [rax + r14]
    mov [rdi + 0], edx              ; OriginalFirstThunk (ILT RVA)
    mov dword [rdi + 4], 0
    mov dword [rdi + 8], 0
    lea rdx, [rax + r8]
    mov [rdi + 12], edx             ; Name RVA
    lea rdx, [rax + r15]
    mov [rdi + 16], edx             ; FirstThunk (IAT RVA)
    ; Null descriptor [20..40] is already zero in .bss

    ; Fill ILT and IAT, and emit 6-byte `jmp [rip+disp32]` thunks at end of ml_merged_text
    xor rcx, rcx
.iat_loop:
    cmp rcx, r12
    jae .iat_done
    lea r9, [ml_imp_hint_rva]
    mov rax, [r9 + rcx*8]
    ; ILT[rcx] = hint_rva
    lea rdi, [ml_idata_buf]
    add rdi, r14
    mov [rdi + rcx*8], rax
    ; IAT[rcx] = hint_rva
    lea rdi, [ml_idata_buf]
    add rdi, r15
    mov [rdi + rcx*8], rax
    ; Record iat_rva[rcx]
    mov rdx, [ml_idata_rva]
    add rdx, r15
    lea rdx, [rdx + rcx*8]
    lea r9, [ml_imp_iat_rva]
    mov [r9 + rcx*8], rdx

    ; Emit thunk: FF 25 <disp32>
    mov r8, [ml_text_len]
    mov r10, [ml_text_rva]
    add r10, r8                     ; thunk_rva
    lea r9, [ml_imp_thunk_rva]
    mov [r9 + rcx*8], r10
    ; disp = iat_rva - (thunk_rva + 6)
    sub rdx, r10
    sub rdx, 6
    lea rdi, [ml_merged_text]
    mov byte [rdi + r8], 0xFF
    mov byte [rdi + r8 + 1], 0x25
    mov [rdi + r8 + 2], edx
    add qword [ml_text_len], 6
    inc rcx
    jmp .iat_loop
.iat_done:
.idata_done:

    ; -----------------------------------------------------------------------
    ; Phase 5: Apply all relocations across all objects
    ; -----------------------------------------------------------------------
    xor r12, r12                    ; oi = 0
.rel_obj_loop:
    cmp r12, [ml_num_objs]
    jae .rel_done
    lea r8, [ml_obj_nsec]
    mov r13, [r8 + r12*8]
    xor r14, r14                    ; si = 0
.rel_sec_loop:
    cmp r14, r13
    jae .rel_next_obj
    mov rax, r12
    shl rax, 4
    add rax, r14
    lea r8, [ml_sec_kind]
    mov rbx, [r8 + rax*8]           ; kind (1=text, 2=data, 3=bss)
    cmp rbx, 1
    je .rel_do_sec
    cmp rbx, 2
    je .rel_do_sec
    jmp .rel_next_sec
.rel_do_sec:
    lea r8, [ml_sec_off]
    mov r15, [r8 + rax*8]           ; sec_off in merged buf
    lea r8, [ml_obj_sec_hdr]
    mov rcx, [r8 + r12*8]
    mov rax, r14
    imul rax, 40
    add rcx, rax
    movzx r9d, word [rcx + 32]      ; nrel
    mov eax, [rcx + 24]             ; relptr
    test r9d, r9d
    jz .rel_next_sec
    lea r8, [ml_obj_base]
    mov rsi, [r8 + r12*8]
    add rsi, rax                    ; reloc array ptr

    xor rcx, rcx                    ; r = 0
.rel_item_loop:
    cmp rcx, r9
    jae .rel_next_sec
    push rcx
    push r9
    push rsi
    push rbx

    mov rax, rcx
    imul rax, 10
    mov r10d, [rsi + rax + 0]       ; rvaddr (zero-extended)
    mov edx, [rsi + rax + 4]        ; rsym
    movzx r11d, word [rsi + rax + 8]; rtype

    push r10
    push r11

    ; Resolve symbol -> target_rva in rax
    lea r8, [ml_obj_symtab]
    mov rdi, [r8 + r12*8]
    imul rdx, 18
    add rdi, rdx                    ; sym ptr
    movsx eax, word [rdi + 12]      ; secnum
    cmp eax, 0
    jle .rel_resolve_ext
    ; Defined in this object: target_rva = kind_rva(sec_kind) + sec_off + sym.value
    dec eax
    mov rcx, r12
    shl rcx, 4
    add rcx, rax
    mov r8d, [rdi + 8]              ; sym.value
    lea r9, [ml_sec_off]
    add r8, [r9 + rcx*8]
    lea r9, [ml_sec_kind]
    mov rdi, [r9 + rcx*8]
    push r8
    call ml_kind_rva
    pop r8
    add rax, r8
    jmp .rel_patch

.rel_resolve_ext:
    lea r8, [ml_obj_strtab]
    mov rsi, [r8 + r12*8]
    lea rdx, [ml_sym_tmp]
    call ml_extract_sym_name
    ; Try global_syms
    lea rdi, [ml_sym_tmp]
    call ml_find_gsym
    cmp rax, 0
    jge .rel_from_gsym
    ; Check __imp_ prefix
    lea rdi, [ml_sym_tmp]
    lea rsi, [ml_imp_prefix]
    call ml_starts_with
    mov rbx, rax                    ; is_imp
    lea rdi, [ml_sym_tmp]
    test rbx, rbx
    jz .rel_chk_base
    add rdi, 6
.rel_chk_base:
    push rdi
    push rbx
    call ml_find_gsym
    pop rbx
    pop rdi
    cmp rax, 0
    jge .rel_from_gsym
    ; Look up in imports
    push rbx
    call ml_find_import
    pop rbx
    test rbx, rbx
    jnz .rel_use_iat
    lea r8, [ml_imp_thunk_rva]
    mov rax, [r8 + rax*8]
    jmp .rel_patch
.rel_use_iat:
    lea r8, [ml_imp_iat_rva]
    mov rax, [r8 + rax*8]
    jmp .rel_patch

.rel_from_gsym:
    lea r8, [ml_gsym_off]
    mov rcx, [r8 + rax*8]
    lea r8, [ml_gsym_kind]
    mov rdi, [r8 + rax*8]
    push rcx
    call ml_kind_rva
    pop rcx
    add rax, rcx

.rel_patch:
    ; rax = target_rva
    pop r11                         ; rtype
    pop r10                         ; rvaddr
    pop rbx                         ; kind (1=text, 2=data)
    push rbx

    ; patch_off = r15 + r10
    lea r8, [r15 + r10]
    ; buf ptr & cur_sec_rva
    cmp rbx, 1
    je .patch_text
    lea rdi, [ml_merged_data]
    mov rcx, [ml_data_rva]
    jmp .patch_ready
.patch_text:
    lea rdi, [ml_merged_text]
    mov rcx, [ml_text_rva]
.patch_ready:
    add rdi, r8                     ; patch ptr
    add rcx, r8                     ; patch_rva

    cmp r11d, 1                     ; ADDR64
    je .do_addr64
    cmp r11d, 2                     ; ADDR32
    je .do_addr32
    cmp r11d, 3                     ; ADDR32NB
    je .do_addr32nb
    ; REL32..REL32_5 (4..9)
    sub r11d, 4                     ; extra = rtype - 4
    movsxd rdx, dword [rdi]         ; addend
    add rax, rdx
    sub rax, rcx
    sub rax, 4
    sub rax, r11
    mov [rdi], eax
    jmp .rel_counted

.do_addr64:
    mov rdx, IMAGE_BASE
    add rax, rdx
    add [rdi], rax
    jmp .rel_counted

.do_addr32:
    mov rdx, IMAGE_BASE
    add rax, rdx
    add [rdi], eax
    jmp .rel_counted

.do_addr32nb:
    add [rdi], eax

.rel_counted:
    inc qword [ml_reloc_count]
    pop rbx
    pop rsi
    pop r9
    pop rcx
    inc rcx
    jmp .rel_item_loop

.rel_next_sec:
    inc r14
    jmp .rel_sec_loop
.rel_next_obj:
    inc r12
    jmp .rel_obj_loop
.rel_done:

    ; -----------------------------------------------------------------------
    ; Phase 6: Resolve entry point (_start -> main -> text_rva)
    ; -----------------------------------------------------------------------
    lea rdi, [ml_entry_start]
    call ml_find_gsym
    cmp rax, 0
    jge .entry_found
    lea rdi, [ml_entry_main]
    call ml_find_gsym
    cmp rax, 0
    jge .entry_found
    mov rax, [ml_text_rva]
    mov [ml_entry_rva], rax
    jmp .entry_done
.entry_found:
    lea r8, [ml_gsym_off]
    mov rcx, [r8 + rax*8]
    lea r8, [ml_gsym_kind]
    mov rdi, [r8 + rax*8]
    push rcx
    call ml_kind_rva
    pop rcx
    add rax, rcx
    mov [ml_entry_rva], rax
.entry_done:

    ; -----------------------------------------------------------------------
    ; Phase 7: Emit PE32+ executable into ml_pe_buf
    ; -----------------------------------------------------------------------
    ; Count PE sections: .text, .data, optional .bss, optional .idata
    mov r12, 2                      ; n_pe_secs
    cmp qword [ml_bss_total], 0
    je .no_bss_cnt
    inc r12
.no_bss_cnt:
    cmp qword [ml_idata_len], 0
    je .no_idata_cnt
    inc r12
.no_idata_cnt:

    ; headers_size = 0x200 (0x80 DOS + 24 COFF + 240 Opt + 4*40 Sec = 552 -> align 0x200 = 0x400!)
    mov r13, 0x400                  ; headers_size (safe for up to 12 sections)
    lea rbx, [ml_pe_buf]

    ; DOS header
    mov word [rbx + 0], 0x5A4D      ; "MZ"
    mov dword [rbx + 0x3C], 0x80    ; e_lfanew = 0x80

    ; PE signature + COFF File Header at 0x80
    mov dword [rbx + 0x80], 0x00004550 ; "PE\0\0"
    mov word [rbx + 0x84], 0x8664      ; Machine = AMD64
    mov [rbx + 0x86], r12w             ; NumberOfSections
    mov word [rbx + 0x94], 240         ; SizeOfOptionalHeader
    mov word [rbx + 0x96], 0x0022      ; EXECUTABLE_IMAGE | LARGE_ADDRESS_AWARE

    ; Section headers start at 0x80 + 24 + 240 = 0x188
    lea r14, [rbx + 0x188]
    mov r15, r13                    ; file_cursor = headers_size

    ; --- Section 1: .text ---
    mov dword [r14 + 0], 0x7865742e ; ".tex"
    mov byte [r14 + 4], 't'
    mov rax, [ml_text_len]
    mov [r14 + 8], eax              ; VirtualSize
    mov ecx, [ml_text_rva]
    mov [r14 + 12], ecx             ; VirtualAddress
    mov rdx, rax
    add rdx, FILE_ALIGN - 1
    and rdx, ~(FILE_ALIGN - 1)      ; raw_size
    mov [r14 + 16], edx             ; SizeOfRawData
    mov [r14 + 20], r15d            ; PointerToRawData
    mov dword [r14 + 36], 0x60000020
    ; Copy .text body
    lea rdi, [rbx + r15]
    lea rsi, [ml_merged_text]
    push rdx
    mov rdx, rax
    call ml_memcpy
    pop rdx
    add r15, rdx
    add r14, 40

    ; --- Section 2: .data ---
    mov dword [r14 + 0], 0x7461642e ; ".dat"
    mov byte [r14 + 4], 'a'
    mov rax, [ml_data_len]
    cmp rax, 1
    jae .pe_data_nz
    mov rax, 1
.pe_data_nz:
    mov [r14 + 8], eax
    mov ecx, [ml_data_rva]
    mov [r14 + 12], ecx
    mov rdx, rax
    add rdx, FILE_ALIGN - 1
    and rdx, ~(FILE_ALIGN - 1)
    mov [r14 + 16], edx
    mov [r14 + 20], r15d
    mov dword [r14 + 36], 0xC0000040
    lea rdi, [rbx + r15]
    lea rsi, [ml_merged_data]
    push rdx
    mov rdx, [ml_data_len]
    call ml_memcpy
    pop rdx
    add r15, rdx
    add r14, 40
    ; Track image_size = align(data_rva + data_vsize, 0x1000)
    mov r8, [ml_data_rva]
    add r8, rax
    add r8, SECT_ALIGN - 1
    and r8, ~(SECT_ALIGN - 1)
    mov [ml_image_size], r8

    ; --- Section 3 (optional): .bss ---
    mov rax, [ml_bss_total]
    test rax, rax
    jz .pe_skip_bss
    mov dword [r14 + 0], 0x7373622e ; ".bss"
    mov [r14 + 8], eax
    mov ecx, [ml_bss_rva]
    mov [r14 + 12], ecx
    mov dword [r14 + 16], 0
    mov dword [r14 + 20], 0
    mov dword [r14 + 36], 0xC0000080
    add r14, 40
    mov r8, [ml_bss_rva]
    add r8, rax
    add r8, SECT_ALIGN - 1
    and r8, ~(SECT_ALIGN - 1)
    mov [ml_image_size], r8
.pe_skip_bss:

    ; --- Section 4 (optional): .idata ---
    mov rax, [ml_idata_len]
    test rax, rax
    jz .pe_skip_idata
    mov dword [r14 + 0], 0x6164692e ; ".ida"
    mov word [r14 + 4], 0x6174      ; "ta"
    mov [r14 + 8], eax
    mov ecx, [ml_idata_rva]
    mov [r14 + 12], ecx
    mov rdx, rax
    add rdx, FILE_ALIGN - 1
    and rdx, ~(FILE_ALIGN - 1)
    mov [r14 + 16], edx
    mov [r14 + 20], r15d
    mov dword [r14 + 36], 0xC0000040
    lea rdi, [rbx + r15]
    lea rsi, [ml_idata_buf]
    push rdx
    mov rdx, rax
    call ml_memcpy
    pop rdx
    add r15, rdx
    add r14, 40
    mov r8, [ml_idata_rva]
    add r8, rax
    add r8, SECT_ALIGN - 1
    and r8, ~(SECT_ALIGN - 1)
    mov [ml_image_size], r8
.pe_skip_idata:

    mov [ml_pe_len], r15

    ; Fill PE32+ Optional Header at rbx + 0x98 (240 bytes)
    lea rdi, [rbx + 0x98]
    mov word [rdi + 0], 0x20B       ; PE32+
    mov rax, [ml_text_len]
    add rax, FILE_ALIGN - 1
    and rax, ~(FILE_ALIGN - 1)
    mov [rdi + 4], eax              ; SizeOfCode
    mov eax, [ml_entry_rva]
    mov [rdi + 16], eax             ; AddressOfEntryPoint
    mov eax, [ml_text_rva]
    mov [rdi + 20], eax             ; BaseOfCode
    mov rax, IMAGE_BASE
    mov [rdi + 24], rax             ; ImageBase
    mov dword [rdi + 32], SECT_ALIGN
    mov dword [rdi + 36], FILE_ALIGN
    mov word [rdi + 40], 6          ; MajorOSVersion
    mov word [rdi + 48], 6          ; MajorSubsystemVersion
    mov eax, [ml_image_size]
    mov [rdi + 56], eax             ; SizeOfImage
    mov [rdi + 60], r13d            ; SizeOfHeaders
    mov word [rdi + 68], 3          ; Subsystem = CONSOLE
    mov qword [rdi + 72], 0x100000
    mov qword [rdi + 80], 0x1000
    mov qword [rdi + 88], 0x100000
    mov qword [rdi + 96], 0x1000
    mov dword [rdi + 108], 16       ; NumberOfRvaAndSizes
    ; Data Directories [1] Import Table and [12] IAT
    cmp qword [ml_idata_len], 0
    je .pe_no_imp_dir
    mov eax, [ml_idata_rva]
    mov ecx, [ml_idata_len]
    mov [rdi + 112 + 8], eax
    mov [rdi + 112 + 12], ecx
    mov rdx, [ml_imp_count]
    inc rdx
    shl rdx, 3                      ; (N+1)*8
    lea r8d, [eax + 40]
    add r8d, edx
    mov [rdi + 112 + 12*8], r8d
    mov [rdi + 112 + 12*8 + 4], edx
.pe_no_imp_dir:

    ; Write PE file to ml_out_path
    lea rdi, [ml_out_path]
    call file_open_write
    test rax, rax
    jz .err_write
    mov r12, rax                    ; handle
    mov rdi, r12
    lea rsi, [ml_pe_buf]
    mov rdx, [ml_pe_len]
    call file_write
    mov rdi, r12
    call file_close

    ; Print summary
    lea rdi, [ml_msg_head]
    call ml_print_str
    mov rdi, [ml_num_objs]
    call ml_print_dec
    lea rdi, [ml_msg_relocs]
    call ml_print_str
    mov rdi, [ml_reloc_count]
    call ml_print_dec
    lea rdi, [ml_msg_imports]
    call ml_print_str
    mov rdi, [ml_imp_count]
    call ml_print_dec
    lea rdi, [ml_msg_entry]
    call ml_print_str
    mov rdi, [ml_entry_rva]
    call ml_print_hex
    lea rdi, [ml_msg_pe]
    call ml_print_str
    mov rdi, [ml_pe_len]
    call ml_print_dec
    lea rdi, [ml_msg_nl]
    call ml_print_str

    ; Print "IMP <name> <iat_rva_hex>\n" for each import
    xor r12, r12
.print_imp_lp:
    cmp r12, [ml_imp_count]
    jae .exit_ok
    lea rdi, [ml_msg_imp_line]
    call ml_print_str
    lea r8, [ml_imp_name_ptr]
    mov rdi, [r8 + r12*8]
    call ml_print_str
    lea rdi, [ml_msg_space]
    call ml_print_str
    lea r8, [ml_imp_iat_rva]
    mov rdi, [r8 + r12*8]
    call ml_print_hex
    lea rdi, [ml_msg_nl]
    call ml_print_str
    inc r12
    jmp .print_imp_lp

.exit_ok:
    xor ecx, ecx
    sub rsp, 40
    call ExitProcess
    add rsp, 40
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    pop rbp
    ret

.err_read:
    lea rdi, [ml_msg_err_read]
    call ml_print_str
    mov ecx, 1
    sub rsp, 40
    call ExitProcess
    add rsp, 40

.err_unres:
    push rdi
    lea rdi, [ml_msg_err_unres]
    call ml_print_str
    pop rdi
    call ml_print_str
    lea rdi, [ml_msg_nl]
    call ml_print_str
    mov ecx, 2
    sub rsp, 40
    call ExitProcess
    add rsp, 40

.err_write:
    lea rdi, [ml_msg_err_write]
    call ml_print_str
    mov ecx, 3
    sub rsp, 40
    call ExitProcess
    add rsp, 40
