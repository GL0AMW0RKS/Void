; Void interactive terminal / REPL
; Usage:
;   void
;   void terminal

%include "compiler/common/strings.asm"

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
extern GetModuleFileNameA
extern CreateProcessA
extern GetCurrentDirectoryA
extern SetCurrentDirectoryA
extern WaitForSingleObject
extern GetExitCodeProcess
extern CloseHandle
extern SetConsoleCP
extern SetConsoleOutputCP
extern GetStdHandle
extern ReadFile
extern WriteFile
%endif

%define PRINT_KIND_INT 1
%define PRINT_KIND_STRING 2

section .data
    banner db "Void REPL", 10
           db "Type Void code and press Enter. Type 'exit' to quit.", 10, 0
    prompt db "Void REPL> ", 0
    msg_error db "Run failed", 10, 0
    msg_cd_error db "Directory change failed", 10, 0
    text_exit db "exit", 0
    text_quit db "quit", 0
    text_pwd db "pwd", 0
    text_cd db "cd", 0
    text_clear db "clear", 0
    text_cls db "cls", 0
    shell_prefix db "cmd.exe /C ", 0
    clear_ansi db 27, "[2J", 27, "[H", 0
    newline db 10, 0
    tool_install db "void_install.exe", 0
    STARTF_USESTDHANDLES equ 00000100h

section .bss
    line_buffer resb 4096
    input_char resb 1
    current_dir_buffer resb 1024
    number_buffer resb 32
    bytes_written resq 1
    bytes_read resq 1
    checked_program_ptr resq 1
    module_dir_buffer resb 1024
    child_tool_path_buffer resb 1024
    child_command_line resb 2048
    startup_info resb 104
    process_info resb 24
    child_exit_code resq 1

section .text
    global _start

_start:
    push rbp
    mov rbp, rsp
    call init_console_utf8
    call cache_module_directory
    lea rdi, [banner]
    call print_string

.repl_loop:
    lea rdi, [prompt]
    call print_string
    call read_line
    test rax, rax
    jz exit_success

    lea rdi, [line_buffer]
    call strlen
    test rax, rax
    jz .repl_loop

    lea rdi, [line_buffer]
    lea rsi, [text_exit]
    call str_eq_literal
    test rax, rax
    jnz exit_success

    lea rdi, [line_buffer]
    lea rsi, [text_quit]
    call str_eq_literal
    test rax, rax
    jnz exit_success

    call try_builtin_command
    test rax, rax
    jnz .repl_loop

    lea rdi, [line_buffer]
    call strlen
    mov rsi, rax
    lea rdi, [line_buffer]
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
    je .repl_loop

    xor rbx, rbx
.print_loop:
    cmp rbx, [rax]
    jge .repl_loop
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

.run_error:
    lea rdi, [msg_error]
    call print_string
    jmp .repl_loop

try_builtin_command:
    lea rdi, [line_buffer]
    lea rsi, [text_pwd]
    call str_eq_literal
    test rax, rax
    jz .check_clear
    call print_working_directory
    mov rax, 1
    ret

.check_clear:
    lea rdi, [line_buffer]
    lea rsi, [text_clear]
    call str_eq_literal
    test rax, rax
    jnz .do_clear
    lea rdi, [line_buffer]
    lea rsi, [text_cls]
    call str_eq_literal
    test rax, rax
    jz .check_cd
.do_clear:
    lea rdi, [clear_ansi]
    call print_string
    mov rax, 1
    ret

.check_cd:
    lea rdi, [line_buffer]
    lea rsi, [text_cd]
    call starts_with_literal
    test rax, rax
    jz .not_builtin

    lea rbx, [line_buffer + 2]
.skip_cd_ws:
    mov al, [rbx]
    cmp al, ' '
    je .advance_cd_ws
    cmp al, 9
    je .advance_cd_ws
    jmp .cd_target
.advance_cd_ws:
    inc rbx
    jmp .skip_cd_ws

.cd_target:
    cmp byte [rbx], 0
    jne .set_cd
    call print_working_directory
    mov rax, 1
    ret

