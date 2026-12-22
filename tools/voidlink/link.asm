; voidlink — a self-written linker for Void's own object files (stage 1: inspect).
;
; Reads a COFF object produced by nasm and prints its structure. The next stages
; merge sections, resolve symbols and write PE32+ directly, so `link.exe` is no
; longer needed to build the compiler.
;
; Seed build (same as the compiler: nasm + link.exe, one step at a time):
;   nasm -f win64 tools/voidlink/link.asm                 -o build/obj/voidlink.obj
;   nasm -f win64 compiler/common/fileio.asm              -o build/obj/fileio.obj
;   link /subsystem:console /entry:_start /out:voidlink.exe ^
;        build/obj/voidlink.obj build/obj/fileio.obj kernel32.lib

BITS 64
DEFAULT REL

global _start
extern read_entire_file
extern file_open_write
extern file_write
extern file_close
extern GetStdHandle
extern WriteFile
extern ExitProcess

%define COFF_HEADER      20
%define SECTION_HEADER   40
%define SECTION_RAWSIZE  16          ; SizeOfRawData
%define SECTION_RELOCS   32
%define IMAGE_BASE       0x140000000          ; NumberOfRelocations

section .data
    msg_prefix    db "voidlink: ", 0
    msg_newline   db 10, 0
    msg_machine   db "  machine=", 0
    msg_sections  db "  sections=", 0
    msg_symbols   db "  symbols=", 0
    msg_section   db "  section ", 0
    msg_name      db " ", 0
    msg_size      db " size=", 0
    msg_relocs    db " relocs=", 0
    msg_physical  db " physical=", 0
    msg_rel       db "R ", 0
    msg_applied   db "applied ", 0
    msg_idx       db "idx ", 0
    msg_text_hash db " text=", 0
    msg_data_hash db " data=", 0
    msg_image     db " image=", 0
    dll_name      db "kernel32.dll", 0
    msg_pe        db " pe=", 0
    msg_imports   db " imports=", 0
    msg_iat       db " iat=", 0
    msg_import_dir db " importdir=", 0
    msg_wrote     db "wrote ", 0
    msg_bytes     db " bytes to ", 0
    msg_write_fail db "cannot write the output file", 10, 0
    msg_objects   db " objects=", 0
    msg_exports   db " exports=", 0
    msg_exp_hash  db " exporthash=", 0
    msg_text_total db " texttotal=", 0
    msg_data_total db " datatotal=", 0
    msg_layout    db " layouthash=", 0
    msg_hash      db " hash=", 0
    msg_space     db " ", 0
    msg_usage     db "usage: voidlink <file.obj>", 10, 0
    msg_open      db "cannot read object file", 10, 0
    msg_start     db "first stage: structure only (no output yet)", 10, 0

section .bss
    argv_ptr      resq 1
    reloc_ptr     resq 1
    reloc_left    resq 1
    dbg_idx       resq 1
    text_raw      resq 1
    text_size     resq 1
    text_rva      resq 1
    data_rva      resq 1
    data_size     resq 1
    data_raw      resq 1
    cur_rva       resq 1
    cur_raw       resq 1
    image_size    resq 1
    bss_rva       resq 1
    sec_rva       resq 8
    undef_sym     resq 128
    undef_slot    resq 128
    undef_count   resq 1
    obj_used      resq 1
    export_count  resq 1
    export_sym    resq 256
    export_rva    resq 256
    export_hash   resq 1
    text_total    resq 1
    obj_text_rva  resq 8
    obj_data_rva  resq 8
    layout_hash   resq 1
    data_total    resq 1
    name_buf      resb 256
    nsym          resq 1
    symptr_p      resq 1
    iat_rva       resq 1
    import_rva    resq 1
    out_path      resq 1
    cmdline_p     resq 1
    in_count      resq 1
    in_paths      resq 8
    obj_bases     resq 8
    obj_sizes     resq 8
    obj_text_raw  resq 8
    obj_text_size resq 8
    obj_data_raw  resq 8
    obj_data_size resq 8
    ilt_rva       resq 1
    hint_rva      resq 1
    name_len      resq 1
    name_limit    resq 1
    dll_rva       resq 1
    symptr        resq 1
    reloc_count   resq 1
    apply_count   resq 1
    apply_type    resq 1
    hash_value    resq 1
    hash_text     resq 1
    hash_data     resq 1
    obj_buffer    resq 1
    obj_size      resq 1
    number_buffer resb 40
    obj_storage   resb 2097152
    image_buf     resb 262144
    pe_buf        resb 524288
    pe_size       resq 1

section .text
%ifndef VOIDLINK_EMU
global _start
_start:
    jmp voidlink_main
%endif

; Entry shared with the emulator harness (rcx = fake command line).
global voidlink_main
voidlink_main:
    ; Win64: rcx = command line; pick the first argument after the exe path.
    mov [cmdline_p], rcx             ; keep the command line across both parsers
    mov rdi, rcx
    call second_argument
    mov [out_path], rax              ; parsed first: first_argument NUL-terminates
    mov rdi, [cmdline_p]
    call first_argument
    mov [argv_ptr], rax
    test rax, rax
    jz .usage

    ; ---- split the input list on commas and read every object ----
    mov rdi, [argv_ptr]
    call split_inputs                ; fills in_paths[] / in_count
    mov qword [obj_used], 0
    xor r13, r13
.read_objects:
    cmp r13, [in_count]
    jae .read_done
    lea rcx, [in_paths]
    mov rdi, [rcx + r13*8]
    lea rsi, [obj_storage]
    add rsi, [obj_used]
    mov rdx, 1048576
    push r13
    call read_entire_file
    pop r13
    test rax, rax
    jz .open_failed
    lea rcx, [obj_bases]
    lea rdx, [obj_storage]
    add rdx, [obj_used]
    mov [rcx + r13*8], rdx
    lea rcx, [obj_sizes]
    mov [rcx + r13*8], rax
    add [obj_used], rax
    inc r13
    jmp .read_objects
