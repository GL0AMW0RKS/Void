; Project source loader for Void entrypoints

%ifndef __PROJECT_LOADER_ASM__
%define __PROJECT_LOADER_ASM__

section .data
    project_loader_mod_enter db "__mod_enter",10
    project_loader_mod_exit db "__mod_exit",10

section .bss
    project_loader_temp_buffer resb 262145
    project_loader_used resq 1
    project_loader_seen_paths resb 64 * 512
    project_loader_seen_count resq 1
    project_loader_norm_buffer resb 512
    project_loader_output_base resq 1
    project_loader_output_ptr resq 1
    project_loader_output_end resq 1
    project_loader_dir_buffer resb 512
    project_loader_path_buffer resb 512

section .text

load_project_source:
    ; rdi = root source file path
    ; rsi = destination buffer
    ; rdx = destination buffer size
    ; returns rax = loaded size, or 0 on error
    push rbx
    push r12

    test rdx, rdx
    jz .error

    mov [project_loader_output_base], rsi
    mov [project_loader_output_ptr], rsi
    lea rax, [rsi+rdx-1]
    mov [project_loader_output_end], rax
    mov qword [project_loader_seen_count], 0
    mov qword [project_loader_used], 0
    mov r12, rdi

    mov rdi, r12
    call project_loader_append_file
    test rax, rax
    jz .error

    mov rbx, [project_loader_output_ptr]
    mov byte [rbx], 0
    mov rax, rbx
    sub rax, [project_loader_output_base]
    pop r12
    pop rbx
    ret

.error:
    xor rax, rax
    pop r12
    pop rbx
    ret

project_loader_append_file:
    ; rdi = source file path
    ; returns rax = 1 on success, 0 on error
    push rbx
    push r12
    push r13
    push r14
    push r15

    mov r12, rdi
    mov rcx,512
    xor eax,eax
    repne scasb
    jne .error
    mov rdi,r12
    call project_loader_mark_seen
    test rax,rax
    jz .already_loaded
    js .error
    ; Keep parent paths and input bytes stable across recursive imports.
    mov rax,[project_loader_seen_count]
    dec rax
    shl rax,9
    lea r12,[project_loader_seen_paths]
    add r12,rax
    lea rbx,[project_loader_temp_buffer]
    add rbx,[project_loader_used]
    mov rdi,r12
    mov rsi,rbx
    mov edx,262145
    sub rdx,[project_loader_used]
    call read_entire_file
    test rax,rax
    jz .error
    add [project_loader_used],rax
    cmp qword [project_loader_used],262144
    ja .error
    lea r14,[rbx+rax]
    mov rdi,r12
    call project_loader_extract_dir

.line_loop:
    cmp rbx, r14
    jge .finish
    mov r15, rbx

.line_end:
    cmp rbx, r14
    jge .scan_newline
    mov al, [rbx]
    cmp al, 10
    je .scan_newline
    cmp al, 13
    je .scan_newline
    inc rbx
    jmp .line_end

.scan_newline:
    mov r13, rbx
    cmp rbx, r14
    jge .process_line
    mov al, [rbx]
    cmp al, 13
    jne .check_lf
    inc rbx
.check_lf:
    cmp rbx, r14
    jge .process_line
    mov al, [rbx]
    cmp al, 10
    jne .process_line
    inc rbx

.process_line:
    mov rdi, r15
    mov rsi, r13
    call project_loader_parse_import_line
    test rax, rax
    jz .copy_line

    lea rdi, [project_loader_path_buffer]
    call project_loader_is_seen
    test rax, rax
    jnz .skip_dup_import

    lea rdi, [project_loader_mod_enter]
    lea rsi, [project_loader_mod_enter+12]
    call project_loader_write_slice
    test rax, rax
    jz .error
    lea rdi, [project_loader_path_buffer]
    call project_loader_append_file
    test rax, rax
    jz .error
    lea rdi, [project_loader_mod_exit]
    lea rsi, [project_loader_mod_exit+11]
    call project_loader_write_slice
    test rax, rax
    jz .error
