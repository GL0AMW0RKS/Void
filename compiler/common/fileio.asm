; File I/O utilities for Void compiler

%ifndef __FILEIO_ASM__
%define __FILEIO_ASM__

BITS 64
DEFAULT REL

section .data
    ; Platform detection (a wrapper may force the Windows path in a flat image)
    %ifndef PLATFORM_WINDOWS
        %ifidn __OUTPUT_FORMAT__, win64
            %define PLATFORM_WINDOWS 1
        %else
            %define PLATFORM_WINDOWS 0
        %endif
    %endif

%ifdef VOID_DARWIN
    %define UX_READ  0x2000003
    %define UX_WRITE 0x2000004
    %define UX_OPEN  0x2000005
    %define UX_CLOSE 0x2000006
    %define UX_EXIT  0x2000001
    %define UX_CHMOD 0x200000f
    %define UX_FSTAT 0x2000153
    %define UX_CREATE_FLAGS 0x601
    %define UX_STAT_SIZE 96
%else
    %define UX_READ 0
    %define UX_WRITE 1
    %define UX_OPEN 2
    %define UX_CLOSE 3
    %define UX_EXIT 60
    %define UX_CHMOD 90
    %define UX_FSTAT 5
    %define UX_CREATE_FLAGS 577
    %define UX_STAT_SIZE 48
%endif
%macro UX_ERRNO 0
%ifdef VOID_DARWIN
    jnc %%ok
    neg rax
%%ok:
%endif
%endmacro

section .text

; Open file for reading
; rdi = filename (null-terminated)
; returns: rax = file handle (or 0 on error)
file_open_read:
    %if PLATFORM_WINDOWS
        ; Windows: CreateFileA for reading (16-byte aligned for Win64 ABI)
        push rbp
        mov rbp, rsp
        and rsp, -16
        sub rsp, 64
        mov rcx, rdi            ; lpFileName
        mov rdx, 80000000h      ; GENERIC_READ
        mov r8d, 1              ; dwShareMode = FILE_SHARE_READ
        xor r9, r9              ; lpSecurityAttributes = NULL
        mov qword [rsp+32], 3   ; OPEN_EXISTING
        mov qword [rsp+40], 80h ; FILE_ATTRIBUTE_NORMAL
        mov qword [rsp+48], 0   ; hTemplateFile = NULL
        call CreateFileA
        leave
        cmp rax, -1             ; INVALID_HANDLE_VALUE
        je .error
        ret
    %else
        ; Linux/macOS: open with O_RDONLY
        mov rsi, 0              ; O_RDONLY
        mov eax, UX_OPEN              ; sys_open
        syscall
        UX_ERRNO
        cmp rax, 0
        jl .error
        ret
    %endif
.error:
    xor rax, rax
    ret

; Open file for writing
; rdi = filename (null-terminated)
; returns: rax = file handle (or 0 on error)
file_open_write:
    %if PLATFORM_WINDOWS
        ; Windows: CreateFileA for writing (16-byte aligned for Win64 ABI)
        push rbp
        mov rbp, rsp
        and rsp, -16
        sub rsp, 64
        mov rcx, rdi            ; lpFileName
        mov rdx, 40000000h      ; GENERIC_WRITE
        xor r8, r8              ; dwShareMode = 0
        xor r9, r9              ; lpSecurityAttributes = NULL
        mov qword [rsp+32], 2   ; CREATE_ALWAYS
        mov qword [rsp+40], 80h ; FILE_ATTRIBUTE_NORMAL
        mov qword [rsp+48], 0   ; hTemplateFile = NULL
        call CreateFileA
        leave
        cmp rax, -1
        je .error
        ret
    %else
        ; Linux/macOS: open with O_WRONLY|O_CREAT|O_TRUNC
        mov rsi, UX_CREATE_FLAGS            ; O_WRONLY|O_CREAT|O_TRUNC
        mov rdx, 0o644            ; rw-r--r-- permissions
        mov eax, UX_OPEN              ; sys_open
        syscall
        UX_ERRNO
        cmp rax, 0
        jl .error
        ret
    %endif
.error:
    xor rax, rax
    ret

; Read from file
; rdi = file handle
; rsi = buffer
; rdx = bytes to read
; returns: rax = bytes read (or 0 on error)
file_read:
    %if PLATFORM_WINDOWS
        ; Windows: ReadFile (16-byte aligned for Win64 ABI)
        push rbp
        mov rbp, rsp
        and rsp, -16
        sub rsp, 64
        mov rcx, rdi            ; hFile
        mov r8, rdx             ; nNumberOfBytesToRead
        mov rdx, rsi            ; lpBuffer
        lea r9, [rsp+40]        ; temporary storage for bytes read
        mov qword [rsp+32], 0   ; lpOverlapped = NULL
        mov dword [rsp+40], 0
        call ReadFile
        test eax, eax
        jz .read_cleanup_error
        mov eax, [rsp+40]       ; DWORD bytes read
        leave
        ret