.read_done:
    lea rax, [obj_bases]
    mov rbx, [rax]                   ; first object drives the current pipeline
    mov [obj_buffer], rbx
    lea rax, [obj_sizes]
    mov rax, [rax]
    mov [obj_size], rax

    mov rbx, [obj_buffer]

    ; ---- per-object section summary (all inputs) ----
    mov qword [text_total], 0
    mov qword [data_total], 0
    xor r13, r13
.obj_scan:
    cmp r13, [in_count]
    jae .obj_scan_done
    lea rcx, [obj_bases]
    mov rbx, [rcx + r13*8]
    movzx r12, word [rbx+2]
    movzx eax, word [rbx+16]
    lea r14, [rbx+COFF_HEADER]
    add r14, rax
    xor r15, r15
.obj_scan_section:
    cmp r15, r12
    jae .obj_scan_next
    cmp dword [r14], 0x7865742E      ; ".tex"
    jne .obj_scan_check_data
    cmp byte [r14+4], 't'
    jne .obj_scan_check_data
    mov eax, [r14+16]
    lea rcx, [obj_text_size]
    mov [rcx + r13*8], rax
    add [text_total], rax
    mov eax, [r14+20]
    add rax, rbx
    lea rcx, [obj_text_raw]
    mov [rcx + r13*8], rax
    jmp .obj_scan_section_next
.obj_scan_check_data:
    cmp dword [r14], 0x7461642E      ; ".dat"
    jne .obj_scan_section_next
    cmp byte [r14+4], 'a'
    jne .obj_scan_section_next
    mov eax, [r14+16]
    lea rcx, [obj_data_size]
    mov [rcx + r13*8], rax
    add [data_total], rax
    mov eax, [r14+20]
    add rax, rbx
    lea rcx, [obj_data_raw]
    mov [rcx + r13*8], rax
.obj_scan_section_next:
    add r14, SECTION_HEADER
    inc r15
    jmp .obj_scan_section
.obj_scan_next:
    inc r13
    jmp .obj_scan
.obj_scan_done:
    ; ---- layout: .text of object i at 0x1000 + prefix, .data after all texts ----
    mov eax, 0x811C9DC5
    mov [layout_hash], rax
    lea rcx, [obj_text_rva]
    mov qword [rcx], 0x1000
    xor r13, r13
.layout_text:
    cmp r13, [in_count]
    jae .layout_data
    test r13, r13
    jz .layout_text_store
    lea rdx, [obj_text_rva]
    mov rax, [rdx + r13*8 - 8]
    lea rcx, [obj_text_size]
    add rax, [rcx + r13*8 - 8]
    add rax, 0x0FFF                 ; keep every object page aligned
    and rax, ~0xFFF
    lea rcx, [obj_text_rva]
    mov [rcx + r13*8], rax
.layout_text_store:
    ; hash (rva, size) pairs so the reference can verify the layout
    lea rcx, [obj_text_rva]
    mov rdi, r13
    shl rdi, 3
    add rdi, rcx
    mov rsi, 8
    mov eax, [layout_hash]
    call fnv_update
    mov [layout_hash], rax
    lea rcx, [obj_text_size]
    mov rdi, r13
    shl rdi, 3
    add rdi, rcx
    mov rsi, 8
    mov eax, [layout_hash]
    call fnv_update
    mov [layout_hash], rax
    inc r13
    jmp .layout_text
.layout_data:
    ; .data starts page-aligned after the last .text
    lea rdx, [obj_text_rva]
    mov rax, [rdx + r13*8 - 8]
    lea rcx, [obj_text_size]
    add rax, [rcx + r13*8 - 8]
    add rax, 0x0FFF
    and rax, ~0xFFF
    xor r13, r13
.layout_data_loop:
    cmp r13, [in_count]
    jae .layout_done
    lea rcx, [obj_data_rva]
    mov [rcx + r13*8], rax
    push rax
    lea rcx, [obj_data_rva]
    mov rdi, r13
    shl rdi, 3
    add rdi, rcx
    mov rsi, 8
    mov eax, [layout_hash]
    call fnv_update
    mov [layout_hash], rax
    lea rcx, [obj_data_size]
    mov rdi, r13
    shl rdi, 3
    add rdi, rcx
    mov rsi, 8
    mov eax, [layout_hash]
    call fnv_update
    mov [layout_hash], rax
    pop rax
    lea rcx, [obj_data_size]
    add rax, [rcx + r13*8]
    add rax, 0x0FFF
    and rax, ~0xFFF
    inc r13
    jmp .layout_data_loop
.layout_done:

    ; the scan walked every object; restore the first one for the link path
    lea rcx, [obj_bases]
    mov rbx, [rcx]
    mov [obj_buffer], rbx

    ; symbol table location for this object (used by the export scan and later)
    mov eax, [rbx+8]
    add rax, rbx
    mov [symptr_p], rax
    mov eax, [rbx+12]
    mov [nsym], rax

    call print_prefix
    mov rdi, [argv_ptr]
    call puts
    lea rsi, [msg_objects]
    call puts
    mov rdi, [in_count]
    call put_dec_rdi

    ; count exported symbols: storage class 2 with a valid section number
    mov qword [export_count], 0
    mov rax, [symptr_p]
    mov rcx, [nsym]
    xor r14, r14
.export_loop:
    cmp r14, rcx
    jae .export_done
    mov rdx, r14
    imul rdx, 18
    add rdx, rax
    movsx r8d, word [rdx+12]
    test r8d, r8d
    jle .export_next
    movzx r9d, byte [rdx+16]
    cmp r9d, 2
    jne .export_next
    mov r9, [export_count]
    cmp r9, 256
    jae .export_next
    lea rsi, [export_sym]
    mov [rsi + r9*8], r14
    inc qword [export_count]
.export_next:
    movzx r9d, byte [rdx+17]
    lea r14, [r14 + r9 + 1]
    jmp .export_loop