.skip_dup_import:
    mov rdi,r12
    call project_loader_extract_dir
    mov byte [r15],10
    mov rdi,r15
    lea rsi,[r15+1]
    jmp .append

.copy_line:
    mov rdi, r15
    mov rsi, rbx
.append:
    call project_loader_write_slice
    test rax, rax
    jz .error
    jmp .line_loop

.finish:
    mov rax, 1
    jmp .done

.already_loaded:
    mov rax, 1
    jmp .done

.error:
    xor rax, rax

.done:
    pop r15
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

project_loader_normalize_path:
    ; rdi = input path -> writes normalized path (slashes -> '/', strips leading './') into project_loader_norm_buffer
    ; returns rax = project_loader_norm_buffer
    push rbx
    push r12
    mov r12, rdi
.strip_dot:
    cmp byte [r12], '.'
    jne .copy
    mov al, [r12+1]
    cmp al, '/'
    je .adv_dot
    cmp al, 92
    jne .copy
.adv_dot:
    add r12, 2
    jmp .strip_dot
.copy:
    lea rbx, [project_loader_norm_buffer]
    lea rdx, [project_loader_norm_buffer + 511]
.loop:
    mov al, [r12]
    test al, al
    jz .end
    cmp al, 92
    jne .not_bs
    mov al, '/'
.not_bs:
    cmp rbx, rdx
    jae .end
    mov [rbx], al
    inc rbx
    inc r12
    jmp .loop
.end:
    mov byte [rbx], 0
    lea rax, [project_loader_norm_buffer]
    pop r12
    pop rbx
    ret

project_loader_is_seen:
    ; rdi = path
    ; returns rax = 1 if already seen, 0 otherwise
    push rbx
    push r12
    call project_loader_normalize_path
    mov r12, rax
    xor rbx, rbx
    mov rcx, [project_loader_seen_count]
.chk:
    cmp rbx, rcx
    jge .no
    lea rax, [project_loader_seen_paths]
    mov rdx, rbx
    imul rdx, 512
    add rax, rdx
    mov rdi, r12
    mov rsi, rax
    call strcmp
    test rax, rax
    jz .yes
    inc rbx
    jmp .chk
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

project_loader_mark_seen:
    ; rdi = path
    ; returns rax = 1 if newly marked, 0 if already seen, -1 if full
    push rbx
    push r12

    call project_loader_normalize_path
    mov r12, rax
    xor rbx, rbx
    mov rcx, [project_loader_seen_count]

.check_loop:
    cmp rbx, rcx
    jge .store_new
    lea rax, [project_loader_seen_paths]
    mov rdx, rbx
    imul rdx, 512
    add rax, rdx
    mov rdi, r12
    mov rsi, rax
    call strcmp
    test rax, rax
    jz .already_seen
    inc rbx
    jmp .check_loop

.store_new:
    mov rax,-1
    cmp rcx, 64
    jge .done
    lea rax, [project_loader_seen_paths]
    mov rdx, rcx
    imul rdx, 512
    add rax, rdx
    mov rdi, rax
    mov rsi, r12
    call strcpy
    inc qword [project_loader_seen_count]
    mov rax, 1
    jmp .done

.already_seen:
    xor rax, rax

.done:
    pop r12
    pop rbx
    ret

project_loader_extract_dir:
    ; rdi = full path
    push rbx
    push r12
    push r13

    mov r12, rdi
    lea r13, [project_loader_dir_buffer]
    lea rbx, [project_loader_dir_buffer]

.copy_loop:
    mov al, [r12]
    mov [rbx], al
    test al, al
    jz .terminate
    cmp al, '\'
    je .remember_sep
    cmp al, '/'
    je .remember_sep
    inc r12
    inc rbx
    jmp .copy_loop

.remember_sep:
    inc r12
    inc rbx
    mov byte [rbx], 0
    jmp .copy_loop

.terminate:
    cmp rbx, r13
    je .empty

