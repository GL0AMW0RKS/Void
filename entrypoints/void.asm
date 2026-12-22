; Unified Void command launcher
; Usage:
;   void run <file>
;   void build <file> [options]

%include "compiler/common/strings.asm"

BITS 64
DEFAULT REL

%ifidn __OUTPUT_FORMAT__, win64
    %define PLATFORM_WINDOWS 1
%else
    %define PLATFORM_WINDOWS 0
%endif

%if PLATFORM_WINDOWS
extern ExitProcess
extern GetCommandLineA
extern GetModuleFileNameA
extern RegCreateKeyExA
extern RegQueryValueExA
extern RegSetValueExA
extern RegCloseKey
extern SendMessageTimeoutA
extern SetConsoleOutputCP
extern GetStdHandle
extern WriteFile
extern CreateProcessA
extern WaitForSingleObject
extern GetExitCodeProcess
extern CloseHandle
%endif

section .data
    HKEY_CURRENT_USER equ 0x80000001
    KEY_ALL_ACCESS equ 0xF003F
    REG_EXPAND_SZ equ 2
    ERROR_SUCCESS equ 0
    ERROR_FILE_NOT_FOUND equ 2
    HWND_BROADCAST equ 0FFFFh
    WM_SETTINGCHANGE equ 001Ah
    SMTO_ABORTIFHUNG equ 0002h

    msg_usage db "Void Command", 10
              db "       void", 10
              db "Usage: void run <file>", 10
              db "       void build <file> [options]", 10
              db "       void terminal", 10
              db "       void repl", 10, 0
    msg_error db "Void command failed", 10, 0
    ps_install_prefix db '"powershell.exe" -NoProfile -WindowStyle Hidden -Command "$t=', 39, 0
    ps_install_suffix db 39
                      db ';$p=[Environment]::GetEnvironmentVariable(', 39, 'Path', 39, ',', 39, 'User', 39, ');'
                      db 'if(-not $p){$p=', 39, 39, '};'
                      db '$a=@();if($p){$a=$p.Split(', 39, ';', 39, ') | Where-Object { $_ -ne ', 39, 39, ' }};'
                      db 'if($a -notcontains $t){[Environment]::SetEnvironmentVariable(', 39, 'Path', 39, ','
                      db '(($p.TrimEnd(', 39, ';', 39, ') + ', 39, ';', 39, ' + $t).Trim(', 39, ';', 39, ')),'
                      db 39, 'User', 39, ')}"', 0
    reg_environment_key db "Environment", 0
    reg_path_value_name db "Path", 0
    env_change_name db "Environment", 0
    subcmd_run db "run", 0
    subcmd_build db "build", 0
    subcmd_terminal db "terminal", 0
    subcmd_repl db "repl", 0
    tool_install db "void_install.exe", 0
    tool_run db "void_run.exe", 0
    tool_build db "void_build.exe", 0
    tool_terminal db "void_terminal.exe", 0
    tool_repl db "void_terminal_repl.exe", 0

section .bss
    argc resq 1
    argv resq 32
    cmdline_buffer resb 4096
    child_command_line resb 4096
    module_dir_buffer resb 1024
    child_tool_path_buffer resb 1024
    reg_path_buffer resb 4096
    reg_updated_path_buffer resb 4096
    startup_info resb 104
    process_info resb 24
    bytes_written resq 1
    child_exit_code resq 1
    reg_key_handle resq 1
    reg_value_type resd 1
    reg_value_size resd 1

section .text
    global _start

_start:
    push rbp
    mov rbp, rsp
    %if PLATFORM_WINDOWS
        call init_console_utf8
        call cache_module_directory
        call parse_windows_command_line
    %else
        jmp .usage
    %endif

    cmp qword [argc], 1
    jne .check_two_args
    call ensure_self_on_path
    xor ecx, ecx
    jmp exit_now

.check_two_args:
    cmp qword [argc], 2
    je .maybe_terminal
    cmp qword [argc], 3
    jl .usage

    lea rbx, [argv]
    mov rdi, [rbx+8]
    lea rsi, [subcmd_run]
    call str_eq_literal
    test rax, rax
    jnz .dispatch_run

    mov rdi, [rbx+8]
    lea rsi, [subcmd_build]
    call str_eq_literal
    test rax, rax
    jnz .dispatch_build
    
    mov rdi, [rbx+8]
    lea rsi, [subcmd_terminal]
    call str_eq_literal
    test rax, rax
    jnz .dispatch_terminal
    
    mov rdi, [rbx+8]
    lea rsi, [subcmd_repl]
    call str_eq_literal
    test rax, rax
    jnz .dispatch_repl

.usage:
    lea rdi, [msg_usage]
    call print_string
    jmp exit_fail

.dispatch_run:
    lea rdi, [tool_run]
    mov rsi, 2
    jmp .launch

.dispatch_build:
    lea rdi, [tool_build]
    mov rsi, 2
    jmp .launch

.dispatch_terminal:
    lea rdi, [tool_terminal]
    jmp .launch_no_args

.dispatch_repl:
    lea rdi, [tool_repl]
    jmp .launch_no_args

