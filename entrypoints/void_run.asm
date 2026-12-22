; Void run command
; Usage:
;   void_run <input-file>

%include "compiler/common/strings.asm"
%include "compiler/common/fileio.asm"
%include "compiler/common/project_loader.asm"

BITS 64
DEFAULT REL

extern parse
extern execute_program

%ifidn __OUTPUT_FORMAT__, win64
    %define PLATFORM_WINDOWS 1
%else
    %define PLATFORM_WINDOWS 0
%endif

%if PLATFORM_WINDOWS
extern ExitProcess
extern GetCommandLineA
extern SetConsoleOutputCP
extern GetStdHandle
extern WriteFile
%endif

%define PRINT_KIND_INT 1
%define PRINT_KIND_STRING 2

section .data
    msg_usage db "Void Run", 10
              db "Usage: void_run <input-file|project-dir>", 10, 0
    msg_error db "Run failed", 10, 0
    msg_resolve_error db "Unable to resolve input file or project main", 10, 0
    newline db 10, 0
    default_project_main_a db "main.a", 0
    default_project_main_void db "main.void", 0

section .bss
    argc resq 1
    argv resq 16
    cmdline_buffer resb 4096

    input_filename resq 1
    input_handle resq 1
    checked_program_ptr resq 1
    source_data resb 262144
    source_len resq 1
    resolved_input_buffer resb 512
    number_buffer resb 32
    bytes_written resq 1

section .text
    global _start

_start:
    push rbp
    mov rbp, rsp

    %if PLATFORM_WINDOWS
        call init_console_utf8
        call parse_windows_command_line
    %else
        mov [argc], rdi
        mov [argv], rsi
    %endif

    cmp qword [argc], 2
    jne .show_usage

    lea rbx, [argv]
    mov rax, [rbx+8]
    mov [input_filename], rax

    mov rdi, [input_filename]
    call resolve_input_path
    test rax, rax
    jz .resolve_error
    mov [input_filename], rax

    mov rdi, [input_filename]
    lea rsi, [source_data]
    mov rdx, 262144
    call load_project_source
    test rax, rax
    jz .run_error
    mov [source_len], rax

    lea rdi, [source_data]
    mov rsi, [source_len]
    call parse
    test rax, rax
    jz .run_error
    mov rdi, rax
    call execute_program
    test rax, rax
    jz .run_error
    mov [checked_program_ptr], rax

    mov rax, [checked_program_ptr]
    cmp qword [rax], 0
    je exit_success

    xor rbx, rbx
.print_loop:
    cmp rbx, [rax]
    jge exit_success
    mov rcx, [rax+8]
    mov rdx, [rax+16]
    mov r8, [rcx+rbx*8]
    cmp r8, PRINT_KIND_STRING
    je .print_string_item
    mov rdi, [rdx+rbx*8]
    lea rsi, [number_buffer]
    call int_to_str
    mov rdi, rax
    call print_string
    jmp .print_newline

.print_string_item:
    mov rdi, [rdx+rbx*8]
    call print_string

.print_newline:
    lea rdi, [newline]
    call print_string
    mov rax, [checked_program_ptr]
    inc rbx
    jmp .print_loop

    jmp exit_success

.show_usage:
    lea rdi, [msg_usage]
    call print_string
    jmp exit_fail

.run_error:
    lea rdi, [msg_error]
    call print_string
    jmp exit_fail

.resolve_error:
    lea rdi, [msg_resolve_error]
    call print_string
    jmp exit_fail

resolve_input_path:
    ; rdi = user-provided input path
    ; returns rax = resolved readable source file path, or 0 on failure
    push rbx
    push r12

    mov r12, rdi
    call file_exists_readable
    test rax, rax
    jnz .use_original

    mov rdi, r12
    lea rsi, [default_project_main_a]
    call build_project_candidate
    lea rdi, [resolved_input_buffer]
    call file_exists_readable
    test rax, rax
    jnz .use_buffer

    mov rdi, r12
    lea rsi, [default_project_main_void]
    call build_project_candidate
    lea rdi, [resolved_input_buffer]
    call file_exists_readable
    test rax, rax
    jnz .use_buffer

    xor rax, rax
    jmp .done

.use_original:
    mov rax, r12
    jmp .done