.rewind:
    cmp rbx, r13
    je .empty
    dec rbx
    mov al, [rbx]
    cmp al, '\'
    je .keep_sep
    cmp al, '/'
    je .keep_sep
    mov byte [rbx], 0
    jmp .rewind

.keep_sep:
    inc rbx
    mov byte [rbx], 0
    jmp .done

.empty:
    mov byte [r13], 0

.done:
    pop r13
    pop r12
    pop rbx
    ret

project_loader_parse_import_line:
    ; rdi = line start, rsi = line end (exclusive)
    ; returns rax = 1 if import line parsed into project_loader_path_buffer
    push rbx
    push r12
    push r13
    push r14

    mov r12, rdi
    mov r13, rsi

.skip_ws:
    cmp r12, r13
    jge .not_import
    mov al, [r12]
    cmp al, ' '
    je .consume_ws
    cmp al, 9
    je .consume_ws
    jmp .check_keyword

.consume_ws:
    inc r12
    jmp .skip_ws

.check_keyword:
    mov rbx, r12
    cmp rbx, r13
    jge .not_import
    mov al, [rbx]
    cmp al, 'i'
    jne .not_import
    inc rbx
    cmp rbx, r13
    jge .not_import
    mov al, [rbx]
    cmp al, 'm'
    jne .not_import
    inc rbx
    cmp rbx, r13
    jge .not_import
    mov al, [rbx]
    cmp al, 'p'
    jne .not_import
    inc rbx
    cmp rbx, r13
    jge .not_import
    mov al, [rbx]
    cmp al, 'o'
    jne .not_import
    inc rbx
    cmp rbx, r13
    jge .not_import
    mov al, [rbx]
    cmp al, 'r'
    jne .not_import
    inc rbx
    cmp rbx, r13
    jge .not_import
    mov al, [rbx]
    cmp al, 't'
    jne .not_import
    inc rbx

    cmp rbx, r13
    jge .not_import
    mov al, [rbx]
    cmp al, ' '
    je .after_keyword
    cmp al, 9
    je .after_keyword
    cmp al, '"'
    je .quoted_path
    jmp .not_import

.after_keyword:
    inc rbx
.skip_after_keyword:
    cmp rbx, r13
    jge .not_import
    mov al, [rbx]
    cmp al, ' '
    je .after_keyword
    cmp al, 9
    je .after_keyword
    cmp al, '"'
    je .quoted_path
    lea rax,[rbx+4]
    cmp rax,r13
    jae .not_import
    cmp dword [rbx],'std.'
    jne .not_import
    add rbx,4
    lea rdi,[project_loader_path_buffer]
    mov rax,'stdlib/s'
    stosq
    mov eax,'td/'
    stosd
    dec rdi
    mov r14,rdi
.std_name:
    cmp rbx,r13
    jae .std_end
    mov al,[rbx]
    cmp al,'_'
    je .std_put
    cmp al,'0'
    jb .std_end
    cmp al,'9'
    jbe .std_put
    mov dl,al
    or dl,32
    cmp dl,'a'
    jb .not_import
    cmp dl,'z'
    ja .not_import
.std_put:
    lea rdx,[project_loader_path_buffer+506]
    cmp rdi,rdx
    jae .not_import
    stosb
    inc rbx
    jmp .std_name
.std_end:
    cmp r14,rdi
    je .not_import
.std_tail:
    cmp rbx,r13
    je .std_ok
    mov al,[rbx]
    inc rbx
    cmp al,' '
    je .std_tail
    cmp al,9
    je .std_tail
    cmp al,'/'
    jne .not_import
    cmp rbx,r13
    je .not_import
    cmp byte [rbx],'/'
    jne .not_import
.std_ok:
    ; PE and hosted Unix have different worker/socket ABIs (std.thread, std.net).
    lea rax,[r14+6]
    cmp rdi,rax
    jne .std_check_net
    cmp dword [r14],'thre'
    jne .std_suffix
    cmp word [r14+4],'ad'
    je .std_platform
    jmp .std_suffix