.export_done:
    lea rsi, [msg_text_total]
    call puts
    mov rdi, [text_total]
    call put_dec_rdi
    lea rsi, [msg_data_total]
    call puts
    mov rdi, [data_total]
    call put_dec_rdi

    lea rsi, [msg_layout]
    call puts
    mov rdi, [layout_hash]
    call put_hex_rdi

    lea rsi, [msg_exports]
    call puts
    mov rdi, [export_count]
    call put_dec_rdi

    movzx rdi, word [rbx]           ; machine
    lea rsi, [msg_machine]
    call puts
    call put_hex_rdi
    call newline

    movzx rdi, word [rbx+2]         ; section count
    lea rsi, [msg_sections]
    call puts
    call put_dec_rdi
    call newline

    mov edi, [rbx+12]               ; symbol count
    lea rsi, [msg_symbols]
    call puts
    call put_dec_rdi
    call newline

    ; section table
    movzx r12, word [rbx+2]
    movzx eax, word [rbx+16]
    lea r13, [rbx+COFF_HEADER]
    add r13, rax
    xor r14, r14
.section_loop:
    cmp r14, r12
    jae .reloc_start
    lea rsi, [msg_section]
    call puts
    mov rdi, r14
    call put_dec_rdi
    lea rsi, [msg_name]
    call puts
    mov rdi, r13                    ; section name (8 bytes, may be padded)
    call puts_8
    lea rsi, [msg_size]
    call puts
    mov edi, [r13+SECTION_RAWSIZE]
    call put_dec_rdi
    lea rsi, [msg_relocs]
    call puts
    movzx edi, word [r13+SECTION_RELOCS]
    call put_dec_rdi
    call newline
    add r13, SECTION_HEADER
    inc r14
    jmp .section_loop

.reloc_start:
    ; ---- relocation entries: `R <vaddr> <symbol> <type>` ----
    movzx r12, word [rbx+2]
    movzx eax, word [rbx+16]
    lea r13, [rbx+COFF_HEADER]
    add r13, rax
    xor r14, r14
.reloc_section_loop:
    cmp r14, r12
    jae .apply_start
    movzx r15, word [r13+SECTION_RELOCS]
    test r15, r15
    jz .reloc_next_section
    mov rax, [r13+24]               ; PointerToRelocations
    add rax, rbx                    ; absolute pointer into the object
    mov [reloc_ptr], rax
    mov [reloc_left], r15
.reloc_entry_loop:
    cmp qword [reloc_left], 0
    je .reloc_next_section
    mov r11, [reloc_ptr]
    lea rsi, [msg_rel]
    call puts
    mov edi, [r11]                  ; VirtualAddress
    call put_dec_rdi
    lea rsi, [msg_space]
    call puts
    mov r11, [reloc_ptr]
    mov edi, [r11+4]                ; SymbolTableIndex
    call put_dec_rdi
    lea rsi, [msg_space]
    call puts
    mov r11, [reloc_ptr]
    movzx edi, word [r11+8]         ; Type
    call put_dec_rdi
    call newline
    add qword [reloc_ptr], 10
    dec qword [reloc_left]
    jmp .reloc_entry_loop
.reloc_next_section:
    add r13, SECTION_HEADER
    inc r14
    jmp .reloc_section_loop

.apply_start:
    ; ---- stage 3: apply REL32 relocations of .text, then hash the result ----
    ; Layout used here: .text at RVA 0x1000, .data right after it (page aligned).
    mov eax, [rbx+8]                  ; PointerToSymbolTable
    add rax, rbx
    mov [symptr], rax                 ; absolute pointer to the symbol table

    movzx r12, word [rbx+2]
    movzx eax, word [rbx+16]
    lea r13, [rbx+COFF_HEADER]
    add r13, rax
    xor r14, r14
    mov qword [text_raw], 0
    mov qword [reloc_count], 0
    mov qword [apply_count], 0
.section_scan:
    cmp r14, r12
    jae .apply_ready
    cmp dword [r13], 0x7865742E      ; ".tex"
    jne .scan_check_data
    cmp byte [r13+4], 't'
    jne .scan_check_data
    mov eax, [r13+16]               ; SizeOfRawData
    mov [text_size], rax
    mov qword [text_rva], 0x1000     ; layout: .text is placed at RVA 0x1000
    mov eax, [r13+20]               ; PointerToRawData
    add rax, rbx
    mov [text_raw], rax
    movzx eax, word [r13+SECTION_RELOCS]
    mov [reloc_count], rax
    jmp .scan_next
.scan_check_data:
    cmp dword [r13], 0x7461642E      ; ".dat"
    jne .scan_next
    cmp byte [r13+4], 'a'
    jne .scan_next
.scan_data:
    mov eax, [r13+16]               ; SizeOfRawData
    mov [data_size], rax
    mov eax, [r13+20]               ; PointerToRawData
    add rax, rbx
    mov [data_raw], rax
    jmp .scan_next
.scan_next:
    add r13, SECTION_HEADER
    inc r14
    jmp .section_scan

.apply_ready:
    ; layout: .text at 0x1000, .data page-aligned after it, .bss after that
    mov rax, [text_size]
    add rax, 0x1000 + 0xFFF
    and rax, ~0xFFF
    mov [data_rva], rax

    ; ---- assemble the image: zero it, then copy .text and .data into place ----
    lea rdi, [image_buf]
    mov rcx, 262144 / 8
    xor eax, eax
    rep stosq

    lea rdi, [image_buf]
    add rdi, 0x1000
    mov rsi, [text_raw]
    mov rcx, [text_size]
    rep movsb

    lea rdi, [image_buf]
    add rdi, [data_rva]
    mov rsi, [data_raw]
    mov rcx, [data_size]
    rep movsb

    ; .bss starts right after .data and is already zero in the image
    mov rax, [data_rva]
    add rax, [data_size]
    add rax, 0xFFF
    and rax, ~0xFFF
    mov [bss_rva], rax
    mov [image_size], rax

    ; sec_rva[i] = layout RVA of the object's i-th section (symbols use 1-based numbers)
    movzx r12, word [rbx+2]
    movzx eax, word [rbx+16]
    lea r13, [rbx+COFF_HEADER]
    add r13, rax
    xor r14, r14