.set_cd:
    %if PLATFORM_WINDOWS
        mov rcx, rbx
        sub rsp, 32
        call SetCurrentDirectoryA
        add rsp, 32
        test rax, rax
        jnz .cd_ok
    %endif
    lea rdi, [msg_cd_error]
    call print_string
.cd_ok:
    mov rax, 1
    ret

.not_builtin:
    xor rax, rax
    ret

print_working_directory:
    %if PLATFORM_WINDOWS
        mov ecx, 1024
        lea rdx, [current_dir_buffer]
        sub rsp, 32
        call GetCurrentDirectoryA
        add rsp, 32
        test rax, rax
        jz .done
        lea rdi, [current_dir_buffer]
        call print_string
        lea rdi, [newline]
        call print_string
    %endif
.done:
    ret

run_shell_command:
    %if PLATFORM_WINDOWS
        lea rdi, [child_command_line]
        lea rsi, [shell_prefix]
        call strcpy
        lea rdi, [child_command_line]
        call strlen
        lea rdi, [child_command_line + rax]
        lea rsi, [line_buffer]
        call strcpy
        lea rax, [child_command_line]
        call launch_child_process
        ret
    %else
        xor rax, rax
        ret
    %endif

starts_with_literal:
    push rbx
.loop:
    mov al, [rsi]
    test al, al
    jz .match
    mov bl, [rdi]
    cmp bl, al
    jne .no_match
    inc rdi
    inc rsi
    jmp .loop
.match:
    mov al, [rdi]
    cmp al, 0
    je .yes
    cmp al, ' '
    je .yes
    cmp al, 9
    je .yes
.no_match:
    xor rax, rax
    pop rbx
    ret
.yes:
    mov rax, 1
    pop rbx
    ret

; returns rax = 1 if line read, 0 on EOF/error
read_line:
    %if PLATFORM_WINDOWS
        push rbx
        mov rcx, -10
        sub rsp, 32
        call GetStdHandle
        add rsp, 32
        mov rbx, rax
        xor rsi, rsi
.read_next_char:
        mov rcx, rbx
        lea rdx, [input_char]
        mov r8d, 1
        lea r9, [bytes_read]
        sub rsp, 40
        mov qword [rsp+32], 0
        call ReadFile
        add rsp, 40
        test rax, rax
        jz .finish_or_fail
        mov rax, [bytes_read]
        test rax, rax
        jz .finish_or_fail

        mov al, [input_char]
        cmp al, 13
        je .read_next_char
        cmp al, 10
        je .done
        cmp rsi, 4095
        jae .done
        mov [line_buffer+rsi], al
        inc rsi
        jmp .read_next_char

.finish_or_fail:
        test rsi, rsi
        jz .eof
.done:
        mov byte [line_buffer+rsi], 0
        cmp rsi, 3
        jl .return_line
        cmp byte [line_buffer], 0EFh
        jne .return_line
        cmp byte [line_buffer+1], 0BBh
        jne .return_line
        cmp byte [line_buffer+2], 0BFh
        jne .return_line
        lea rdi, [line_buffer]
        lea rdx, [line_buffer+3]
.strip_bom:
        mov al, [rdx]
        mov [rdi], al
        inc rdi
        inc rdx
        test al, al
        jnz .strip_bom
.return_line:
        mov rax, 1
        pop rbx
        ret
    %else
        xor rax, rax
        ret
    %endif

.eof:
    pop rbx
    mov byte [line_buffer], 0
    xor rax, rax
    ret

.fail:
    xor rax, rax
    ret

; rdi = buffer, rcx = bytes read
strip_line_endings:
    xor rbx, rbx
.scan:
    cmp rbx, rcx
    jge .terminate
    mov al, [rdi+rbx]
    cmp al, 13
    je .cut
    cmp al, 10
    je .cut
    inc rbx
    jmp .scan

.cut:
    mov byte [rdi+rbx], 0
    ret

.terminate:
    mov byte [rdi+rcx], 0
    ret

