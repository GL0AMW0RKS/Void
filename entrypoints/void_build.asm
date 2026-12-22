; Void build command
; Usage:
;   void_build <input-file> [output-file] [--exe|--dll|--sys] [--windows|--linux|--macos]

%include "compiler/common/strings.asm"
%include "compiler/common/fileio.asm"
%include "compiler/common/project_loader.asm"

BITS 64
DEFAULT REL

extern parse
extern generate_code
extern generate_pe
extern generate_elf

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

%define TARGET_WINDOWS 1
%define TARGET_LINUX   2
%define TARGET_MACOS   3

%define FORMAT_EXE     1
%define FORMAT_DLL     2
%define FORMAT_SYS     3

section .data
    msg_usage db "Void Build", 10
              db "Usage: void_build <input-file|project-dir> [output] [--exe|--dll|--sys] [--windows|--linux|--macos]", 10, 0
    msg_building db "Building...", 10, 0
    msg_done db "Build complete", 10, 0
    msg_error db "Build failed", 10, 0
    msg_unsupported db "Target not implemented yet", 10, 0
    msg_resolve_error db "Unable to resolve input file or project main", 10, 0
    msg_output db "Output: ", 0
    newline db 10, 0

    ext_exe db ".exe", 0
    ext_dll db ".dll", 0
    ext_sys db ".sys", 0

    opt_exe_a db "--exe", 0
    opt_exe_b db "-exe", 0
    opt_dll_a db "--dll", 0
    opt_dll_b db "-dll", 0
    opt_sys_a db "--sys", 0
    opt_sys_b db "-sys", 0
    opt_win_a db "--windows", 0
    opt_win_b db "-windows", 0
    opt_win_c db "-Windows", 0
    opt_linux_a db "--linux", 0
    opt_linux_b db "-linux", 0
    opt_linux_c db "-Linux", 0
    opt_macos_a db "--macos", 0
    opt_macos_b db "-macos", 0
    opt_macos_c db "-macOS", 0

    default_project_main_a db "main.a", 0
    default_project_main_void db "main.void", 0

section .bss
    argc resq 1
    argv resq 16
    cmdline_buffer resb 4096

    input_filename resq 1
    output_filename resq 1
    target_platform resq 1
    output_format resq 1

    source_data resb 262144
    source_len resq 1
    checked_program_ptr resq 1

    generated_code_ptr resq 1
    code_size resq 1
    pe_buffer_ptr resq 1
    pe_size resq 1

    output_path_buffer resb 512
    resolved_input_buffer resb 512
    bytes_written resq 1

section .text
    global _start

_start:
    push rbp
    mov rbp, rsp

    mov qword [target_platform], TARGET_WINDOWS
    mov qword [output_format], FORMAT_EXE
    mov qword [output_filename], 0

    %if PLATFORM_WINDOWS
        call init_console_utf8
        call parse_windows_command_line
    %else
        mov [argc], rdi
        mov [argv], rsi
    %endif

    mov rax, [argc]
    cmp rax, 2
    jl .show_usage

    lea rbx, [argv]
    mov rax, [rbx+8]
    mov [input_filename], rax

    call parse_options
    test rax, rax
    jz .show_usage

    mov rdi, [input_filename]
    call resolve_input_path
    test rax, rax
    jz .resolve_error
    mov [input_filename], rax

    cmp qword [output_filename], 0
    jne .have_output
    mov rdi, [input_filename]
    mov rsi, [output_format]
    call derive_output_path
    mov [output_filename], rax