.sec_rva_loop:
    cmp r14, r12
    jae .sec_rva_done
    cmp dword [r13], 0x7865742E      ; ".tex"
    jne .sec_rva_check_data
    cmp byte [r13+4], 't'
    jne .sec_rva_check_data
    mov rax, [text_rva]
    jmp .sec_rva_store
.sec_rva_check_data:
    cmp dword [r13], 0x7461642E      ; ".dat"
    jne .sec_rva_check_bss
    cmp byte [r13+4], 'a'
    jne .sec_rva_check_bss
    mov rax, [data_rva]
    jmp .sec_rva_store
.sec_rva_check_bss:
    cmp dword [r13], 0x7373622E      ; ".bss"
    jne .sec_rva_skip
    mov rax, [bss_rva]
    jmp .sec_rva_store
.sec_rva_skip:
    xor eax, eax
.sec_rva_store:
    lea rdx, [sec_rva]
    mov [rdx + r14*8], rax
    add r13, SECTION_HEADER
    inc r14
    jmp .sec_rva_loop
.sec_rva_done:
    ; ---- export name/RVA hash: canonical form is name bytes then 8-byte RVA ----
    mov eax, 0x811C9DC5
    mov [export_hash], rax
    xor r14, r14
.export_hash_loop:
    cmp r14, [export_count]
    jae .export_hash_done
    lea rcx, [export_sym]
    mov rsi, [rcx + r14*8]           ; symbol index
    mov rdx, [symptr_p]
    mov rax, rsi
    imul rax, 18
    add rdx, rax
    mov ecx, [rdx+8]                 ; symbol value
    movsx r8d, word [rdx+12]         ; 1-based section number
    dec r8d
    lea rax, [sec_rva]
    mov eax, [rax + r8*8]
    add rax, rcx
    lea rcx, [export_rva]
    mov [rcx + r14*8], rax           ; remember the RVA
    ; hash the name
    lea rdi, [name_buf]
    call copy_symbol_name            ; rax = length
    lea rdi, [name_buf]
    mov rsi, rax
    mov eax, [export_hash]
    call fnv_update
    mov [export_hash], rax
    ; hash the RVA (8 bytes, little endian)
    lea rdi, [export_rva]
    mov rcx, r14
    shl rcx, 3
    add rdi, rcx
    mov rsi, 8
    mov eax, [export_hash]
    call fnv_update
    mov [export_hash], rax
    inc r14
    jmp .export_hash_loop
.export_hash_done:
    lea rsi, [msg_exp_hash]
    call puts
    mov rdi, [export_hash]
    call put_hex_rdi
    call newline

    ; ---- IAT slots for undefined externals (secnum 0) ----
    mov eax, [rbx+8]                 ; PointerToSymbolTable
    add rax, rbx
    mov [symptr_p], rax
    mov eax, [rbx+12]                ; NumberOfSymbols
    mov [nsym], rax
    mov qword [undef_count], 0
    xor r14, r14
.sym_loop:
    cmp r14, [nsym]
    jae .sym_done
    mov rax, [symptr_p]
    mov rdx, r14
    imul rdx, 18
    add rax, rdx
    movsx r8d, word [rax+12]         ; section number
    movzx r9d, byte [rax+17]         ; aux count
    test r8d, r8d
    jnz .sym_next
    movzx edx, byte [rax+16]         ; storage class: 2 = external
    cmp edx, 2
    jne .sym_next
    mov rcx, [undef_count]
    cmp rcx, 128
    jae .sym_next
    lea rdx, [undef_sym]
    mov [rdx + rcx*8], r14           ; remember the symbol index
    lea rdx, [undef_slot]
    mov [rdx + rcx*8], rcx           ; slot = appearance order
    inc qword [undef_count]
.sym_next:
    lea r14, [r14 + r9 + 1]
    jmp .sym_loop
.sym_done:
    ; ---- .idata layout: descriptors, ILT, IAT, hint/name table, dll name ----
    mov rax, [bss_rva]
    mov [import_rva], rax            ; IMAGE_IMPORT_DESCRIPTOR[2]
    add rax, 40
    mov [ilt_rva], rax               ; OriginalFirstThunk
    mov rcx, [undef_count]
    inc rcx
    shl rcx, 3
    add rax, rcx
    mov [iat_rva], rax               ; FirstThunk (code references this)
    add rax, rcx
    mov [hint_rva], rax

    ; zero the whole .idata region so unused tail words are clean
    lea rdi, [image_buf]
    add rdi, [hint_rva]
    mov rcx, 4096
    xor eax, eax
    rep stosb

    mov r8, [hint_rva]               ; current name-table position
    xor r9, r9
.import_loop:
    cmp r9, [undef_count]
    jae .import_names_done
    lea rdi, [image_buf]
    add rdi, r8
    mov word [rdi], 0                ; Hint
    add rdi, 2
    lea rax, [undef_sym]
    mov rsi, [rax + r9*8]
    push r8
    push r9
    call copy_symbol_name            ; rdi = dest, rsi = symbol index -> rax = name length
    mov [name_len], rax
    pop r9
    pop r8

    ; name RVA = r8 + 2
    lea rdx, [r8 + 2]
    lea rax, [undef_slot]
    mov rcx, [rax + r9*8]            ; slot index
    lea rax, [image_buf]
    add rax, [ilt_rva]
    mov [rax + rcx*8], rdx
    lea rax, [image_buf]
    add rax, [iat_rva]
    mov [rax + rcx*8], rdx

    ; advance past hint(2) + name + NUL, keep 2-byte aligned
    add r8, 2
    add r8, [name_len]
    add r8, 1
    add r8, 1
    and r8, ~1
    inc r9
    jmp .import_loop

