; Void shell terminal host
; Launches the native shell and keeps Void branding on the window title.

%include "compiler/common/strings.asm"

BITS 64
DEFAULT REL

%ifidn __OUTPUT_FORMAT__, win64
    %define PLATFORM_WINDOWS 1
    %define PLATFORM_MACOS 0
%elifidn __OUTPUT_FORMAT__, macho64
    %define PLATFORM_WINDOWS 0
    %define PLATFORM_MACOS 1
%else
    %define PLATFORM_WINDOWS 0
    %define PLATFORM_MACOS 0
%endif

%if PLATFORM_WINDOWS
extern ExitProcess
extern CreateProcessA
extern WaitForSingleObject
extern GetExitCodeProcess
extern CloseHandle
extern GetStdHandle
extern GetModuleFileNameA
extern SetConsoleOutputCP
extern SetConsoleCP
extern SetConsoleTitleA
%endif

section .data
    title_text db "Void Terminal", 0
    shell_command db `powershell.exe -NoLogo -NoExit -Command "$env:Path = (Resolve-Path '.\\exe').Path + ';' + $env:Path"`, 0
    STARTF_USESTDHANDLES equ 00000100h
    SYS_EXIT_MACOS equ 02000001h
    SYS_EXECVE_MACOS equ 0200003Bh

    macos_shell_path db "/bin/zsh", 0
    macos_arg_interactive db "-i", 0
    macos_env_ps1 db "PS1=Void> ", 0
    macos_env_prompt db "PROMPT=Void> ", 0
    macos_env_term db "TERM_PROGRAM=Void", 0

section .bss
    startup_info resb 104
    process_info resb 24
    child_exit_code resq 1
    module_path_buffer resb 1024
    launch_dir_buffer resb 1024
    macos_argv resq 3
    macos_envp resq 4

section .text
    global _start

_start:
    push rbp
    mov rbp, rsp

    %if PLATFORM_WINDOWS
        call init_console_utf8
        call cache_launch_directory
        lea rcx, [title_text]
        sub rsp, 32
        call SetConsoleTitleA
        add rsp, 32

        call launch_shell
        test rax, rax
        jz .fail

        mov ecx, [child_exit_code]
        jmp exit_now
    %elif PLATFORM_MACOS
        call launch_shell
        jmp .fail
    %else
        xor edi, edi
        jmp exit_now
    %endif

.fail:
    mov ecx, 1
    jmp exit_now

launch_shell:
    %if PLATFORM_WINDOWS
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
    lea rdx, [shell_command]
    xor r8, r8
    xor r9, r9
    sub rsp, 88
    mov qword [rsp+32], 1
    mov qword [rsp+40], 0
    mov qword [rsp+48], 0
    lea rax, [launch_dir_buffer]
    mov [rsp+56], rax
    lea rax, [startup_info]
    mov [rsp+64], rax
    lea rax, [process_info]
    mov [rsp+72], rax
    call CreateProcessA
    add rsp, 88
    test rax, rax
    jz .error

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

.error:
    xor rax, rax
    ret
    %elif PLATFORM_MACOS
    lea rax, [macos_shell_path]
    mov [macos_argv], rax
    lea rax, [macos_arg_interactive]
    mov [macos_argv+8], rax
    mov qword [macos_argv+16], 0

    lea rax, [macos_env_ps1]
    mov [macos_envp], rax
    lea rax, [macos_env_prompt]
    mov [macos_envp+8], rax
    lea rax, [macos_env_term]
    mov [macos_envp+16], rax
    mov qword [macos_envp+24], 0

    mov rax, SYS_EXECVE_MACOS
    lea rdi, [macos_shell_path]
    lea rsi, [macos_argv]
    lea rdx, [macos_envp]
    syscall
    xor rax, rax
    ret
    %else
    xor rax, rax
    ret
    %endif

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

cache_launch_directory:
    %if PLATFORM_WINDOWS
        xor rcx, rcx
        lea rdx, [module_path_buffer]
        mov r8d, 1024
        sub rsp, 32
        call GetModuleFileNameA
        add rsp, 32
        test rax, rax
        jz .fallback

        lea rdi, [launch_dir_buffer]
        lea rsi, [module_path_buffer]
        call strcpy

        lea rdi, [launch_dir_buffer]
        call strlen
        lea rbx, [launch_dir_buffer]
        add rbx, rax

.find_slash:
        cmp rbx, launch_dir_buffer
        je .fallback
        dec rbx
        cmp byte [rbx], '\'
        jne .find_slash
        mov byte [rbx], 0

        lea rdi, [launch_dir_buffer]
        call strlen
        cmp rax, 4
        jl .done
        lea rbx, [launch_dir_buffer]
        add rbx, rax
        cmp byte [rbx-4], '\'
        jne .done
        mov al, [rbx-3]
        or al, 20h
        cmp al, 'e'
        jne .done
        mov al, [rbx-2]
        or al, 20h
        cmp al, 'x'
        jne .done
        mov al, [rbx-1]
        or al, 20h
        cmp al, 'e'
        jne .done
        mov byte [rbx-4], 0
        jmp .done

.fallback:
        lea rdi, [launch_dir_buffer]
        lea rsi, [module_path_buffer]
        call strcpy
.done:
    %endif
    ret

exit_now:
    %if PLATFORM_WINDOWS
        sub rsp, 32
        call ExitProcess
    %elif PLATFORM_MACOS
        mov rax, SYS_EXIT_MACOS
        syscall
    %else
        mov rax, 60
        syscall
    %endif
