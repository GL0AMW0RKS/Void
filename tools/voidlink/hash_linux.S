// ELF has no CodeDirectory. Mach-O signing is supported by the macOS host.
.text
.globl CC_SHA256
CC_SHA256:
#ifdef __aarch64__
 mov x0,#0
 ret
#else
 xor %eax,%eax
 ret
#endif
.section .note.GNU-stack,"",%progbits
