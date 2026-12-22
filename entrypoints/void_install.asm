; Void PATH installer
; Registers the current executable directory into the user PATH.

%include "compiler/common/strings.asm"

BITS 64
DEFAULT REL

extern GetModuleFileNameA
extern RegCreateKeyExA
extern RegQueryValueExA
extern RegSetValueExA
extern RegCloseKey
extern SendMessageTimeoutA

section .data
    HKEY_CURRENT_USER equ 0x80000001
    KEY_ALL_ACCESS equ 0xF003F
    REG_EXPAND_SZ equ 2
    ERROR_SUCCESS equ 0
    ERROR_FILE_NOT_FOUND equ 2
    HWND_BROADCAST equ 0FFFFh
    WM_SETTINGCHANGE equ 001Ah
    SMTO_ABORTIFHUNG equ 0002h

    reg_environment_key db "Environment", 0
    reg_path_value_name db "Path", 0
    env_change_name db "Environment", 0

section .bss
    module_dir_buffer resb 1024
    reg_path_buffer resb 4096
    reg_updated_path_buffer resb 4096
    reg_key_handle resq 1
    reg_value_type resd 1
    reg_value_size resd 1

section .text
    global _start

_start:
    push rbx
    push rsi
    push rdi
    push r12
    push r13
    push r14
    push r15

    call cache_module_directory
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
    xor eax, eax
    pop r15
    pop r14
    pop r13
    pop r12
    pop rdi
    pop rsi
    pop rbx
    ret

cache_module_directory:
    xor rcx, rcx
    lea rdx, [module_dir_buffer]
    mov r8d, 1024
    sub rsp, 40
    call GetModuleFileNameA
    add rsp, 40
    lea rdi, [module_dir_buffer]
    call strip_filename_from_path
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