.import_names_done:
    ; dll name at the current position
    mov rax, r8
    mov [dll_rva], rax
    lea rdi, [image_buf]
    add rdi, rax
    lea rsi, [dll_name]
    mov rcx, 13
    rep movsb

    ; descriptor[0]
    lea rdi, [image_buf]
    add rdi, [import_rva]
    mov eax, [ilt_rva]
    mov [rdi+0], eax                 ; OriginalFirstThunk
    mov dword [rdi+4], 0
    mov dword [rdi+8], 0
    mov eax, [dll_rva]
    mov [rdi+12], eax                ; Name
    mov eax, [iat_rva]
    mov [rdi+16], eax                ; FirstThunk
    ; descriptor[1] stays zero

    ; trailing null entries for ILT and IAT
    mov rax, [ilt_rva]
    lea rdi, [image_buf]
    add rdi, rax
    mov rcx, [undef_count]
    mov qword [rdi + rcx*8], 0
    mov rax, [iat_rva]
    lea rdi, [image_buf]
    add rdi, rax
    mov qword [rdi + rcx*8], 0

    ; image ends after the dll name
    mov rax, [dll_rva]
    add rax, 13
    add rax, 0xFFF
    and rax, ~0xFFF
    mov [image_size], rax

.idata_ready:

    ; walk .text relocations again and patch REL32 fields in place
    movzx r12, word [rbx+2]
    movzx eax, word [rbx+16]
    lea r13, [rbx+COFF_HEADER]
    add r13, rax
    xor r14, r14
    mov qword [reloc_left], 0
.apply_section_loop:
    cmp r14, r12
    jae .apply_done
    cmp dword [r13], 0x7865742E     ; ".tex"
    jne .apply_check_data
    cmp byte [r13+4], 't'
    jne .apply_check_data
    mov rax, [text_rva]
    mov [cur_rva], rax
    lea rax, [image_buf]
    add rax, [text_rva]
    mov [cur_raw], rax
    jmp .apply_section_ready
.apply_check_data:
    cmp dword [r13], 0x7461642E     ; ".dat"
    jne .apply_next_section
    cmp byte [r13+4], 'a'
    jne .apply_next_section
    mov rax, [data_rva]
    mov [cur_rva], rax
    lea rax, [image_buf]
    add rax, [data_rva]
    mov [cur_raw], rax
.apply_section_ready:
    movzx ecx, word [r13+SECTION_RELOCS]
    mov [reloc_left], rcx
    mov rax, [r13+24]
    add rax, rbx
    mov [reloc_ptr], rax
.apply_entry_loop:
    cmp qword [reloc_left], 0
    je .apply_next_section
    mov r11, [reloc_ptr]
    mov edi, [r11]                   ; VirtualAddress
    mov eax, [r11+4]                 ; SymbolTableIndex
    mov [dbg_idx], rax               ; kept in memory: no register survives calls
    movzx edx, word [r11+8]          ; Type
    mov [apply_type], rdx
    cmp edx, 4                       ; REL32
    je .apply_have_type
    cmp edx, 1                       ; ADDR64
    je .apply_have_type
    cmp edx, 2                       ; ADDR32
    je .apply_have_type
    cmp edx, 3                       ; ADDR32NB
    je .apply_have_type
    jmp .apply_next_entry
.apply_have_type:
    ; symbol entry = symptr + index*18   (symptr is already absolute)
    mov rax, [dbg_idx]
    imul rax, 18
    add rax, [symptr]
    mov ecx, [rax+8]                 ; symbol value
    movsx r8d, word [rax+12]         ; section number (1-based; 0 = extern)
    test r8d, r8d
    jz .sym_unresolved
    cmp r8d, 0
    jl .sym_absolute
    dec r8d                          ; -> object section index
    lea rdx, [sec_rva]
    mov eax, [rdx + r8*8]
    add rax, rcx
    jmp .have_target
.sym_absolute:
    mov rax, rcx                     ; .absolute: the value is the address
    jmp .have_target
.sym_unresolved:
    ; target = iat_rva + slot*8 for this symbol index
    mov rax, [iat_rva]
    mov r9, [dbg_idx]                ; the symbol index for this relocation
    xor ecx, ecx
.undef_scan:
    cmp rcx, [undef_count]
    jae .have_target
    lea rdx, [undef_sym]
    cmp [rdx + rcx*8], r9
    je .undef_found
    inc rcx
    jmp .undef_scan
.undef_found:
    shl rcx, 3
    add rax, rcx
.have_target:
    ; rax = target RVA; rdi = VirtualAddress; field = text_raw + vaddr
    mov r9, [apply_type]
    cmp r9, 4
    je .emit_rel32
    cmp r9, 1
    je .emit_addr64
    cmp r9, 2
    je .emit_addr32
    ; type 3: ADDR32NB -> 32-bit RVA
    mov rdx, [cur_raw]
    add rdx, rdi
    mov [rdx], eax
    inc qword [apply_count]
    jmp .apply_next_entry
.emit_addr64:
    mov rcx, IMAGE_BASE
    add rax, rcx
    mov rdx, [cur_raw]
    add rdx, rdi
    mov [rdx], rax
    inc qword [apply_count]
    jmp .apply_next_entry
.emit_addr32:
    mov rcx, IMAGE_BASE
    add rax, rcx
    mov rdx, [cur_raw]
    add rdx, rdi
    mov [rdx], eax
    inc qword [apply_count]
    jmp .apply_next_entry
.emit_rel32:
    mov ecx, [cur_rva]
    add ecx, edi
    mov edx, eax
    sub edx, ecx
    sub edx, 4
    mov rax, [cur_raw]
    add rax, rdi
    mov [rax], edx
    inc qword [apply_count]
