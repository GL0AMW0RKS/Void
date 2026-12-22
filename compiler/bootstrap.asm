; Void Language Bootstrap Compiler (x64 Assembly)
; This is the initial self-hosting compiler written entirely in assembly
; It can parse a minimal subset of Void and generate machine code

BITS 64
DEFAULT REL

; Platform detection
%ifidn __OUTPUT_FORMAT__, win64
    %define PLATFORM_WINDOWS 1
    %define PLATFORM_LINUX 0
    %define PLATFORM_MACOS 0
%elifidn __OUTPUT_FORMAT__, elf64
    %define PLATFORM_WINDOWS 0
    %define PLATFORM_LINUX 1
    %define PLATFORM_MACOS 0
%elifidn __OUTPUT_FORMAT__, macho64
    %define PLATFORM_WINDOWS 0
    %define PLATFORM_LINUX 0
    %define PLATFORM_MACOS 1
%else
    %error "Unsupported platform"
%endif

section .data
    ; Error messages
    err_open_file db "Error: Cannot open file", 0
    err_read_file db "Error: Cannot read file", 0
    err_parse db "Error: Parse error", 0
    
    ; Token types
    TOKEN_EOF equ 0
    TOKEN_NUMBER equ 1
    TOKEN_PLUS equ 2
    TOKEN_MINUS equ 3
    TOKEN_MUL equ 4
    TOKEN_DIV equ 5
    TOKEN_PRINT equ 6
    TOKEN_IDENT equ 7
    
    ; File buffer
    file_buffer times 65536 db 0
    file_size dq 0
    
    ; Token buffer
    token_buffer times 256 db 0
    token_type db 0
    token_number dq 0

section .bss
    ; Parser state
    input_ptr resq 1
    token_start resq 1
    
    ; Code generation
    code_buffer resb 65536
    code_ptr resq 1

section .text
    global _start

; ==================== Main Entry Point ====================
_start:
    ; Check command line arguments
    %if PLATFORM_WINDOWS
        mov rcx, [rbp+16]    ; argc
        cmp rcx, 2
        jl .no_input_file
        mov rdx, [rbp+24]    ; argv[1]
        mov rdi, rdx
    %else
        ; Linux/macOS: rdi = argc, rsi = argv
        cmp rdi, 2
        jl .no_input_file
        mov rsi, [rsi+8]     ; argv[1]
        mov rdi, rsi
    %endif
    
    ; Open input file
    call open_file
    test rax, rax
    jz .open_error
    
    ; Read file
    mov rdi, rax
    call read_file
    test rax, rax
    jz .read_error
    
    ; Parse and compile
    call parse_and_compile
    
    ; Generate output
    call generate_executable
    
    ; Exit successfully
    mov rax, 60         ; sys_exit
    xor rdi, rdi        ; exit code 0
    syscall

.no_input_file:
    ; TODO: Print usage
    mov rax, 60
    mov rdi, 1
    syscall

.open_error:
    ; TODO: Print error
    mov rax, 60
    mov rdi, 2
    syscall

.read_error:
    ; TODO: Print error
    mov rax, 60
    mov rdi, 3
    syscall

; ==================== File I/O ====================
open_file:
    ; rdi = filename
    %if PLATFORM_WINDOWS
        ; Windows: CreateFileA
        mov rcx, rdi            ; lpFileName
        mov rdx, 80000000h      ; GENERIC_READ
        xor r8, r8              ; dwShareMode
        xor r9, r9              ; lpSecurityAttributes
        mov qword [rsp+32], 3   ; OPEN_EXISTING
        mov qword [rsp+40], 80h ; FILE_ATTRIBUTE_NORMAL
        mov qword [rsp+48], 0   ; hTemplateFile
        sub rsp, 40
        call CreateFileA
        add rsp, 40
    %else
        ; Linux/macOS: open
        mov rsi, 0              ; O_RDONLY
        mov rax, 2              ; sys_open
        syscall
    %endif
    ret

read_file:
    ; rdi = file handle
    %if PLATFORM_WINDOWS
        ; Windows: ReadFile
        mov rcx, rdi            ; hFile
        lea rdx, [file_buffer]  ; lpBuffer
        mov r8, 65536           ; nNumberOfBytesToRead
        lea r9, [file_size]     ; lpNumberOfBytesRead
        mov qword [rsp+32], 0   ; lpOverlapped
        sub rsp, 40
        call ReadFile
        add rsp, 40
        test rax, rax
        jz .read_failed
    %else
        ; Linux/macOS: read
        mov rsi, file_buffer
        mov rdx, 65536
        mov rax, 0              ; sys_read
        syscall
        mov [file_size], rax
        cmp rax, 0
        jl .read_failed
    %endif
    mov rax, 1                  ; success
    ret
.read_failed:
    xor rax, rax
    ret

; ==================== Lexer ====================
next_char:
    ; Get next character from input
    mov rsi, [input_ptr]
    cmp rsi, [file_size]
    jge .eof
    mov al, [file_buffer + rsi]
    inc rsi
    mov [input_ptr], rsi
    ret
.eof:
    mov al, 0
    ret

