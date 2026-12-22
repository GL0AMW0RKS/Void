; Kernel32 entry points used by voidlink, replaced by a dispatch trap for the
; flat emulator image: each stub loads its slot number and executes int3, which
; the Python driver intercepts. No address table is needed.
BITS 64
DEFAULT REL

%macro KSTUB 2
global %1
%1:
    mov r10d, %2
    int3
    ret
%endmacro

section .text
KSTUB GetStdHandle, 0
KSTUB WriteFile,     1
KSTUB ExitProcess,   2
KSTUB CreateFileA,   3
KSTUB ReadFile,      4
KSTUB GetFileSize,   5
KSTUB CloseHandle,   6