.apply_next_entry:
    add qword [reloc_ptr], 10
    dec qword [reloc_left]
    jmp .apply_entry_loop
.apply_next_section:
    add r13, SECTION_HEADER
    inc r14
    jmp .apply_section_loop

.apply_done:
    ; FNV-1a 32 over the relocated sections
    lea rdi, [image_buf]
    add rdi, 0x1000
    mov rsi, [text_size]
    call fnv1a
    mov [hash_text], rax
    lea rdi, [image_buf]
    add rdi, [data_rva]
    mov rsi, [data_size]
    call fnv1a
    mov [hash_data], rax

    lea rsi, [msg_applied]
    call puts
    mov rdi, [apply_count]
    call put_dec_rdi
    lea rsi, [msg_text_hash]
    call puts
    mov rdi, [hash_text]
    call put_hex_rdi
    lea rsi, [msg_data_hash]
    call puts
    mov rdi, [hash_data]
    call put_hex_rdi
    lea rsi, [msg_image]
    call puts
    mov rdi, [image_size]
    call put_dec_rdi

    call write_pe
    lea rsi, [msg_pe]
    call puts
    mov rdi, [pe_size]
    call put_dec_rdi
    lea rsi, [msg_imports]
    call puts
    mov rdi, [undef_count]
    call put_dec_rdi
    lea rsi, [msg_iat]
    call puts
    mov rdi, [ilt_rva]
    call put_hex_rdi
    lea rsi, [msg_space]
    call puts
    mov rdi, [iat_rva]
    call put_hex_rdi
    lea rsi, [msg_import_dir]
    call puts
    mov rdi, [import_rva]
    call put_hex_rdi
    call newline

    ; ---- write the executable if an output path was supplied ----
    mov rax, [out_path]
    test rax, rax
    jz .no_output
    mov rdi, rax
    call file_open_write
    test rax, rax
    jz .write_failed
    mov r15, rax
    mov rdi, r15
    lea rsi, [pe_buf]
    mov rdx, [pe_size]
    call file_write
    test rax, rax
    jz .write_failed
    mov rdi, r15
    call file_close

    lea rsi, [msg_wrote]
    call puts
    mov rdi, [pe_size]
    call put_dec_rdi
    lea rsi, [msg_bytes]
    call puts
    mov rdi, [out_path]
    call puts
    call newline
    jmp .no_output

.write_failed:
    lea rsi, [msg_write_fail]
    call puts
    mov ecx, 3
    call ExitProcess

.no_output:


.done:
    lea rsi, [msg_start]
    call puts
    xor ecx, ecx
    call ExitProcess

.usage:
    lea rsi, [msg_usage]
    call puts
    mov ecx, 1
    call ExitProcess

.open_failed:
    lea rsi, [msg_open]
    call puts
    mov ecx, 2
    call ExitProcess

; ---------------------------------------------------------------- helpers
; rdi = command line -> rax = first token after the program path
first_argument:
    push rbx
    mov rbx, rdi
    test rbx, rbx
    jz .none
.skip_program:
    mov al, [rbx]
    test al, al
    jz .none
    cmp al, ' '
    je .skip_spaces
    inc rbx
    jmp .skip_program
.skip_spaces:
    cmp byte [rbx], ' '
    jne .found
    inc rbx
    jmp .skip_spaces
.found:
    cmp byte [rbx], 0
    je .none
    mov rax, rbx
    mov rcx, rbx
.term_loop:
    mov dl, [rcx]
    test dl, dl
    jz .term_done
    cmp dl, ' '
    jne .term_next
    mov byte [rcx], 0
    jmp .term_done
.term_next:
    inc rcx
    jmp .term_loop
.term_done:
    pop rbx
    ret
.none:
    xor rax, rax
    pop rbx
    ret

print_prefix:
    lea rsi, [msg_prefix]
    call puts
    ret

newline:
    lea rsi, [msg_newline]
    call puts
    ret

; rdi = value -> print unsigned decimal
put_dec_rdi:
    push rax
    push rcx
    push rdx
    push rsi
    lea rsi, [number_buffer+32]
    mov byte [rsi], 0
    mov rax, rdi
    mov rcx, 10
.digit:
    xor rdx, rdx
    div rcx
    add dl, '0'
    dec rsi
    mov [rsi], dl
    test rax, rax
    jnz .digit
    mov rdi, rsi
    call puts
    pop rsi
    pop rdx
    pop rcx
    pop rax
    ret

; rdi = value -> print hex
put_hex_rdi:
    push rax
    push rcx
    push rdx
    push rsi
    lea rsi, [number_buffer+32]
    mov byte [rsi], 0
    mov rax, rdi
    mov rcx, 16
.digit:
    xor rdx, rdx
    div rcx
    cmp dl, 10
    jb .numeric
    add dl, 'a'-10
    jmp .store
.numeric:
    add dl, '0'
.store:
    dec rsi
    mov [rsi], dl
    test rax, rax
    jnz .digit
    mov rdi, rsi
    call puts
    pop rsi
    pop rdx
    pop rcx
    pop rax
    ret

; rsi = NUL-terminated string -> stdout
puts:
    push rbx
    push rcx
    push rdx
    push r8
    push r9
    mov rbx, rsi
    xor rdx, rdx
.count:
    cmp byte [rbx+rdx], 0
    je .emit
    inc rdx
    jmp .count
.emit:
    mov rsi, rbx
    call write_stdout
    pop r9
    pop r8
    pop rdx
    pop rcx
    pop rbx
    ret

; rdi = 8-byte section name (space padded) -> stdout
puts_8:
    push rcx
    push rdx
    push rsi
    mov rsi, rdi
    xor rdx, rdx
.trim:
    cmp byte [rsi+rdx], 0
    je .emit
    inc rdx
    jmp .trim
.emit:
    call write_stdout
    pop rsi
    pop rdx
    pop rcx
    ret