.dispatch_terminal_async:
    lea rdi, [tool_terminal]
    xor rsi, rsi
    call build_child_command_line
    test rax, rax
    jz .error
    call launch_child_process_async
    test rax, rax
    jz .error
    xor ecx, ecx
    jmp exit_now

.maybe_terminal:
    lea rbx, [argv]
    mov rdi, [rbx+8]
    lea rsi, [subcmd_terminal]
    call str_eq_literal
    test rax, rax
    jnz .dispatch_terminal
    mov rdi, [rbx+8]
    lea rsi, [subcmd_repl]
    call str_eq_literal
    test rax, rax
    jnz .dispatch_repl
    jmp .usage

.launch_no_args:
    xor rsi, rsi

.launch:
    call build_child_command_line
.launch_ready:
    test rax, rax
    jz .error

    call launch_child_process
    test rax, rax
    jz .error
    mov rcx, [child_exit_code]
    jmp exit_now

.error:
    lea rdi, [msg_error]
    call print_string
    jmp exit_fail

; rdi = child tool executable name
; rsi = first forwarded argument index
; returns rax = buffer pointer or 0
build_child_command_line:
    push rbx
    push r12
    push r13
    push r14
    push r15

    mov r12, rdi
    mov r13, rsi
    lea r14, [child_command_line]
    test r13, r13
    jnz .have_start_index
    mov r13, [argc]

.have_start_index:
    call build_child_tool_path
    mov r12, rax


    ; Start with quoted child executable name.
    mov byte [r14], '"'
    inc r14
    mov rdi, r14
    mov rsi, r12
    call strcpy
    mov rdi, r14
    call strlen
    add r14, rax
    mov byte [r14], '"'
    inc r14

    lea r15, [argv]
    mov rbx, r13
.arg_loop:
    cmp rbx, [argc]
    jge .done
    mov byte [r14], ' '
    inc r14
    mov byte [r14], '"'
    inc r14
    mov r12, [r15+rbx*8]
    mov rdi, r14
    mov rsi, r12
    call strcpy
    mov rdi, r14
    call strlen
    add r14, rax
    mov byte [r14], '"'
    inc r14
    inc rbx
    jmp .arg_loop

.done:
    mov byte [r14], 0
    lea rax, [child_command_line]
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

build_child_tool_path:
    push rbx
    push rdi
    push rsi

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
    mov rsi, r12
    call strcpy
    lea rax, [child_tool_path_buffer]

    pop rsi
    pop rdi
    pop rbx
    ret

launch_child_process:
    ; rcx? no, uses Windows API calling convention manually
    ; child_command_line already prepared
    lea rdi, [startup_info]
    xor rsi, rsi
    mov rdx, 104
    call memset
    lea rdi, [process_info]
    xor rsi, rsi
    mov rdx, 24
    call memset
    mov dword [startup_info], 104

    xor rcx, rcx                    ; lpApplicationName = NULL
    lea rdx, [child_command_line]   ; lpCommandLine
    xor r8, r8                      ; lpProcessAttributes = NULL
    xor r9, r9                      ; lpThreadAttributes = NULL
    sub rsp, 88
    mov qword [rsp+32], 0           ; bInheritHandles
    mov qword [rsp+40], 0           ; dwCreationFlags
    mov qword [rsp+48], 0           ; lpEnvironment
    mov qword [rsp+56], 0           ; lpCurrentDirectory
    lea rax, [startup_info]
    mov [rsp+64], rax               ; lpStartupInfo
    lea rax, [process_info]
    mov [rsp+72], rax               ; lpProcessInformation
    call CreateProcessA
    add rsp, 88
    test rax, rax
    jz .fail

    ; Wait for child process to finish.
    mov rcx, [process_info]         ; hProcess
    mov rdx, 0FFFFFFFFh             ; INFINITE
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

    mov rcx, [process_info+8]       ; hThread
    sub rsp, 40
    call CloseHandle
    add rsp, 40

    mov rax, 1
    ret

.fail:
    xor rax, rax
    ret

launch_child_process_async:
    push rbx
    lea rdi, [startup_info]
    xor rsi, rsi
    mov rdx, 104
    call memset
    lea rdi, [process_info]
    xor rsi, rsi
    mov rdx, 24
    call memset
    mov dword [startup_info], 104

    xor rcx, rcx
    lea rdx, [child_command_line]
    xor r8, r8
    xor r9, r9
    sub rsp, 80
    mov qword [rsp+32], 0
    mov qword [rsp+40], 0
    mov qword [rsp+48], 0
    mov qword [rsp+56], 0
    lea rax, [startup_info]
    mov [rsp+64], rax
    lea rax, [process_info]
    mov [rsp+72], rax
    call CreateProcessA
    add rsp, 80
    test rax, rax
    jz .fail

    mov rcx, [process_info]
    sub rsp, 40
    call CloseHandle
    add rsp, 40

    mov rcx, [process_info+8]
    sub rsp, 40
    call CloseHandle
    add rsp, 40

    mov rax, 1
    pop rbx
    ret

.fail:
    xor rax, rax
    pop rbx
    ret

