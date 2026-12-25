; Void Language Compiler Main Program (x64 Assembly)
; Self-hosting compiler written entirely in assembly

%include "compiler/common/memory.asm"
%include "compiler/common/strings.asm"
%include "compiler/common/fileio.asm"
%include "compiler/common/project_loader.asm"

BITS 64
DEFAULT REL

extern parse, allow_infer
extern generate_code
extern generate_pe
extern unix_target
extern get_parse_error_message

%if PLATFORM_WINDOWS
extern ExitProcess
%endif

section .data
    ; Messages
    msg_usage db "Void Compiler v0.1", 10
              db "Usage: voidc [--allow-infer] [--target=win|linux|mac] <input-file|project-dir> [output]", 10, 0
    msg_compiling db "Compiling...", 10, 0
    msg_done db "Done!", 10, 0
    msg_error db "Error!", 10, 0
    msg_resolve_error db "Unable to resolve input file or project main", 10, 0
    msg_debug db "Debug: Starting compiler...", 10, 0
    msg_after_parse db "Debug: Parse OK", 10, 0
    msg_after_codegen db "Debug: Codegen OK", 10, 0
    msg_after_pe db "Debug: output OK", 10, 0
    
    flag_infer db "--allow-infer",0
    flag_win db "--target=win",0
    flag_linux db "--target=linux",0
    flag_mac db "--target=mac",0
    name_win db "output.exe",0
    name_linux db "output.elf",0
    name_mac db "output.macho",0
    ; Default output filename
%ifdef VOID_DARWIN
    default_output db "output.macho",0
%elifdef VOID_UNIX_HOST
    default_output db "output.elf",0
%else
    default_output db "output.exe",0
%endif
    test_output db "test_output.exe", 0
    default_project_main_a db "main.a", 0
    default_project_main_void db "main.void", 0

section .bss
    ; Command line arguments
    explicit_target resq 1
    argc resq 1
    argv resq 8
    cmdline_buffer resb 2048
    
    ; File buffers
    input_filename resq 1
    output_filename resq 1
    resolved_input_buffer resb 512
    
    ; Source buffer
    source_data resb 262144
    source_len resq 1
    
    ; Generated code
    generated_code resb 65536
    generated_code_ptr resq 1
    code_size resq 1
    
    ; PE executable
    pe_buffer resb 131072  ; 128KB for PE
    pe_buffer_ptr resq 1
    pe_size resq 1

section .text
    global _start

; ==================== Main Entry Point ====================
_start:
    ; Set up stack frame (optional)
    push rbp
    mov rbp, rsp
    
    ; Read real command line arguments.
    %if PLATFORM_WINDOWS
        call parse_windows_command_line
    %else
        mov [argc], rdi
        cmp rdi,5
        ja .show_usage
        mov rcx,rdi
        lea rdi,[argv]
        rep movsq
    %endif
    
    ; Target flags work on both hosts. Preserve legacy suffix selection
    ; when omitted. With a flag, .o selects the matching object writer.
    cmp qword [argc],2
    jb .show_usage
    cmp qword [argc],5
    ja .show_usage
    lea rbx,[argv]
    mov rdi,[rbx+8]
    lea rsi,[flag_infer]
    call strcmp
    test eax,eax
    jnz .infer_done
    mov byte [allow_infer],1
    add rbx,8
    dec qword [argc]
    cmp qword [argc],2
    jb .show_usage
.infer_done:
    lea r12,[default_output]
    mov qword [explicit_target],-1
    mov rdi,[rbx+8]
    cmp word [rdi],'--'
    jne .positional
    lea rsi,[flag_win]
    call strcmp
    test eax,eax
    jnz .try_linux
    mov qword [explicit_target],0
    lea r12,[name_win]
    jmp .flag
.try_linux:
    mov rdi,[rbx+8]
    lea rsi,[flag_linux]
    call strcmp
    test eax,eax
    jnz .try_mac
    mov qword [explicit_target],3
    lea r12,[name_linux]
    jmp .flag
.try_mac:
    mov rdi,[rbx+8]
    lea rsi,[flag_mac]
    call strcmp
    test eax,eax
    jnz .show_usage
    mov qword [explicit_target],4
    lea r12,[name_mac]
.flag:
    add rbx,8
    dec qword [argc]