.std_check_net:
    lea rax,[r14+3]
    cmp rdi,rax
    jne .std_suffix
    cmp word [r14],'ne'
    jne .std_suffix
    cmp byte [r14+2],'t'
    jne .std_suffix
.std_platform:
%ifdef VOID_UNIX_HOST
    cmp qword [explicit_target],0
    je .std_windows
    cmp qword [explicit_target],-1
    jne .std_suffix
    push rdi
    mov rdi,[output_filename]
    call strlen
    pop rdi
    cmp rax,4
    jb .std_windows
    mov rcx,[output_filename]
    cmp dword [rcx+rax-4],'.exe'
    jne .std_suffix
%endif
.std_windows:
    mov eax,'_win'
    stosd
.std_suffix:
    mov eax,'.voi'
    stosd
    mov ax,'d'
    stosw
    mov eax,1
    jmp .done

.quoted_path:
    inc rbx
    mov r14, rbx

.find_quote:
    cmp rbx, r13
    jge .not_import
    mov al, [rbx]
    cmp al, '"'
    je .build_path
    inc rbx
    jmp .find_quote

.build_path:
    mov rdi, r14
    mov rsi, rbx
    call project_loader_build_path
    test rax, rax
    jz .not_import
    mov rax, 1
    jmp .done

.not_import:
    xor rax, rax

.done:
    pop r14
    pop r13
    pop r12
    pop rbx
    ret

project_loader_build_path:
    ; rdi = import path start, rsi = import path end (exclusive)
    ; returns rax = 1 on success, 0 on failure
    push rbx
    push r12
    push r13

    mov r12, rdi
    mov r13, rsi
    lea rbx, [project_loader_path_buffer]

    cmp r12, r13
    jge .error

    mov al, [r12]
    cmp al, '\'
    je .copy_absolute
    cmp al, '/'
    je .copy_absolute
    cmp r12, r13
    jge .relative
    mov dl, [r12+1]
    cmp dl, ':'
    je .copy_absolute

.relative:
    lea rdx, [project_loader_dir_buffer]
.copy_base:
    mov al, [rdx]
    mov [rbx], al
    test al, al
    jz .prepare_import
    inc rdx
    inc rbx
    jmp .copy_base

.prepare_import:
    lea rax, [project_loader_path_buffer]
    cmp rbx, rax
    je .copy_import
    dec rbx
    cmp byte [rbx], '\'
    je .restore_ptr
    cmp byte [rbx], '/'
    je .restore_ptr
    inc rbx
    mov byte [rbx], '/'
    inc rbx
    jmp .copy_import

.restore_ptr:
    inc rbx
    jmp .copy_import

.copy_absolute:
    lea rbx, [project_loader_path_buffer]

.copy_import:
    cmp r12, r13
    jge .finish
    mov al, [r12]
    cmp al, 92
    jne .store_char
    mov al, '/'
.store_char:
    mov [rbx], al
    inc rbx
    inc r12
    lea rax, [project_loader_path_buffer + 511]
    cmp rbx, rax
    jl .copy_import
    jmp .error

.finish:
    mov byte [rbx], 0
    mov rax, 1
    jmp .done

.error:
    xor rax, rax

.done:
    pop r13
    pop r12
    pop rbx
    ret

project_loader_write_slice:
    ; rdi = start, rsi = end (exclusive)
    ; returns rax = 1 on success, 0 on overflow
    push rbx
    push r12
    push r13

    mov r12, rdi
    mov r13, rsi

.copy_loop:
    cmp r12, r13
    jge .ok
    mov rbx, [project_loader_output_ptr]
    cmp rbx, [project_loader_output_end]
    jge .overflow
    mov al, [r12]
    mov [rbx], al
    inc r12
    inc rbx
    mov [project_loader_output_ptr], rbx
    jmp .copy_loop

.ok:
    mov rax, 1
    jmp .done

.overflow:
    xor rax, rax

.done:
    pop r13
    pop r12
    pop rbx
    ret

%endif