.read_cleanup_error:
        leave
        jmp .error
    %else
        ; Linux/macOS: read
        mov eax, UX_READ              ; sys_read
        syscall
        UX_ERRNO
        cmp rax, 0
        jl .error
        ret
    %endif
.error:
    xor rax, rax
    ret

; Write to file
; rdi = file handle
; rsi = buffer
; rdx = bytes to write
; returns: rax = bytes written (or 0 on error)
file_write:
    %if PLATFORM_WINDOWS
        ; Windows: WriteFile (16-byte aligned for Win64 ABI)
        push rbp
        mov rbp, rsp
        and rsp, -16
        sub rsp, 64
        mov rcx, rdi            ; hFile
        mov r8, rdx             ; nNumberOfBytesToWrite
        mov rdx, rsi            ; lpBuffer
        lea r9, [rsp+40]        ; temporary storage
        mov qword [rsp+32], 0   ; lpOverlapped = NULL
        mov dword [rsp+40], 0
        call WriteFile
        test eax, eax
        jz .write_cleanup_error
        mov eax, [rsp+40]       ; DWORD bytes written
        leave
        ret
.write_cleanup_error:
        leave
        jmp .error
    %else
        ; Linux/macOS: write
        mov eax, UX_WRITE              ; sys_write
        syscall
        UX_ERRNO
        cmp rax, 0
        jl .error
        ret
    %endif
.error:
    xor rax, rax
    ret

; Close file
; rdi = file handle
file_close:
    %if PLATFORM_WINDOWS
        ; Windows: CloseHandle (16-byte aligned for Win64 ABI)
        push rbp
        mov rbp, rsp
        and rsp, -16
        sub rsp, 32
        mov rcx, rdi
        call CloseHandle
        leave
    %else
        ; Linux/macOS: close
        mov eax, UX_CLOSE              ; sys_close
        syscall
        UX_ERRNO
    %endif
    ret

; Get file size
; rdi = file handle
; returns: rax = file size (or 0 on error)
file_size:
    %if PLATFORM_WINDOWS
        ; Windows: GetFileSize (16-byte aligned for Win64 ABI)
        push rbp
        mov rbp, rsp
        and rsp, -16
        sub rsp, 32
        mov rcx, rdi            ; hFile
        xor rdx, rdx            ; lpFileSizeHigh = NULL
        call GetFileSize
        leave
        cmp eax, -1             ; INVALID_FILE_SIZE
        je .error
        ret
    %else
        ; Linux/macOS: fstat
        push rdi
        sub rsp, 144            ; space for stat structure
        mov rsi, rsp
        mov eax, UX_FSTAT              ; sys_fstat (Linux)
        ; Note: macOS uses different syscall number
        syscall
        UX_ERRNO
        test rax, rax
        js .stat_error
        mov rax, [rsp+UX_STAT_SIZE] ; st_size field in stat
        add rsp, 144
        pop rdi
        ret
.stat_error:
        add rsp, 144
        pop rdi
    %endif
.error:
    xor rax, rax
    ret

; Read entire file into buffer
; rdi = filename
; rsi = buffer
; rdx = buffer size
; returns: rax = bytes read (or 0 on error)
read_entire_file:
    push rbx
    push r12
    push r13
    
    mov r12, rdi                ; filename
    mov r13, rsi                ; buffer
    mov rbx, rdx                ; buffer size
    
    ; Open file
    mov rdi, r12
    call file_open_read
    test rax, rax
    jz .open_error
    mov r12, rax                ; file handle
    
    ; Read file
    mov rdi, r12
    mov rsi, r13
    mov rdx, rbx
    call file_read
    test rax, rax
    jz .read_error
    mov rbx, rax                ; bytes read
    
    ; Close file
    mov rdi, r12
    call file_close
    
    mov rax, rbx                ; return bytes read
    pop r13
    pop r12
    pop rbx
    ret

.open_error:
.read_error:
    xor rax, rax
    pop r13
    pop r12
    pop rbx
    ret

; Windows API imports
%if PLATFORM_WINDOWS
extern CreateFileA
extern ReadFile
extern WriteFile
extern CloseHandle
extern GetFileSize
%endif

%endif ; __FILEIO_ASM__
