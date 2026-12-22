# Void Language Cross-Platform Architecture

## Supported Platforms
- **Windows**: Windows 7, 8, 10, 11 (x64)
- **macOS**: 10.15+ (x64, ARM64 via Rosetta 2)
- **Linux**: 
  - Ubuntu 18.04+, 20.04, 22.04
  - Debian 10, 11, 12
  - CentOS 7, 8, Stream
  - Other glibc-based distributions

## Architecture Overview

### 1. Platform-Specific Layers
```
┌─────────────────────────────────────────────┐
│              Void Language Code              │
│        (Platform-independent syntax)        │
└─────────────────────────────────────────────┘
                     │
                     ▼
┌─────────────────────────────────────────────┐
│        Platform Abstraction Layer           │
│    (C++/Rust with conditional compilation)  │
└─────────────────────────────────────────────┘
                     │
                     ▼
┌─────────────┬─────────────┬─────────────┐
│  Windows    │    Linux    │   macOS     │
│  (x64 ASM)  │  (x64 ASM)  │ (x64 ASM)   │
└─────────────┴─────────────┴─────────────┘
```

### 2. Directory Structure
```
Void/
├── core/
│   ├── common/           # Platform-independent core
│   │   ├── arithmetic.asm
│   │   ├── memory.asm
│   │   └── stack.asm
│   ├── windows/          # Windows-specific
│   │   ├── syscalls.asm
│   │   ├── pe.asm        # PE executable generation
│   │   └── winapi.asm    # Windows API wrappers
│   ├── linux/           # Linux-specific
│   │   ├── syscalls.asm
│   │   ├── elf.asm       # ELF executable generation
│   │   └── libc.asm      # libc wrappers
│   └── macos/           # macOS-specific
│       ├── syscalls.asm
│       ├── macho.asm     # Mach-O executable generation
│       └── darwin.asm    # Darwin libSystem wrappers
├── compat/
│   ├── cpp/             # C++ stdlib compatibility
│   ├── python/          # Python compatibility
│   ├── javascript/      # JavaScript/V8 compatibility
│   ├── go/              # Go compatibility
│   ├── rust/            # Rust compatibility
│   └── java/            # Java/JNI compatibility
└── build/
    ├── windows/
    ├── linux/
    └── macos/
```

## Platform-Specific Details

### Windows (x64)
- **Executable format**: PE (Portable Executable)
- **Calling convention**: Microsoft x64 ABI
- **System calls**: Windows API (kernel32.dll, ntdll.dll)
- **Libraries**: DLL (Dynamic Link Libraries)
- **Threading**: Windows Threads, Fiber API
- **Memory protection**: VirtualAlloc, VirtualProtect

### Linux (x64)
- **Executable format**: ELF (Executable and Linkable Format)
- **Calling convention**: System V AMD64 ABI
- **System calls**: Linux syscall interface (int 0x80/syscall)
- **Libraries**: SO (Shared Objects)
- **Threading**: POSIX threads (pthreads)
- **Memory protection**: mmap, mprotect

### macOS (x64)
- **Executable format**: Mach-O
- **Calling convention**: System V AMD64 ABI (with modifications)
- **System calls**: Darwin/XNU kernel interface
- **Libraries**: dylib (Dynamic Libraries)
- **Threading**: POSIX threads, Grand Central Dispatch
- **Memory protection**: mmap, mach_vm_*

### Terminal Strategy
- **Windows**: `void terminal` launches a shell host with `cmd.exe` and an `Void>` prompt
- **macOS**: `void terminal` launches `/bin/zsh -i` with Void prompt environment variables
- **Linux**: keep `void terminal` as a CLI workflow, no dedicated GUI host required
- **Void REPL**: `void repl` stays language-focused and separate from the system shell host

## Cross-Platform Assembly Strategy

### 1. Conditional Assembly
Use preprocessor directives for platform-specific code:

```assembly
%ifidn __OUTPUT_FORMAT__, win64
    ; Windows-specific code
    extern LoadLibraryA
    extern GetProcAddress
%elifidn __OUTPUT_FORMAT__, elf64
    ; Linux-specific code
    extern dlopen
    extern dlsym
%elifidn __OUTPUT_FORMAT__, macho64
    ; macOS-specific code
    extern _dlopen
    extern _dlsym
%endif
```

### 2. Common Interface, Different Implementation
```assembly
; Common function signature
global void_malloc
void_malloc:
    %ifidn __OUTPUT_FORMAT__, win64
        ; Windows implementation
        sub rsp, 40
        call malloc
        add rsp, 40
    %elifidn __OUTPUT_FORMAT__, elf64
        ; Linux implementation
        call malloc@plt
    %elifidn __OUTPUT_FORMAT__, macho64
        ; macOS implementation
        call _malloc
    %endif
    ret
```