cache_module_directory:
    %if PLATFORM_WINDOWS
        xor rcx, rcx
        lea rdx, [module_dir_buffer]
        mov r8d, 1024
        sub rsp, 40
        call GetModuleFileNameA
        add rsp, 40
        lea rdi, [module_dir_buffer]
        call strip_filename_from_path
    %endif
    ret

ensure_self_on_path:
    %if PLATFORM_WINDOWS
        push rbx
        call open_environment_key
        test rax, rax
        jz .done
        call query_user_path
        lea rdi, [reg_path_buffer]
        lea rsi, [module_dir_buffer]
        call path_list_contains
        test rax, rax
        jnz .done
        call build_updated_user_path
        call write_user_path
.done:
        pop rbx
    %endif
    ret

open_environment_key:
    mov rcx, HKEY_CURRENT_USER
    lea rdx, [reg_environment_key]
    xor r8d, r8d
    xor r9, r9
    sub rsp, 72
    mov qword [rsp+32], 0
    mov qword [rsp+40], KEY_ALL_ACCESS
    mov qword [rsp+48], 0
    lea rax, [reg_key_handle]
    mov [rsp+56], rax
    mov qword [rsp+64], 0
    call RegCreateKeyExA
    add rsp, 72
    cmp eax, ERROR_SUCCESS
    jne .fail
    mov rax, 1
    ret
.fail:
    xor rax, rax
    ret

query_user_path:
    mov dword [reg_value_type], 0
    mov dword [reg_value_size], 4096
    mov byte [reg_path_buffer], 0
    mov rcx, [reg_key_handle]
    lea rdx, [reg_path_value_name]
    xor r8, r8
    lea r9, [reg_value_type]
    sub rsp, 56
    lea rax, [reg_path_buffer]
    mov [rsp+32], rax
    lea rax, [reg_value_size]
    mov [rsp+40], rax
    call RegQueryValueExA
    add rsp, 56
    cmp eax, ERROR_SUCCESS
    je .done
    cmp eax, ERROR_FILE_NOT_FOUND
    je .empty
.empty:
    mov byte [reg_path_buffer], 0
.done:
    ret

build_updated_user_path:
    lea rdi, [reg_updated_path_buffer]
    lea rsi, [reg_path_buffer]
    call strcpy

    lea rdi, [reg_updated_path_buffer]
    call strlen
    test rax, rax
    jz .append_module_dir
    lea rdi, [reg_updated_path_buffer]
    add rdi, rax
    mov byte [rdi], ';'
    inc rdi
    mov byte [rdi], 0

.append_module_dir:
    lea rdi, [reg_updated_path_buffer]
    call strlen
    lea rdi, [reg_updated_path_buffer + rax]
    lea rsi, [module_dir_buffer]
    call strcpy
    ret

write_user_path:
    lea rdi, [reg_updated_path_buffer]
    call strlen
    inc rax
    mov rcx, [reg_key_handle]
    lea rdx, [reg_path_value_name]
    xor r8, r8
    mov r9d, REG_EXPAND_SZ
    sub rsp, 56
    lea r10, [reg_updated_path_buffer]
    mov [rsp+32], r10
    mov [rsp+40], eax
    call RegSetValueExA
    add rsp, 56
    ret

broadcast_environment_change:
    mov rcx, HWND_BROADCAST
    mov rdx, WM_SETTINGCHANGE
    xor r8, r8
    lea r9, [env_change_name]
    sub rsp, 56
    mov qword [rsp+32], SMTO_ABORTIFHUNG
    mov qword [rsp+40], 5000
    mov qword [rsp+48], 0
    call SendMessageTimeoutA
    add rsp, 56
    ret

path_list_contains:
    push rbx
    push r12
    push r13
    push r14
    push r15

    mov r12, rdi
    mov r13, rsi
    mov rdi, r13
    call strlen
    mov r14, rax
    mov r15, r12

.next_segment:
    mov al, [r15]
    cmp al, 0
    je .not_found
    cmp al, ';'
    jne .segment_start
    inc r15
    jmp .next_segment

.segment_start:
    mov rbx, r15
.segment_scan:
    mov al, [rbx]
    cmp al, 0
    je .segment_end
    cmp al, ';'
    je .segment_end
    inc rbx
    jmp .segment_scan

.segment_end:
    mov rax, rbx
    sub rax, r15
    cmp rax, r14
    jne .advance
    mov rdi, r15
    mov rsi, r13
    mov rcx, r14
.compare_loop:
    test rcx, rcx
    jz .found
    mov al, [rdi]
    mov dl, [rsi]
    cmp al, dl
    jne .advance
    inc rdi
    inc rsi
    dec rcx
    jmp .compare_loop

.advance:
    mov r15, rbx
    cmp byte [r15], 0
    je .not_found
    inc r15
    jmp .next_segment

.found:
    mov rax, 1
    jmp .done

.not_found:
    xor rax, rax

.done:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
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
    cmp rbx, 32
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

exit_fail:
    %if PLATFORM_WINDOWS
        mov ecx, 1
        jmp exit_now
    %endif

exit_now:
    %if PLATFORM_WINDOWS
        sub rsp, 32
        call ExitProcess
    %endif
