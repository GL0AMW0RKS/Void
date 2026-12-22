; Host-side emulation entry point for the Void compiler test harness.
;
; This file is NOT part of the shipped compiler. It is assembled together with
; compiler/parser.asm and compiler/codegen.asm into one flat binary that the
; Unicorn-based harness runs under a Linux syscall ABI, so the real parse and
; code generation paths can be exercised on any host without a Windows toolchain.
;
; Pipeline: read input.void -> parse -> generate_code -> dump
;           [u64 code_len][u64 import_offset][u64 code_end]
;           [16 x u64 runtime routine offsets][code bytes] to code.bin
;
; The harness then loads those bytes as machine code and executes them.

BITS 64
DEFAULT REL

section .text
global _start
_start:
    jmp emu_main

%include "compiler/common/memory.asm"
%include "compiler/common/strings.asm"
%include "compiler/common/fileio.asm"

section .data
    emu_input_path    db "/tmp/void_e2e/input.void", 0
    emu_pe_path db "/tmp/void_e2e/voidc_pe.bin", 0
    emu_manifest_path db "/tmp/void_e2e/code.bin", 0
    emu_msg_ok        db "[emu] compile ok", 10, 0
    emu_msg_fail      db "[emu] parse failed: ", 0
    emu_msg_codegen   db "[emu] codegen failed", 10, 0
    emu_msg_noopen    db "[emu] cannot open manifest", 10, 0

section .bss
    emu_source    resb 262144
    emu_len       resq 1
    emu_code_ptr  resq 1
    emu_code_len  resq 1
    emu_handle    resq 1
    emu_pe_handle resq 1
    emu_pe_ptr    resq 1
    emu_pe_len    resq 1
    emu_hdr       resq 2

section .text
emu_main:
    push rbp
    mov rbp, rsp

    lea rdi, [rel emu_input_path]
    lea rsi, [rel emu_source]
    mov rdx, 262144
    call read_entire_file
    test rax, rax
    jz .fail
    mov [rel emu_len], rax

    lea rdi, [rel emu_source]
    mov rsi, [rel emu_len]
    call parse
    test rax, rax
    jz .fail

    mov rdi, rax
    call generate_code
    test rax, rax
    jz .codegen_fail
    mov [rel emu_code_ptr], rax
    mov [rel emu_code_len], rdx

    lea rdi, [rel emu_manifest_path]
    call file_open_write
    test rax, rax
    jz .no_manifest

    mov [rel emu_handle], rax
    mov rdi, rax
    lea rsi, [rel emu_code_len]
    mov rdx, 8
    call file_write

    mov rdi, [rel emu_handle]
    lea rsi, [rel generated_import_offset]
    mov rdx, 8
    call file_write

    mov rdi, [rel emu_handle]
    lea rsi, [rel code_end_offset]
    mov rdx, 8
    call file_write

    mov rdi, [rel emu_handle]
    lea rsi, [rel runtime_offsets]
    mov rdx, 128
    call file_write

    mov rdi, [rel emu_handle]
    mov rsi, [rel emu_code_ptr]
    mov rdx, [rel emu_code_len]
    call file_write

    mov rdi, [rel emu_handle]
    call file_close

    ; ---- write the PE the compiler itself produces (no linker involved) ----
    lea rdi, [rel emu_pe_path]
    call file_open_write
    test rax, rax
    jz .pe_skip
    mov [rel emu_pe_handle], rax
    mov rdi, [rel emu_code_ptr]
    mov rsi, [rel emu_code_len]
    call generate_pe
    mov [rel emu_pe_ptr], rax
    mov [rel emu_pe_len], rdx
    mov rdi, [rel emu_pe_handle]
    lea rsi, [rel emu_pe_len]
    mov rdx, 8
    call file_write
    mov rdi, [rel emu_pe_handle]
    mov rsi, [rel emu_pe_ptr]
    mov rdx, [rel emu_pe_len]
    call file_write
    mov rdi, [rel emu_pe_handle]
    call file_close
.pe_skip:

    lea rdi, [rel emu_msg_ok]
    call emu_print
    xor rdi, rdi
    mov rax, 60
    syscall

.codegen_fail:
    lea rdi, [rel emu_msg_codegen]
    call emu_print

    mov rdi, 3
    mov rax, 60
    syscall

.no_manifest:
    lea rdi, [rel emu_msg_noopen]
    call emu_print
    mov rdi, 2
    mov rax, 60
    syscall

.fail:
    lea rdi, [rel emu_msg_fail]
    call emu_print
    call get_parse_error_message
    mov rdi, rax
    call emu_print
    mov rdi, 1
    mov rax, 60
    syscall

; rdi = null-terminated message
emu_print:
    push rbx
    mov rbx, rdi
    call strlen
    mov rdx, rax
    mov rsi, rbx
    mov rdi, 1
    mov rax, 1
    syscall
    pop rbx
    ret
