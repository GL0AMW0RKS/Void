; Windows PE Executable Generator (x64 Assembly)
; Generates PE32+ executable files from machine code

BITS 64
DEFAULT REL

global generate_pe
extern generated_entry_offset
extern generated_import_offset
extern generated_import_size
extern generated_zero_tail

section .data
    ; PE Header constants
    PE_SIGNATURE dd 0x00004550      ; "PE\0\0"
    
    ; Machine type (AMD64)
    IMAGE_FILE_MACHINE_AMD64 equ 0x8664
    
    ; Characteristics
    IMAGE_FILE_EXECUTABLE_IMAGE equ 0x0002
    IMAGE_FILE_LARGE_ADDRESS_AWARE equ 0x0020
    IMAGE_FILE_32BIT_MACHINE equ 0x0100
    IMAGE_FILE_DEBUG_STRIPPED equ 0x0200
    IMAGE_FILE_RELOCS_STRIPPED equ 0x0001
    IMAGE_FILE_LINE_NUMS_STRIPPED equ 0x0004
    IMAGE_FILE_LOCAL_SYMS_STRIPPED equ 0x0008
    
    ; Section flags
    IMAGE_SCN_CNT_CODE equ 0x00000020
    IMAGE_SCN_MEM_EXECUTE equ 0x20000000
    IMAGE_SCN_MEM_READ equ 0x40000000
    IMAGE_SCN_MEM_WRITE equ 0x80000000
    IMAGE_SCN_CNT_INITIALIZED_DATA equ 0x00000040
    IMAGE_SCN_MEM_DISCARDABLE equ 0x02000000
    
    ; Optional header magic
    PE32_PLUS_MAGIC equ 0x20B  ; PE32+ (64-bit)
    
    ; Subsystem
    IMAGE_SUBSYSTEM_WINDOWS_CUI equ 3  ; Console
    
    ; Directory entries
    IMAGE_NUMBEROF_DIRECTORY_ENTRIES equ 16
    
    ; PE header structure offsets
    pe_header times 1024 db 0
    
section .bss
    output_buffer resb 1048576

section .text

; Generate PE header
; rdi = code buffer pointer
; rsi = code size
; returns: rax = PE buffer pointer
;          rdx = PE size
generate_pe:
    push rbx
    push r12
    push r13
    
    mov r12, rdi        ; code buffer
    mov r13, rsi        ; code size
    
    ; Calculate total size needed
    ; DOS header: 64 bytes
    ; PE signature: 4 bytes  
    ; COFF header: 20 bytes
    ; Optional header: 240 bytes (PE32+)
    ; Section headers: 40 bytes each
    ; Section alignment: 512 bytes
    ; File alignment: 512 bytes
    
    ; Initialize buffer
    lea rdi, [output_buffer]
    mov rbx, rdi        ; save start
    
    ; ==================== DOS Stub ====================
    ; DOS header (64 bytes)
    mov word [rdi], 0x5A4D      ; "MZ"
    mov dword [rdi+60], 0x40    ; e_lfanew -> PE header at file offset 0x40
    add rdi, 64
    
    ; ==================== PE Signature ====================
    mov dword [rdi], 0x00004550 ; "PE\0\0"
    add rdi, 4
    
    ; ==================== COFF Header ====================
    ; Machine
    mov word [rdi], IMAGE_FILE_MACHINE_AMD64
    add rdi, 2
    
    ; Number of sections
    mov word [rdi], 1          ; 1 section (.text)
    add rdi, 2
    
    ; Time date stamp
    mov dword [rdi], 0         ; not used
    add rdi, 4
    
    ; Pointer to symbol table
    mov dword [rdi], 0         ; no symbols
    add rdi, 4
    
    ; Number of symbols
    mov dword [rdi], 0         ; no symbols
    add rdi, 4
    
    ; Size of optional header
    mov word [rdi], 0x00F0     ; 240 bytes for PE32+
    add rdi, 2
    
    ; Characteristics
    mov ax, IMAGE_FILE_EXECUTABLE_IMAGE
    or ax, IMAGE_FILE_LARGE_ADDRESS_AWARE
    or ax, IMAGE_FILE_DEBUG_STRIPPED
    or ax, IMAGE_FILE_RELOCS_STRIPPED
    or ax, IMAGE_FILE_LINE_NUMS_STRIPPED
    or ax, IMAGE_FILE_LOCAL_SYMS_STRIPPED
    mov word [rdi], ax
    add rdi, 2
    
    ; ==================== Optional Header (PE32+) ====================
    ; Magic
    mov word [rdi], PE32_PLUS_MAGIC
    add rdi, 2
    
    ; Major linker version
    mov byte [rdi], 14
    add rdi, 1
    
    ; Minor linker version
    mov byte [rdi], 0
    add rdi, 1
    
    ; Size of code
    mov dword [rdi], r13d      ; code size
    add rdi, 4
    
    ; Size of initialized data
    mov dword [rdi], r13d
    add rdi, 4
    
    ; Size of uninitialized data
    mov dword [rdi], 0
    add rdi, 4
    
    ; Address of entry point
    mov eax, dword [generated_entry_offset]
    add eax, 0x1000            ; RVA inside .text section
    mov dword [rdi], eax
    add rdi, 4
    
    ; Base of code
    mov dword [rdi], 0x1000    ; RVA of .text
    add rdi, 4
    
    ; Image base
    mov rax, 0x0000000140000000   ; preferred base address
    mov qword [rdi], rax
    add rdi, 8
    
    ; Section alignment
    mov dword [rdi], 0x1000    ; 4KB
    add rdi, 4
    
    ; File alignment
    mov dword [rdi], 0x200     ; 512 bytes
    add rdi, 4
    
    ; Major OS version
    mov word [rdi], 6          ; Windows 6.x (Vista+)
    add rdi, 2
    
    ; Minor OS version
    mov word [rdi], 0
    add rdi, 2
    
    ; Major image version
    mov word [rdi], 0
    add rdi, 2
    
    ; Minor image version
    mov word [rdi], 0
    add rdi, 2
    
    ; Major subsystem version
    mov word [rdi], 6
    add rdi, 2
    
    ; Minor subsystem version
    mov word [rdi], 0
    add rdi, 2
    
    ; Win32 version value
    mov dword [rdi], 0
    add rdi, 4
    
    ; Size of image
    ; .text section: aligned to 4KB
    mov eax, r13d
    add eax, [generated_zero_tail]
    add eax, 0x1000 - 1
    and eax, ~(0x1000 - 1)
    add eax, 0x1000            ; + header size
    mov dword [rdi], eax
    add rdi, 4
    
    ; Size of headers
    mov dword [rdi], 0x400     ; 1KB for headers
    add rdi, 4
    
    ; Checksum
    mov dword [rdi], 0         ; not required
    add rdi, 4
    
    ; Subsystem
    mov word [rdi], IMAGE_SUBSYSTEM_WINDOWS_CUI
    add rdi, 2
    
    ; DLL characteristics
    mov word [rdi], 0
    add rdi, 2
    
    ; Size of stack reserve
    mov qword [rdi], 0x100000  ; 1MB
    add rdi, 8
    
    ; Size of stack commit
    mov qword [rdi], 0x4000    ; 16KB
    add rdi, 8
    
    ; Size of heap reserve
    mov qword [rdi], 0x100000  ; 1MB
    add rdi, 8
    
    ; Size of heap commit
    mov qword [rdi], 0x2000    ; 8KB
    add rdi, 8
    
    ; Loader flags
    mov dword [rdi], 0
    add rdi, 4
    
    ; Number of directory entries
    mov dword [rdi], IMAGE_NUMBEROF_DIRECTORY_ENTRIES
    add rdi, 4
    
    ; Directory entries
    ; Export directory
    mov dword [rdi], 0
    mov dword [rdi+4], 0
    add rdi, 8
    ; Import directory
    mov eax, dword [generated_import_offset]
    add eax, 0x1000
    mov dword [rdi], eax
    mov eax, dword [generated_import_size]
    mov dword [rdi+4], eax
    add rdi, 8
    ; Remaining directories are unused for now.
    mov rcx, IMAGE_NUMBEROF_DIRECTORY_ENTRIES - 2
    xor rax, rax