; rsi = buffer, rdx = length
global voidlink_write_stdout
voidlink_write_stdout:
write_stdout:
    push rcx
    push r8
    push r9
    sub rsp, 40
    mov rcx, -11
    call GetStdHandle
    mov rcx, rax
    mov r8, rdx
    mov rdx, rsi
    lea r9, [number_buffer]
    mov qword [rsp+32], 0
    call WriteFile
    add rsp, 40
    pop r9
    pop r8
    pop rcx
    ret

; rdi = buffer, rsi = length -> rax = FNV-1a 32
fnv1a:
    push rcx
    push rdx
    push rsi
    push rdi
    mov rcx, rsi
    mov eax, 0x811C9DC5
.loop:
    test rcx, rcx
    jz .done_hash
    movzx edx, byte [rdi]
    xor eax, edx
    imul eax, eax, 16777619
    inc rdi
    dec rcx
    jmp .loop
.done_hash:
    pop rdi
    pop rsi
    pop rdx
    pop rcx
    ret

; ---------------------------------------------------------------- PE writer
; Wraps the assembled image in a PE32+ console executable:
;   header block (1 sector = 0x200), .text at RVA 0x1000, .data at its layout RVA.
; Import directory is left empty for now (see VOID_00213).
write_pe:
    push rbx
    push r12
    push r13
    lea rbx, [pe_buf]
    push rdi
    mov rdi, rbx
    mov rcx, 65536 / 8
    xor eax, eax
    rep stosq
    pop rdi

    ; ---- DOS header ----
    mov word [rbx], 0x5A4D                  ; "MZ"
    mov dword [rbx+60], 0x40                ; e_lfanew

    ; ---- PE signature + COFF header at 0x40 ----
    mov dword [rbx+0x40], 0x00004550        ; "PE\0\0"
    mov word [rbx+0x44], 0x8664             ; machine = AMD64
    mov word [rbx+0x46], 3                  ; .text / .data / .idata
    mov word [rbx+0x54], 0xF0               ; size of optional header
    mov word [rbx+0x56], 0x0022             ; executable | large address aware

    ; ---- optional header (PE32+) at 0x58 ----
    mov word [rbx+0x58], 0x20B              ; magic
    mov dword [rbx+0x5C], 0                 ; SizeOfCode (filled below)
    mov dword [rbx+0x60], 0                 ; SizeOfInitializedData
    mov dword [rbx+0x64], 0                 ; SizeOfUninitializedData
    mov dword [rbx+0x68], 0x1000            ; AddressOfEntryPoint
    mov dword [rbx+0x6C], 0x1000            ; BaseOfCode
    mov rax, IMAGE_BASE
    mov [rbx+0x70], rax                     ; ImageBase (PE32+: 8 bytes at 0x70)
    mov dword [rbx+0x78], 0x1000            ; SectionAlignment
    mov dword [rbx+0x7C], 0x200             ; FileAlignment
    mov word [rbx+0x80], 6                  ; MajorOSVersion
    mov word [rbx+0x88], 6                  ; MajorSubsystemVersion
    mov dword [rbx+0x90], 0                 ; Win32VersionValue
    mov eax, [bss_rva]
    mov [rbx+0x94], eax                     ; SizeOfImage
    mov dword [rbx+0x98], 0x200             ; SizeOfHeaders
    mov word [rbx+0x9C], 3                  ; subsystem = console
    mov qword [rbx+0xA0], 0x100000          ; stack reserve
    mov qword [rbx+0xA8], 0x1000            ; stack commit
    mov qword [rbx+0xB0], 0x100000          ; heap reserve
    mov qword [rbx+0xB8], 0x1000            ; heap commit
    mov dword [rbx+0xC4], 16                ; NumberOfRvaAndSizes
    mov eax, [import_rva]
    mov [rbx+0xD0], eax                     ; DataDirectory[1].VirtualAddress (import)
    mov dword [rbx+0xD4], 40                ; DataDirectory[1].Size

    ; ---- section headers at 0x158 ----
    lea r12, [rbx+0x158]
    ; .text
    mov dword [r12], 0x7865742E             ; ".tex"
    mov byte [r12+4], 't'
    mov eax, [text_size]
    mov [r12+8], eax                        ; VirtualSize
    mov dword [r12+12], 0x1000              ; VirtualAddress
    mov eax, [text_size]
    add eax, 0x1FF
    and eax, ~0x1FF
    mov [r12+16], eax                       ; SizeOfRawData
    mov dword [r12+20], 0x200               ; PointerToRawData
    mov dword [r12+36], 0x60000020          ; code | execute | read

    ; .data
    lea r12, [rbx+0x180]
    mov dword [r12], 0x7461642E             ; ".dat"
    mov byte [r12+4], 'a'
    mov eax, [data_size]
    mov [r12+8], eax
    mov eax, [data_rva]
    mov [r12+12], eax
    mov eax, [data_size]
    add eax, 0x1FF
    and eax, ~0x1FF
    mov [r12+16], eax
    mov eax, [text_size]
    add eax, 0x1FF
    and eax, ~0x1FF
    add eax, 0x200
    mov [r12+20], eax                       ; raw data follows .text
    mov dword [r12+36], 0xC0000040          ; initialized data | read | write

    ; .idata section header at 0x1A0
    lea r12, [rbx+0x1A0]
    mov dword [r12], 0x7461642E             ; ".dat"
    mov word [r12+4], 0x6169                ; "ia"
    mov eax, [image_size]
    sub eax, [import_rva]
    mov [r12+8], eax                        ; VirtualSize
    mov eax, [import_rva]
    mov [r12+12], eax                       ; VirtualAddress
    mov eax, [image_size]
    sub eax, [import_rva]
    add eax, 0x1FF
    and eax, ~0x1FF
    mov [r12+16], eax                       ; SizeOfRawData
    ; raw data follows .text and .data
    mov ecx, [text_size]
    add ecx, 0x1FF
    and ecx, ~0x1FF
    mov edx, [data_size]
    add edx, 0x1FF
    and edx, ~0x1FF
    add ecx, edx
    add ecx, 0x200
    mov [r12+20], ecx                       ; PointerToRawData
    mov dword [r12+36], 0xC0000040          ; initialized data | read | write

    ; ---- file contents ----
    ; .text
    lea rdi, [rbx+0x200]
    lea rsi, [image_buf]
    add rsi, 0x1000
    mov rcx, [text_size]
    rep movsb
    ; .data
    lea rdi, [rbx+0x200]
    mov eax, [text_size]
    add eax, 0x1FF
    and eax, ~0x1FF
    add rdi, rax
    lea rsi, [image_buf]
    add rsi, [data_rva]
    mov rcx, [data_size]
    rep movsb

    ; .idata raw
    lea rdi, [rbx+0x200]
    mov eax, [text_size]
    add eax, 0x1FF
    and eax, ~0x1FF
    add rdi, rax
    mov eax, [data_size]
    add eax, 0x1FF
    and eax, ~0x1FF
    add rdi, rax
    lea rsi, [image_buf]
    add rsi, [import_rva]
    mov eax, [image_size]
    sub eax, [import_rva]
    mov rcx, rax
    rep movsb

    ; file size = 0x200 + aligned(text) + aligned(data)
    mov eax, [text_size]
    add eax, 0x1FF
    and eax, ~0x1FF
    mov edx, [data_size]
    add edx, 0x1FF
    and edx, ~0x1FF
    add eax, edx
    mov edx, [image_size]
    sub edx, [import_rva]
    add edx, 0x1FF
    and edx, ~0x1FF
    add eax, edx
    add eax, 0x200
    mov [pe_size], rax

    pop r13
    pop r12
    pop rbx
    ret


