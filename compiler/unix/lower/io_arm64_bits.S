.text
#ifdef __APPLE__
.globl _doublebits
_doublebits:
#else
.globl doublebits
doublebits:
#endif
 mov x2,#1
 mov x3,#10
1: cbz x1,2f
 mul x2,x2,x3
 sub x1,x1,#1
 b 1b
2: scvtf d0,x0
 scvtf d1,x2
 fdiv d0,d0,d1
 fmov x0,d0
 ret

#ifdef __APPLE__
.globl _np_apply
_np_apply:
#else
.globl np_apply
np_apply:
#endif
 mov x10,x0
 mov x0,x1
 ldr x11,[x10,#16]
 ldr x11,[x11]
 br x11

#ifdef __APPLE__
.weak_definition _voidlink_init_globals
.globl _voidlink_init_globals
_voidlink_init_globals:
 mov x0,#0
 ret
.weak_definition _voidlink_macho_mem
.globl _voidlink_macho_mem
_voidlink_macho_mem:
 mov x0,#77
 b _exit
#else
.weak voidlink_init_globals
voidlink_init_globals:
 mov x0,#0
 ret
.weak voidlink_macho_mem
voidlink_macho_mem:
 mov x0,#77
 b exit
#endif
