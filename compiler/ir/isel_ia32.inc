// Z4: Unified Linear SSA IR -> IA-32 (x86 32-bit) Instruction Selection Macros.
// Preserves Void's 64-bit signed `int` semantics using EDX:EAX register pairs
// and 8-byte stack slots, matching isel_a64.inc, isel_x64.inc, and isel_win64.inc.

.macro LinBegin32 name, slots
.globl \name
\name:
    push %ebp
    mov %esp, %ebp
    sub $(\slots * 8 + 16), %esp
    push %ebx
    push %esi
    push %edi
.endm

.macro LinEnd32
    pop %edi
    pop %esi
    pop %ebx
    mov %ebp, %esp
    pop %ebp
    ret
.endm

.macro LinConst64 lo, hi
    mov $\lo, %eax
    mov $\hi, %edx
.endm

.macro LinLoad64 slot
    mov -(\slot * 8)(%ebp), %eax
    mov -(\slot * 8 - 4)(%ebp), %edx
.endm

.macro LinStore64 slot
    mov %eax, -(\slot * 8)(%ebp)
    mov %edx, -(\slot * 8 - 4)(%ebp)
.endm

.macro LinPush64
    push %edx
    push %eax
.endm

.macro LinAdd64
    pop %ecx
    pop %ebx
    add %ecx, %eax
    adc %ebx, %edx
.endm

.macro LinSub64
    pop %ecx
    pop %ebx
    sub %eax, %ecx
    sbb %edx, %ebx
    mov %ecx, %eax
    mov %ebx, %edx
.endm

.macro LinMul64
    pop %ecx
    pop %ebx
    imul %ecx, %edx
    imul %eax, %ebx
    add %edx, %ebx
    mul %ecx
    add %ebx, %edx
.endm

.macro LinAnd64
    pop %ecx
    pop %ebx
    and %ecx, %eax
    and %ebx, %edx
.endm

.macro LinOr64
    pop %ecx
    pop %ebx
    or %ecx, %eax
    or %ebx, %edx
.endm

.macro LinXor64
    pop %ecx
    pop %ebx
    xor %ecx, %eax
    xor %ebx, %edx
.endm