cache_module_directory:
    %if PLATFORM_WINDOWS
        xor rcx, rcx
        lea rdx, [module_dir_buffer]
        mov r8d, 1024
        sub rsp, 32
        call GetModuleFileNameA
        add rsp, 32
        lea rdi, [module_dir_buffer]
        call strip_filename_from_path
    %endif
    ret

launch_install_helper:
    push rbx
    lea rdi, [tool_install]
    call build_child_command_line
    test rax, rax
    jz .done
    call launch_child_process
.done:
    pop rbx
    ret

build_child_command_line:
    call build_child_tool_path
    mov rsi, rax
    lea rdi, [child_command_line]
    mov byte [rdi], '"'
    inc rdi
    call strcpy
    lea rdi, [child_command_line + 1]
    call strlen
    lea rdi, [child_command_line + 1]
    add rdi, rax
    mov byte [rdi], '"'
    inc rdi
    mov byte [rdi], 0
    lea rax, [child_command_line]
    ret

build_child_tool_path:
    push rbx
    lea rdi, [child_tool_path_buffer]
    lea rsi, [module_dir_buffer]
    call strcpy
    lea rdi, [child_tool_path_buffer]
    call strlen
    lea rbx, [child_tool_path_buffer]
    add rbx, rax
    cmp rbx, child_tool_path_buffer
    je .copy_tool
    mov al, [rbx-1]
    cmp al, '\'
    je .copy_tool
    mov byte [rbx], '\'
    inc rbx
.copy_tool:
    mov rdi, rbx
    lea rsi, [tool_install]
    call strcpy
    lea rax, [child_tool_path_buffer]
    pop rbx
    ret

launch_child_process:
    lea rdi, [startup_info]
    xor rsi, rsi
    mov rdx, 104
    call memset
    lea rdi, [process_info]
    xor rsi, rsi
    mov rdx, 24
    call memset
    mov dword [startup_info], 104
    mov dword [startup_info+60], STARTF_USESTDHANDLES

    mov rcx, -10
    sub rsp, 32
    call GetStdHandle
    add rsp, 32
    mov [startup_info+80], rax

    mov rcx, -11
    sub rsp, 32
    call GetStdHandle
    add rsp, 32
    mov [startup_info+88], rax
    mov [startup_info+96], rax

    xor rcx, rcx
    lea rdx, [child_command_line]
    xor r8, r8
    xor r9, r9
    sub rsp, 88
    mov qword [rsp+32], 1
    mov qword [rsp+40], 0
    mov qword [rsp+48], 0
    mov qword [rsp+56], 0
    lea rax, [startup_info]
    mov [rsp+64], rax
    lea rax, [process_info]
    mov [rsp+72], rax
    call CreateProcessA
    add rsp, 88
    test rax, rax
    jz .fail

    mov rcx, [process_info]
    mov rdx, 0FFFFFFFFh
    sub rsp, 40
    call WaitForSingleObject
    add rsp, 40

    mov rcx, [process_info]
    lea rdx, [child_exit_code]
    sub rsp, 40
    call GetExitCodeProcess
    add rsp, 40

    mov rcx, [process_info]
    sub rsp, 40
    call CloseHandle
    add rsp, 40

    mov rcx, [process_info+8]
    sub rsp, 40
    call CloseHandle
    add rsp, 40

    mov rax, 1
    ret
.fail:
    xor rax, rax
    ret

strip_filename_from_path:
    push rbx
    mov rbx, rdi
    call strlen
    add rbx, rax
.scan_back:
    cmp rbx, rdi
    je .done
    dec rbx
    mov al, [rbx]
    cmp al, '\'
    je .cut
    cmp al, '/'
    je .cut
    jmp .scan_back
.cut:
    mov byte [rbx], 0
.done:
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
    %endif
    ret

init_console_utf8:
    %if PLATFORM_WINDOWS
        mov ecx, 65001
        sub rsp, 32
        call SetConsoleOutputCP
        add rsp, 32
        mov ecx, 65001
        sub rsp, 32
        call SetConsoleCP
        add rsp, 32
    %endif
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