.positional:
    cmp qword [argc],2
    jb .show_usage
    cmp qword [argc],3
    ja .show_usage
    mov rax,[rbx+8]
    mov [input_filename],rax
    cmove r12,[rbx+16]
    mov [output_filename],r12

.resolve_input:
    mov rdi, [input_filename]
    call resolve_input_path
    test rax, rax
    jz .resolve_error
    mov [input_filename], rax

.read_input:
    ; Print compiling message
    lea rdi, [msg_compiling]
    call print_string
    
    ; Read input file
    mov rdi, [input_filename]
    lea rsi, [source_data]
    mov rdx, 262144
    call load_project_source
    test rax, rax
    jz .read_error
    mov [source_len], rax
    
    ; Parse source code
    lea rdi, [source_data]
    mov rsi, [source_len]
    call parse
    test rax, rax
    jz .parse_error
    mov [generated_code_ptr], rax
    lea rdi, [msg_after_parse]
    call print_string
    
    ; Select a Unix artifact by its explicit compound suffix; PE remains default.
    mov rdi,[output_filename]
    call strlen
    mov rbx,[output_filename]
    add rbx,rax
    mov rcx,[explicit_target]
    cmp rcx,-1
    je .suffix
    cmp rax,2
    jb .selected
    cmp word [rbx-2],'.o'
    jne .selected
    test ecx,ecx
    jz .show_usage
    sub ecx,2
.selected:
    mov [unix_target],rcx
    jmp .target_ready
.suffix:
    mov qword [unix_target],0
    cmp rax,4
    jb .target_ready
%ifdef VOID_UNIX_HOST
    cmp dword [rbx-4],'.vir'
    jne .not_ir
    mov qword [unix_target],5
    jmp .target_ready
.not_ir:
%endif
    cmp dword [rbx-4],'.elf'
    je .elf_exec
    cmp rax,6
    jb .target_ready
    cmp dword [rbx-6],'.elf'
    jne .check_mach
    cmp word [rbx-2],'.o'
    jne .check_mach
    mov qword [unix_target],1
    jmp .target_ready
.elf_exec:
    mov qword [unix_target],3
    jmp .target_ready
.check_mach:
    cmp dword [rbx-6],'.mac'
    jne .mach_obj
    cmp word [rbx-2],'ho'
    jne .mach_obj
    mov qword [unix_target],4
    jmp .target_ready
.mach_obj:
    cmp rax,8
    jb .target_ready
    cmp dword [rbx-8],'.mac'
    jne .target_ready
    cmp dword [rbx-4],'ho.o'
    jne .target_ready
    mov qword [unix_target],2
.target_ready:
%ifdef VOID_FUSED_HOST
    cmp qword [fused_mode],0
    je .ordinary_target
    mov qword [unix_target],5
.ordinary_target:
%endif
    ; Generate executable payload from the checked program.
    mov rdi, [generated_code_ptr]
    call generate_code
    mov [generated_code_ptr], rax
    mov [code_size], rdx
    test rax, rax
    jz .parse_error
%ifdef VOID_FUSED_HOST
    cmp qword [fused_mode],0
    je .ordinary_codegen
    mov rdi,rax
    mov rsi,rdx
    mov rdx,[fused_mode]
    and rsp,-16
    call lower_from_memory
    mov edi,eax
    mov eax,UX_EXIT
    syscall
.ordinary_codegen:
%endif
    lea rdi, [msg_after_codegen]
    call print_string
    
.generate_pe:
    ; Generate PE executable
    mov rdi, [generated_code_ptr]
    mov rsi, [code_size]
    cmp qword [unix_target],0
    jne .unix_image
    call generate_pe
    jmp .store_image
.unix_image:
    mov rax,rdi
    mov rdx,rsi
.store_image:
    mov [pe_buffer_ptr], rax
    mov [pe_size], rdx
    lea rdi, [msg_after_pe]
    call print_string
    
    ; Write output file
    mov rdi, [output_filename]
    call file_open_write
    test rax, rax
    jz .write_error
    mov rbx, rax            ; file handle
    
    mov rdi, rbx
    mov rsi, [pe_buffer_ptr]
    mov rdx, [pe_size]
    call file_write
    test rax, rax
    jz .write_error
    
    mov rdi, rbx
    call file_close
    
    ; Print success message
    lea rdi, [msg_done]
    call print_string
    
    ; Exit
    %ifdef VOID_UNIX_HOST
        ; Mark only executable targets executable. Object files keep ordinary permissions.
        cmp qword [unix_target],3
        jb .mode_done
        cmp qword [unix_target],4
        ja .mode_done
        mov rdi,[output_filename]
        mov esi,0o755
        mov eax,UX_CHMOD
        syscall
        UX_ERRNO
        test rax,rax
        js .write_error