.have_output:
    lea rdi, [msg_building]
    call print_string

    mov rdi, [input_filename]
    lea rsi, [source_data]
    mov rdx, 262144
    call load_project_source
    test rax, rax
    jz .build_error
    mov [source_len], rax

    lea rdi, [source_data]
    mov rsi, [source_len]
    call parse
    test rax, rax
    jz .build_error
    mov [checked_program_ptr], rax

    cmp qword [target_platform], TARGET_LINUX
    je .build_linux_exe

    mov rdi, [checked_program_ptr]
    call generate_code
    test rax, rax
    jz .build_error
    mov [generated_code_ptr], rax
    mov [code_size], rdx

    cmp qword [target_platform], TARGET_WINDOWS
    jne .unsupported
    cmp qword [output_format], FORMAT_EXE
    jne .unsupported

    mov rdi, [generated_code_ptr]
    mov rsi, [code_size]
    call generate_pe
    test rax, rax
    jz .build_error
    mov [pe_buffer_ptr], rax
    mov [pe_size], rdx

    mov rdi, [output_filename]
    call file_open_write
    test rax, rax
    jz .build_error
    mov rbx, rax

    mov rdi, rbx
    mov rsi, [pe_buffer_ptr]
    mov rdx, [pe_size]
    call file_write
    test rax, rax
    jz .build_error

    mov rdi, rbx
    call file_close

    lea rdi, [msg_done]
    call print_string
    lea rdi, [msg_output]
    call print_string
    mov rdi, [output_filename]
    call print_string
    lea rdi, [newline]
    call print_string
    jmp exit_success

.build_linux_exe:
    cmp qword [output_format], FORMAT_EXE
    jne .unsupported

    mov rdi, [checked_program_ptr]
    call generate_elf
    test rax, rax
    jz .build_error
    mov [pe_buffer_ptr], rax
    mov [pe_size], rdx

    mov rdi, [output_filename]
    call file_open_write
    test rax, rax
    jz .build_error
    mov rbx, rax

    mov rdi, rbx
    mov rsi, [pe_buffer_ptr]
    mov rdx, [pe_size]
    call file_write
    test rax, rax
    jz .build_error

    mov rdi, rbx
    call file_close

    lea rdi, [msg_done]
    call print_string
    lea rdi, [msg_output]
    call print_string
    mov rdi, [output_filename]
    call print_string
    lea rdi, [newline]
    call print_string
    jmp exit_success

.unsupported:
    lea rdi, [msg_unsupported]
    call print_string
    jmp exit_fail

.show_usage:
    lea rdi, [msg_usage]
    call print_string
    jmp exit_fail

.build_error:
    lea rdi, [msg_error]
    call print_string
    jmp exit_fail

.resolve_error:
    lea rdi, [msg_resolve_error]
    call print_string
    jmp exit_fail

parse_options:
    push rbx
    push r12
    push r13

    lea r12, [argv]
    mov r13, [argc]
    mov rbx, 2

.loop:
    cmp rbx, r13
    jge .ok
    mov rdi, [r12+rbx*8]
    cmp byte [rdi], '-'
    jne .maybe_output

    lea rsi, [opt_exe_a]
    call str_eq_literal
    test rax, rax
    jnz .set_exe
    mov rdi, [r12+rbx*8]
    lea rsi, [opt_exe_b]
    call str_eq_literal
    test rax, rax
    jnz .set_exe

    mov rdi, [r12+rbx*8]
    lea rsi, [opt_dll_a]
    call str_eq_literal
    test rax, rax
    jnz .set_dll
    mov rdi, [r12+rbx*8]
    lea rsi, [opt_dll_b]
    call str_eq_literal
    test rax, rax
    jnz .set_dll

    mov rdi, [r12+rbx*8]
    lea rsi, [opt_sys_a]
    call str_eq_literal
    test rax, rax
    jnz .set_sys
    mov rdi, [r12+rbx*8]
    lea rsi, [opt_sys_b]
    call str_eq_literal
    test rax, rax
    jnz .set_sys

    mov rdi, [r12+rbx*8]
    lea rsi, [opt_win_a]
    call str_eq_literal
    test rax, rax
    jnz .set_windows
    mov rdi, [r12+rbx*8]
    lea rsi, [opt_win_b]
    call str_eq_literal
    test rax, rax
    jnz .set_windows
    mov rdi, [r12+rbx*8]
    lea rsi, [opt_win_c]
    call str_eq_literal
    test rax, rax
    jnz .set_windows

    mov rdi, [r12+rbx*8]
    lea rsi, [opt_linux_a]
    call str_eq_literal
    test rax, rax
    jnz .set_linux
    mov rdi, [r12+rbx*8]
    lea rsi, [opt_linux_b]
    call str_eq_literal
    test rax, rax
    jnz .set_linux
    mov rdi, [r12+rbx*8]
    lea rsi, [opt_linux_c]
    call str_eq_literal
    test rax, rax
    jnz .set_linux

    mov rdi, [r12+rbx*8]
    lea rsi, [opt_macos_a]
    call str_eq_literal
    test rax, rax
    jnz .set_macos
    mov rdi, [r12+rbx*8]
    lea rsi, [opt_macos_b]
    call str_eq_literal
    test rax, rax
    jnz .set_macos
    mov rdi, [r12+rbx*8]
    lea rsi, [opt_macos_c]
    call str_eq_literal
    test rax, rax
    jnz .set_macos

    xor rax, rax
    jmp .done