### 3. System Call Abstraction
```assembly
; Write to file descriptor
global void_write
void_write:
    %ifidn __OUTPUT_FORMAT__, win64
        ; Windows: WriteFile
        mov r10, rcx        ; Save fd
        mov rcx, r10        ; hFile
        mov rdx, rdx        ; buffer
        mov r8, r8          ; bytes to write
        xor r9, r9          ; lpNumberOfBytesWritten (NULL)
        sub rsp, 32
        call WriteFile
        add rsp, 32
    %elifidn __OUTPUT_FORMAT__, elf64
        ; Linux: sys_write
        mov rax, 1          ; syscall number for write
        mov rdi, rcx        ; fd
        mov rsi, rdx        ; buffer
        mov rdx, r8         ; count
        syscall
    %elifidn __OUTPUT_FORMAT__, macho64
        ; macOS: write
        mov rax, 0x2000004  ; BSD syscall number for write
        mov rdi, rcx        ; fd
        mov rsi, rdx        ; buffer
        mov rdx, r8         ; count
        syscall
    %endif
    ret
```

## Build System Requirements

### Windows Build Tools
- **Assembler**: NASM (Netwide Assembler) or MASM
- **Linker**: MSVC linker (link.exe) or lld-link
- **C++ Compiler**: MSVC (cl.exe) or MinGW-w64 (g++)
- **Go Compiler**: Go 1.18+
- **Rust Compiler**: Rust 1.65+
- **Python**: Python 3.8+

### Linux Build Tools
- **Assembler**: NASM or GNU AS (gas)
- **Linker**: GNU ld or lld
- **C++ Compiler**: GCC 9+ or Clang 12+
- **Go Compiler**: Go 1.18+
- **Rust Compiler**: Rust 1.65+
- **Python**: Python 3.8+

### macOS Build Tools
- **Assembler**: NASM or Apple's assembler
- **Linker**: Apple ld or lld
- **C++ Compiler**: Apple Clang 13+
- **Go Compiler**: Go 1.18+
- **Rust Compiler**: Rust 1.65+
- **Python**: Python 3.8+

## Platform-Specific System Calls

### Windows Syscall Numbers (x64)
```assembly
; Common Windows syscalls
%define SYS_NT_WRITE_FILE   0x00
%define SYS_NT_READ_FILE    0x01
%define SYS_NT_CREATE_FILE  0x02
%define SYS_NT_ALLOCATE_VIRTUAL_MEMORY 0x03
```

### Linux Syscall Numbers (x64)
```assembly
; Common Linux syscalls
%define SYS_READ   0
%define SYS_WRITE  1
%define SYS_OPEN   2
%define SYS_CLOSE  3
%define SYS_MMAP   9
%define SYS_MPROTECT 10
%define SYS_BRK    12
```

### macOS Syscall Numbers (x64)
```assembly
; Common macOS syscalls (BSD layer)
%define SYS_READ   0x2000003
%define SYS_WRITE  0x2000004
%define SYS_OPEN   0x2000005
%define SYS_CLOSE  0x2000006
%define SYS_MMAP   0x20000C5
```

## Memory Management Across Platforms

### Windows
```assembly
void_virtual_alloc:
    ; RCX = size
    sub rsp, 40
    xor rdx, rdx        ; lpAddress (NULL = let system decide)
    mov r8, rcx         ; dwSize
    mov r9, 0x3000      ; MEM_COMMIT | MEM_RESERVE
    mov dword [rsp+32], 0x40  ; PAGE_EXECUTE_READWRITE
    call VirtualAlloc
    add rsp, 40
    ret
```

### Linux
```assembly
void_mmap:
    ; RCX = size
    mov rax, 9          ; mmap syscall
    xor rdi, rdi        ; addr (NULL)
    mov rsi, rcx        ; length
    mov rdx, 7          ; PROT_READ|PROT_WRITE|PROT_EXEC
    mov r10, 0x22       ; MAP_PRIVATE|MAP_ANONYMOUS
    mov r8, -1          ; fd (-1)
    xor r9, r9          ; offset (0)
    syscall
    ret
```

### macOS
```assembly
void_mmap:
    ; RCX = size
    mov rax, 0x20000C5  ; mmap syscall
    xor rdi, rdi        ; addr (NULL)
    mov rsi, rcx        ; length
    mov rdx, 7          ; PROT_READ|PROT_WRITE|PROT_EXEC
    mov r10, 0x1002     ; MAP_PRIVATE|MAP_ANON
    mov r8, -1          ; fd (-1)
    xor r9, r9          ; offset (0)
    syscall
    ret
```

## Threading Across Platforms

### Windows Threads
```assembly
void_create_thread:
    ; RCX = start routine, RDX = parameter
    sub rsp, 56
    mov qword [rsp+48], 0        ; lpThreadId
    mov qword [rsp+40], 0        ; dwCreationFlags
    mov [rsp+32], rdx            ; lpParameter
    mov r9, rcx                  ; lpStartAddress
    xor r8, r8                   ; dwStackSize (0 = default)
    xor rdx, rdx                 ; lpThreadAttributes (NULL)
    xor rcx, rcx                 ; lpThreadAttributes (NULL)
    call CreateThread
    add rsp, 56
    ret
```

