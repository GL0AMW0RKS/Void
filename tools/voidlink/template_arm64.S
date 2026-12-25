// Prelinked runtime image. The native linker fills this code/constant region
// and resolves application calls without invoking the system linker.
.text
.p2align 2
#ifdef __APPLE__
.globl _main
_main:
#else
.globl main
main:
#endif
#ifdef VOID_TEMPLATE_STATE
.space 524288
#elif defined(VOID_TEMPLATE_OBJECTS)
.space 65536
#else
.space 8192
#endif
#ifdef __APPLE__
.globl _void_payload_end
_void_payload_end:
#endif
.bss
.p2align 3
#ifdef __APPLE__
.globl _void_user_globals
_void_user_globals:
#else
.globl void_user_globals
void_user_globals:
#endif
.space 4096
#ifdef VOID_TEMPLATE_OBJECTS
.space 61440
#endif
#ifdef __APPLE__
.globl _void_user_globals_end
_void_user_globals_end:
#endif
#ifdef VOID_TEMPLATE_OBJECTS
.data
.p2align 3
#ifdef __APPLE__
.globl _void_user_data
_void_user_data:
#else
.globl void_user_data
void_user_data:
#endif
.space 65536
#endif
#ifdef __APPLE__
// Call targets that are linked from each application's std.thread module.
// Runtime relocations can refer to these fixed stubs before user code exists.
#ifdef VOID_TEMPLATE_THREADS
.text
.macro ThreadStub name
.globl _\name
_\name:
    brk #0
.endm
ThreadStub void_worker
ThreadStub void_pool_worker
ThreadStub void_pool_start
ThreadStub void_pool_finish
ThreadStub void_pool_shutdown
#endif

// The first call resolves a libSystem import and publishes its address.
// Keep the complete AAPCS64 argument register bank and indirect result pointer.
.text
.p2align 2
.globl _void_import_resolve
_void_import_resolve:
    stp x29,x30,[sp,#-16]!
    sub sp,sp,#224
    stp x0,x1,[sp,#0]
    stp x2,x3,[sp,#16]
    stp x4,x5,[sp,#32]
    stp x6,x7,[sp,#48]
    stp x8,x16,[sp,#64]
    stp q0,q1,[sp,#80]
    stp q2,q3,[sp,#112]
    stp q4,q5,[sp,#144]
    stp q6,q7,[sp,#176]
    mov x1,x17
    mov x0,#-2
    bl _dlsym
    cbnz x0,1f
    brk #0
1:  ldr x16,[sp,#72]
    stlr x0,[x16]
    mov x17,x0
    ldp q6,q7,[sp,#176]
    ldp q4,q5,[sp,#144]
    ldp q2,q3,[sp,#112]
    ldp q0,q1,[sp,#80]
    ldr x8,[sp,#64]
    ldp x6,x7,[sp,#48]
    ldp x4,x5,[sp,#32]
    ldp x2,x3,[sp,#16]
    ldp x0,x1,[sp,#0]
    add sp,sp,#224
    ldp x29,x30,[sp],#16
    br x17
.bss
.p2align 3
.globl _void_import_slots
_void_import_slots:
.space 2048
#endif