.mode_done:
    %endif
    %if PLATFORM_WINDOWS
        and rsp, -16
        sub rsp, 32
        xor ecx, ecx        ; exit code 0
        call ExitProcess
    %else
        mov eax, UX_EXIT
        xor rdi, rdi
        syscall
    %endif

.show_usage:
    lea rdi, [msg_usage]
    call print_string
    %if PLATFORM_WINDOWS
        and rsp, -16
        sub rsp, 32
        mov ecx, 1          ; exit code 1
        call ExitProcess
    %else
        mov eax, UX_EXIT
        mov rdi, 1
        syscall
    %endif

.read_error:
    lea rdi, [msg_error]
    call print_string
    call get_parse_error_message
    mov rdi, rax
    call print_string
    %if PLATFORM_WINDOWS
        and rsp, -16
        sub rsp, 32
        mov ecx, 2          ; exit code 2
        call ExitProcess
    %else
        mov eax, UX_EXIT
        mov rdi, 2
        syscall
    %endif

.resolve_error:
    lea rdi, [msg_resolve_error]
    call print_string
    %if PLATFORM_WINDOWS
        and rsp, -16
        sub rsp, 32
        mov ecx, 5
        call ExitProcess
    %else
        mov eax, UX_EXIT
        mov rdi, 5
        syscall
    %endif

.parse_error:
    lea rdi, [msg_error]
    call print_string
    call get_parse_error_message
    mov rdi, rax
    call print_string
    %if PLATFORM_WINDOWS
        and rsp, -16
        sub rsp, 32
        mov ecx, 3          ; exit code 3
        call ExitProcess
    %else
        mov eax, UX_EXIT
        mov rdi, 3
        syscall
    %endif

.write_error:
    lea rdi, [msg_error]
    call print_string
    call get_parse_error_message
    mov rdi, rax
    call print_string
    %if PLATFORM_WINDOWS
        and rsp, -16
        sub rsp, 32
        mov ecx, 4          ; exit code 4
        call ExitProcess
    %else
        mov eax, UX_EXIT
        mov rdi, 4
        syscall
    %endif

; ==================== Helper Functions ====================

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
%if PLATFORM_WINDOWS
    mov byte [rbx], '\'
%else
    mov byte [rbx], '/'
%endif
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

; Print string to stdout
; rdi = null-terminated string
print_string:
    push rdi                ; save string pointer
    call strlen
    mov r8, rax             ; length in r8 (for Windows) / rdx (for Linux)
    pop rdx                 ; string pointer to rdx (for Windows) / rsi (for Linux)
    
    %if PLATFORM_WINDOWS
        ; Windows: WriteFile to stdout
        push rbp
        mov rbp,rsp
        and rsp,-16
        sub rsp,64
        mov [rsp+40],rdx
        mov [rsp+48],r8
        mov rcx,-11
        call GetStdHandle
        mov rcx,rax
        mov rdx,[rsp+40]
        mov r8,[rsp+48]
        lea r9,[bytes_written]
        mov qword [rsp+32],0
        call WriteFile
        leave
    %else
        ; Linux/macOS: write to stdout
        mov eax, UX_WRITE   ; sys_write
        mov rsi, rdx        ; string pointer (in rdx)
        mov rdi, 1          ; stdout
%ifdef VOID_FUSED_HOST
        cmp qword [fused_mode],0
        je .stdout
        mov edi,2
.stdout:
%endif
        mov rdx, r8         ; length
        syscall
    %endif
    ret

%if PLATFORM_WINDOWS
parse_windows_command_line:
    push rbx
    push rsi
    push rdi
    push rbp
    mov rbp, rsp
    and rsp, -16
    sub rsp, 32
    call GetCommandLineA
    leave
    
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
    cmp rbx, 8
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

%endif
section .data
bytes_written dq 0

; Windows API imports
%if PLATFORM_WINDOWS
extern GetCommandLineA
extern GetStdHandle
extern WriteFile
%endif