### POSIX Threads (Linux/macOS)
```assembly
void_create_thread:
    ; RCX = start routine, RDX = parameter
    sub rsp, 40
    mov [rsp+32], rdx            ; arg
    lea rsi, [rsp+32]            ; arg pointer
    mov rdi, rsp                 ; thread pointer
    mov rdx, rcx                 ; start_routine
    xor rcx, rcx                 ; attr (NULL)
    call pthread_create
    mov rax, [rsp]               ; return thread id
    add rsp, 40
    ret
```

## File System Operations

### Windows File I/O
```assembly
void_open_file:
    ; RCX = filename, RDX = mode
    sub rsp, 72
    ; ... Windows CreateFile API call
    call CreateFileA
    add rsp, 72
    ret
```

### Linux/macOS File I/O
```assembly
void_open_file:
    ; RCX = filename, RDX = flags
    %ifidn __OUTPUT_FORMAT__, elf64
        mov rax, 2          ; open syscall
    %elifidn __OUTPUT_FORMAT__, macho64
        mov rax, 0x2000005  ; open syscall
    %endif
    mov rdi, rcx        ; filename
    mov rsi, rdx        ; flags
    mov rdx, 0666o      ; mode
    syscall
    ret
```

## Network Operations

### Windows Sockets
```assembly
void_create_socket:
    sub rsp, 40
    mov rcx, 2          ; AF_INET
    mov rdx, 1          ; SOCK_STREAM
    mov r8, 6           ; IPPROTO_TCP
    call socket
    add rsp, 40
    ret
```

### Linux/macOS Sockets
```assembly
void_create_socket:
    %ifidn __OUTPUT_FORMAT__, elf64
        mov rax, 41         ; socket syscall
    %elifidn __OUTPUT_FORMAT__, macho64
        mov rax, 0x2000061  ; socket syscall
    %endif
    mov rdi, 2          ; AF_INET
    mov rsi, 1          ; SOCK_STREAM
    mov rdx, 0          ; protocol (0 = default for type)
    syscall
    ret
```

## Build Configuration

### CMake Configuration (Example)
```cmake
if(WIN32)
    set(PLATFORM_WINDOWS 1)
    set(ASM_FORMAT win64)
    set(LINKER_FLAGS "/SUBSYSTEM:CONSOLE")
elseif(APPLE)
    set(PLATFORM_MACOS 1)
    set(ASM_FORMAT macho64)
    set(LINKER_FLAGS "-macosx_version_min 10.15")
elseif(UNIX)
    set(PLATFORM_LINUX 1)
    set(ASM_FORMAT elf64)
    set(LINKER_FLAGS "-no-pie")
endif()
```

### NASM Build Commands
```bash
# Windows
nasm -f win64 -o core_windows.obj core/windows/main.asm

# Linux
nasm -f elf64 -o core_linux.o core/linux/main.asm

# macOS
nasm -f macho64 -o core_macos.o core/macos/main.asm
```

## Testing Strategy

### Platform-Specific Tests
1. **Windows**: Test on Windows 10/11, check PE headers, Windows API calls
2. **Linux**: Test on Ubuntu/Debian/CentOS, check ELF headers, syscalls
3. **macOS**: Test on macOS 10.15+, check Mach-O headers, Darwin syscalls

### Continuous Integration
- GitHub Actions: Windows, Ubuntu, macOS runners
- Test matrix: All supported platforms and distributions
- Automated performance benchmarking

## Performance Considerations

### Platform-Specific Optimizations
1. **Windows**: Use Windows-specific performance counters
2. **Linux**: Use `perf` events and `rdtsc`
3. **macOS**: Use Mach performance counters

### Cache Line Alignment
- 64-byte cache lines on all modern x64 processors
- Align critical data structures

### Branch Prediction
- Use likely/unlikely hints where supported
- Profile-guided optimization (PGO)

## Security Considerations

### Platform-Specific Security
1. **Windows**: DEP, ASLR, CFG (Control Flow Guard)
2. **Linux**: ASLR, stack protector, RELRO
3. **macOS**: ASLR, stack protector, code signing

### Memory Protection
- Use `mprotect`/`VirtualProtect` to mark memory as non-executable when possible
- Implement stack canaries
- Use safe string functions

## Deployment

### Windows Deployment
- Single EXE file (statically linked)
- Optional: Installer (MSI/NSIS)
- Code signing recommended

### Linux Deployment
- Single ELF binary
- Package managers: DEB (Ubuntu/Debian), RPM (CentOS)
- AppImage for distribution

### macOS Deployment
- Single Mach-O binary
- .app bundle for GUI applications
- Notarization required for distribution

## Future Platforms

### ARM64 Support
- **Windows ARM64**: ARM64EC compatibility
- **Linux ARM64**: AArch64 support
- **macOS ARM64**: Apple Silicon native

### Other Architectures
- x86 (32-bit) for legacy support
- RISC-V (experimental)

## Conclusion

Void language's cross-platform architecture ensures consistent performance and functionality across Windows, Linux, and macOS. By abstracting platform differences while leveraging platform-specific optimizations, Void achieves both portability and performance.