.maybe_output:
    cmp qword [output_filename], 0
    jne .fail
    mov rax, [r12+rbx*8]
    mov [output_filename], rax
    inc rbx
    jmp .loop

.set_exe:
    mov qword [output_format], FORMAT_EXE
    inc rbx
    jmp .loop

.set_dll:
    mov qword [output_format], FORMAT_DLL
    inc rbx
    jmp .loop

.set_sys:
    mov qword [output_format], FORMAT_SYS
    inc rbx
    jmp .loop

.set_windows:
    mov qword [target_platform], TARGET_WINDOWS
    inc rbx
    jmp .loop

.set_linux:
    mov qword [target_platform], TARGET_LINUX
    inc rbx
    jmp .loop

.set_macos:
    mov qword [target_platform], TARGET_MACOS
    inc rbx
    jmp .loop

.fail:
    xor rax, rax
    jmp .done

.ok:
    mov rax, 1

.done:
    pop r13
    pop r12
    pop rbx
    ret

derive_output_path:
    ; rdi = input path, rsi = format id
    push rbx
    push r12
    push r13
    push r14

    mov r12, rdi
    mov r13, rsi
    lea r14, [output_path_buffer]
    mov rbx, r12
    xor r10, r10
    mov r11, -1

.scan:
    mov al, [rbx]
    cmp al, 0
    je .copy_base
    cmp al, '\'
    je .path_sep
    cmp al, '/'
    je .path_sep
    cmp al, '.'
    je .remember_dot
    inc rbx
    jmp .scan

.path_sep:
    mov r11, -1
    inc rbx
    jmp .scan

.remember_dot:
    mov r11, rbx
    inc rbx
    jmp .scan

.copy_base:
    mov rbx, r12
.copy_loop:
    cmp r11, -1
    je .copy_char
    cmp rbx, r11
    je .append_ext
.copy_char:
    mov al, [rbx]
    cmp al, 0
    je .append_ext
    mov [r14], al
    inc r14
    inc rbx
    jmp .copy_loop

.append_ext:
    cmp r13, FORMAT_EXE
    jne .select_ext
    cmp qword [target_platform], TARGET_WINDOWS
    jne .finish_name

.select_ext:
    cmp r13, FORMAT_DLL
    je .use_dll
    cmp r13, FORMAT_SYS
    je .use_sys
    lea rsi, [ext_exe]
    jmp .copy_ext

.use_dll:
    lea rsi, [ext_dll]
    jmp .copy_ext

.use_sys:
    lea rsi, [ext_sys]

.copy_ext:
    mov rdi, r14
    call strcpy
    lea rax, [output_path_buffer]
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

.finish_name:
    mov byte [r14], 0
    lea rax, [output_path_buffer]
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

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