.use_buffer:
    lea rax, [resolved_input_buffer]

.done:
    pop r12
    pop rbx
    ret

build_project_candidate:
    ; rdi = base path, rsi = filename
    ; writes joined path to resolved_input_buffer
    push rbx
    push r12
    push r13

    mov r12, rdi
    mov r13, rsi
    lea rbx, [resolved_input_buffer]

.copy_base:
    mov al, [r12]
    test al, al
    jz .after_base
    mov [rbx], al
    inc r12
    inc rbx
    jmp .copy_base

.after_base:
    lea rax, [resolved_input_buffer]
    cmp rbx, rax
    je .add_sep
    mov al, [rbx-1]
    cmp al, '\'
    je .copy_name
    cmp al, '/'
    je .copy_name

.add_sep:
    mov byte [rbx], '\'
    inc rbx

.copy_name:
    mov rsi, r13
    mov rdi, rbx
    call strcpy

    pop r13
    pop r12
    pop rbx
    ret

file_exists_readable:
    ; rdi = candidate path
    ; returns rax = 1 if readable file exists, otherwise 0
    push rbx

    call file_open_read
    test rax, rax
    jz .missing
    mov rbx, rax
    mov rdi, rbx
    call file_close
    mov rax, 1
    pop rbx
    ret

.missing:
    xor rax, rax
    pop rbx
    ret

print_string:
    push rdi
    call strlen
    mov r8, rax
    pop rdx

    %if PLATFORM_WINDOWS
        mov rcx, -11
        sub rsp, 32
        call GetStdHandle
        add rsp, 32
        mov rcx, rax
        lea r9, [bytes_written]
        sub rsp, 40
        mov qword [rsp+32], 0
        call WriteFile
        add rsp, 40
    %else
        mov rax, 1
        mov rsi, rdx
        mov rdi, 1
        mov rdx, r8
        syscall
    %endif
    ret

init_console_utf8:
    %if PLATFORM_WINDOWS
        mov ecx, 65001
        sub rsp, 32
        call SetConsoleOutputCP
        add rsp, 32
    %endif
    ret

parse_windows_command_line:
    push rbx
    push rsi
    push rdi

    sub rsp, 32
    call GetCommandLineA
    add rsp, 32

    mov rsi, rax
    lea rdi, [cmdline_buffer]
.copy_loop:
    mov al, [rsi]
    mov [rdi], al
    inc rsi
    inc rdi
    test al, al
    jnz .copy_loop

    lea rsi, [cmdline_buffer]
    xor rbx, rbx

.next_arg:
    cmp rbx, 16
    jge .done
.skip_ws:
    mov al, [rsi]
    cmp al, ' '
    je .skip_one
    cmp al, 9
    je .skip_one
    cmp al, 0
    je .done
    jmp .start_arg
.skip_one:
    inc rsi
    jmp .skip_ws

.start_arg:
    cmp byte [rsi], '"'
    jne .plain_arg
    inc rsi
    mov [argv + rbx*8], rsi
.quoted_loop:
    mov al, [rsi]
    cmp al, 0
    je .commit_tail
    cmp al, '"'
    je .end_quoted
    inc rsi
    jmp .quoted_loop
.end_quoted:
    mov byte [rsi], 0
    inc rsi
    inc rbx
    jmp .next_arg

.plain_arg:
    mov [argv + rbx*8], rsi
.plain_loop:
    mov al, [rsi]
    cmp al, 0
    je .commit_tail
    cmp al, ' '
    je .end_plain
    cmp al, 9
    je .end_plain
    inc rsi
    jmp .plain_loop
.end_plain:
    mov byte [rsi], 0
    inc rsi
    inc rbx
    jmp .next_arg

.commit_tail:
    inc rbx

.done:
    mov [argc], rbx
    pop rdi
    pop rsi
    pop rbx
    ret

exit_success:
    %if PLATFORM_WINDOWS
        xor ecx, ecx
        call ExitProcess
    %else
        mov rax, 60
        xor rdi, rdi
        syscall
    %endif

exit_fail:
    %if PLATFORM_WINDOWS
        mov ecx, 1
        call ExitProcess
    %else
        mov rax, 60
        mov rdi, 1
        syscall
    %endif
