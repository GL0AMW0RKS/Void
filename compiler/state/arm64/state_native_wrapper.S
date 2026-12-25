// Reusable standalone State entry. Program-specific schema and machine body
// are native relocatable objects; no source-dependent assembly is needed.
#include "state_frontend_prefix.S.in"
ADDR x25,FN(void_state_config)
mov w0,#131072
ldr w1,[x25]
bl FN(void_a64_state_size)
cbz x0,Lvs_fail
ADDR x25,FN(void_state_config)
ldr w25,[x25,#8]
cmp x0,x25
b.hi Lvs_fail
cbnz x19,Lvs_borrow
cbnz x26,Lvs_fail
mov x0,x25
bl FN(malloc)
cbz x0,Lvs_fail
mov x19,x0
mov x24,#1
b Lvs_allocated
Lvs_borrow:
tst x19,#15
b.ne Lvs_fail
cmp x26,x25
b.lo Lvs_fail
Lvs_allocated:
mov x0,x19
mov x1,x25
mov w2,#131072
ADDR x4,FN(void_state_config)
ldr w3,[x4]
ldr w5,[x4,#4]
add x4,x4,#16
bl FN(void_a64_state_init)
cbnz w0,Lvs_fail
mov x0,x23
mov w1,#5489
bl FN(void_a64_state_seed)
str x19,[x29,#3200]
str x20,[x29,#3208]
str x21,[x29,#3216]
str x22,[x29,#3224]
str x23,[x29,#3232]
mov x0,x29
bl FN(void_state_machine_body)
b Lvs_exit
#include "state_frontend_suffix.S.in"
.text
.p2align 2
.globl FN(main)
FN(main):
mov w0,#1
mov x1,#0
mov x2,#0
mov x3,#0
mov x4,#0
b Lvs_entry
// The reusable wrapper also serves relocatable State objects. Their linker
// publishes only the schema-specific ABI aliases, keeping these entries local.
.globl FN(void_state_run_entry),FN(void_state_feed_entry)
.globl FN(void_state_bytes_entry),FN(void_state_work_entry)
FN(void_state_run_entry):
mov x1,#0
mov x2,#0
FN(void_state_feed_entry):
mov x3,#0
mov x4,#0
b Lvs_entry
FN(void_state_bytes_entry):
ADDR x9,FN(void_state_config)
ldr w0,[x9,#8]
ret
FN(void_state_work_entry):
cbz x3,Lvs_invalid_work
b Lvs_entry
Lvs_invalid_work:
mov w0,#1
ret
.globl FN(vsi_input),FN(vsi_setvalue),FN(vsi_print),FN(vsi_dump)
.globl FN(vsi_rem),FN(vsi_stream),FN(vsi_fold)
#include "state_frontend_ir_helpers.S"
#ifndef __APPLE__
.section .note.GNU-stack,"",%progbits
#endif