; rdi = destination, rsi = symbol index -> rax = name length copied
; Handles both inline (<= 8 bytes) and long names (offset into the string table,
; relative to the table start *including* its 4-byte size field).
copy_symbol_name:
    push rbx
    push rcx
    push rdx
    push rsi
    push rdi
    mov rbx, [symptr_p]
    mov rax, rsi
    imul rax, 18
    add rbx, rax                     ; rbx = symbol entry
    cmp dword [rbx], 0               ; long name?
    jne .inline_name
    mov eax, [rbx+4]                 ; offset into the string table
    mov rcx, [symptr_p]
    mov rdx, [nsym]
    imul rdx, 18
    add rcx, rdx                     ; string table start
    add rcx, rax                     ; + offset
    mov qword [name_limit], 256
    jmp .copy_loop
.inline_name:
    mov rcx, rbx
    mov qword [name_limit], 8        ; inline names are exactly 8 bytes, no NUL
.copy_loop:
    xor rdx, rdx
.copy_next:
    cmp rdx, [name_limit]
    jae .copy_done
    mov al, [rcx]
    test al, al
    jz .copy_done
    mov [rdi], al
    inc rdi
    inc rcx
    inc rdx
    cmp rdx, 256
    jb .copy_next
.copy_done:
    mov byte [rdi], 0
    mov rax, rdx
    pop rdi
    pop rsi
    pop rdx
    pop rcx
    pop rbx
    ret

; rdi = command line -> rax = second token (or 0)
second_argument:
    push rbx
    mov rbx, rdi
    test rbx, rbx
    jz .none
.skip_program:
    mov al, [rbx]
    test al, al
    jz .none
    cmp al, ' '
    je .skip_spaces1
    inc rbx
    jmp .skip_program
.skip_spaces1:
    cmp byte [rbx], ' '
    jne .after_first
    inc rbx
    jmp .skip_spaces1
.after_first:
    cmp byte [rbx], 0
    je .none
.skip_first:
    mov al, [rbx]
    test al, al
    jz .none
    cmp al, ' '
    je .skip_spaces2
    inc rbx
    jmp .skip_first
.skip_spaces2:
    cmp byte [rbx], ' '
    jne .found_second
    inc rbx
    jmp .skip_spaces2
.found_second:
    cmp byte [rbx], 0
    je .none
    mov rax, rbx
    mov rcx, rbx
.term2_loop:
    mov dl, [rcx]
    test dl, dl
    jz .term2_done
    cmp dl, ' '
    jne .term2_next
    mov byte [rcx], 0
    jmp .term2_done
.term2_next:
    inc rcx
    jmp .term2_loop
.term2_done:
    pop rbx
    ret
.none:
    xor rax, rax
    pop rbx
    ret

; rdi = input list ("a.obj,b.obj") -> in_paths[] / in_count, each entry NUL-terminated
split_inputs:
    push rbx
    push r12
    push r13
    mov qword [in_count], 0
    mov rbx, rdi
    test rbx, rbx
    jz .done
    mov r12, rbx                     ; current token start
    mov r13, 0                       ; index
.scan:
    mov al, [r12 + r13]
    test al, al
    jz .last
    cmp al, ','
    je .separator
    inc r13
    jmp .scan
.separator:
    mov byte [r12 + r13], 0
    lea rax, [in_paths]
    mov rcx, [in_count]
    mov [rax + rcx*8], r12
    inc qword [in_count]
    lea r12, [r12 + r13 + 1]
    xor r13, r13
    jmp .scan
.last:
    lea rax, [in_paths]
    mov rcx, [in_count]
    mov [rax + rcx*8], r12
    inc qword [in_count]
.done:
    pop r13
    pop r12
    pop rbx
    ret

; rdi = bytes, rsi = length, eax = running hash -> rax = updated hash
fnv_update:
    push rcx
    push rdx
    push rdi
    push rsi
    mov rcx, rsi
    mov edx, eax
.loop:
    test rcx, rcx
    jz .done
    movzx eax, byte [rdi]
    xor edx, eax
    imul edx, edx, 16777619
    inc rdi
    dec rcx
    jmp .loop
.done:
    mov eax, edx
    pop rsi
    pop rdi
    pop rdx
    pop rcx
    ret