skip_whitespace:
.loop:
    call next_char
    cmp al, ' '
    je .loop
    cmp al, 9          ; tab
    je .loop
    cmp al, 10         ; newline
    je .loop
    cmp al, 13         ; carriage return
    je .loop
    ; Put back non-whitespace char
    dec qword [input_ptr]
    ret

next_token:
    call skip_whitespace
    call next_char
    
    ; Check for EOF
    cmp al, 0
    je .token_eof
    
    ; Check for numbers
    cmp al, '0'
    jb .not_number
    cmp al, '9'
    ja .not_number
    ; Parse number
    mov rbx, 0
.parse_number:
    sub al, '0'
    imul rbx, 10
    add rbx, rax
    call next_char
    cmp al, '0'
    jb .number_done
    cmp al, '9'
    ja .number_done
    jmp .parse_number
.number_done:
    dec qword [input_ptr]  ; put back non-digit
    mov [token_number], rbx
    mov byte [token_type], TOKEN_NUMBER
    ret
    
.not_number:
    ; Check for operators
    cmp al, '+'
    je .token_plus
    cmp al, '-'
    je .token_minus
    cmp al, '*'
    je .token_mul
    cmp al, '/'
    je .token_div
    
    ; Check for print keyword
    ; For now, just recognize 'print' as a special token
    ; TODO: Implement proper identifier parsing
    
    ; Default: treat as identifier start
    mov byte [token_type], TOKEN_IDENT
    ret

.token_eof:
    mov byte [token_type], TOKEN_EOF
    ret

.token_plus:
    mov byte [token_type], TOKEN_PLUS
    ret

.token_minus:
    mov byte [token_type], TOKEN_MINUS
    ret

.token_mul:
    mov byte [token_type], TOKEN_MUL
    ret

.token_div:
    mov byte [token_type], TOKEN_DIV
    ret

; ==================== Parser ====================
parse_and_compile:
    ; Initialize parser state
    mov qword [input_ptr], 0
    mov qword [code_ptr], code_buffer
    
    ; Parse expressions
.parse_loop:
    call next_token
    cmp byte [token_type], TOKEN_EOF
    je .parse_done
    
    ; For now, just handle simple arithmetic
    call parse_expression
    jmp .parse_loop

.parse_done:
    ret

parse_expression:
    ; Parse a simple expression
    call parse_term
    
.operator_loop:
    call next_token
    cmp byte [token_type], TOKEN_PLUS
    je .do_add
    cmp byte [token_type], TOKEN_MINUS
    je .do_sub
    ; Not an operator, put token back and return
    dec qword [input_ptr]
    ret

.do_add:
    call parse_term
    ; Generate add instruction
    mov rdi, [code_ptr]
    mov word [rdi], 0x0148  ; add rax, rbx (simplified)
    add qword [code_ptr], 2
    jmp .operator_loop

.do_sub:
    call parse_term
    ; Generate sub instruction
    mov rdi, [code_ptr]
    mov word [rdi], 0x2948  ; sub rax, rbx (simplified)
    add qword [code_ptr], 2
    jmp .operator_loop

parse_term:
    call next_token
    cmp byte [token_type], TOKEN_NUMBER
    jne .not_number
    
    ; Generate mov instruction for number
    mov rdi, [code_ptr]
    mov byte [rdi], 0x48    ; mov rax, imm64 prefix
    mov byte [rdi+1], 0xB8  ; mov rax, ...
    mov rax, [token_number]
    mov [rdi+2], rax
    add qword [code_ptr], 10
    ret

.not_number:
    ; TODO: Handle variables, function calls, etc.
    ret

; ==================== Code Generation ====================
generate_executable:
    ; For now, just write raw machine code to file
    %if PLATFORM_WINDOWS
        ; Windows: Create output.exe
        mov rcx, output_filename
        mov rdx, 40000000h      ; GENERIC_WRITE
        xor r8, r8
        xor r9, r9
        mov qword [rsp+32], 2   ; CREATE_ALWAYS
        mov qword [rsp+40], 80h
        mov qword [rsp+48], 0
        sub rsp, 40
        call CreateFileA
        add rsp, 40
        
        mov rcx, rax            ; file handle
        mov rdx, code_buffer    ; buffer
        mov r8, [code_ptr]
        sub r8, code_buffer     ; size
        lea r9, bytes_written
        mov qword [rsp+32], 0
        sub rsp, 40
        call WriteFile
        add rsp, 40
        
        mov rcx, rax
        call CloseHandle
    %else
        ; Linux/macOS: write to output
        mov rdi, output_filename
        mov rsi, 577           ; O_CREAT|O_WRONLY|O_TRUNC
        mov rdx, 755          ; permissions rwxr-xr-x
        mov rax, 2            ; sys_open
        syscall
        
        mov rdi, rax          ; file descriptor
        mov rsi, code_buffer
        mov rdx, [code_ptr]
        sub rdx, code_buffer  ; size
        mov rax, 1            ; sys_write
        syscall
        
        mov rdi, rax
        mov rax, 3            ; sys_close
        syscall
    %endif
    ret

section .data
output_filename db "output.bin", 0
bytes_written dq 0

; Windows API imports
%if PLATFORM_WINDOWS
extern CreateFileA
extern ReadFile
extern WriteFile
extern CloseHandle
%endif