.zero_dirs:
    mov dword [rdi], eax
    mov dword [rdi+4], eax
    add rdi, 8
    loop .zero_dirs
    
    ; ==================== Section Headers ====================
    ; .text section
    ; Name
    mov dword [rdi], 0x7865742E    ; ".tex"
    mov dword [rdi+4], 0x00000074  ; "t\0\0\0"
    add rdi, 8
    
    ; Virtual size
    mov eax, r13d
    add eax, [generated_zero_tail] ; loader-zeroed arena for state programs
    mov dword [rdi], eax
    add rdi, 4
    
    ; Virtual address (RVA)
    mov dword [rdi], 0x1000    ; after headers
    add rdi, 4
    
    ; Size of raw data (file alignment)
    mov eax, r13d
    add eax, 0x200 - 1
    and eax, ~(0x200 - 1)
    mov dword [rdi], eax
    add rdi, 4
    
    ; Pointer to raw data
    mov dword [rdi], 0x400     ; after 1KB headers
    add rdi, 4
    
    ; Pointer to relocations
    mov dword [rdi], 0
    add rdi, 4
    
    ; Pointer to line numbers
    mov dword [rdi], 0
    add rdi, 4
    
    ; Number of relocations
    mov word [rdi], 0
    add rdi, 2
    
    ; Number of line numbers
    mov word [rdi], 0
    add rdi, 2
    
    ; Characteristics
    mov eax, IMAGE_SCN_CNT_CODE
    or eax, IMAGE_SCN_MEM_EXECUTE
    or eax, IMAGE_SCN_MEM_READ
    or eax, IMAGE_SCN_MEM_WRITE
    mov dword [rdi], eax
    add rdi, 4
    
    ; ==================== Write Code ====================
    ; Calculate where code goes
    mov rdi, rbx               ; start of buffer
    add rdi, 0x400             ; after headers
    
    ; Copy code
    mov rsi, r12               ; source code
    mov rcx, r13               ; code size
    rep movsb
    
    ; Pad to file alignment
    mov rcx, r13
    add rcx, 0x200 - 1
    and rcx, ~(0x200 - 1)
    sub rcx, r13
    jz .no_padding
    
    xor al, al
    rep stosb
    
.no_padding:
    ; Calculate total size
    mov rax, rbx               ; buffer start
    mov rdx, rdi               ; current position
    sub rdx, rax               ; total size
    
    pop r13
    pop r12
    pop rbx
    ret
