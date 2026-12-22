; Void Runtime Contract (x64 Assembly)
; Defines the unified low-level services expected by all frontends after lowering to Void IR.

bits 64
default rel

global void_runtime_service_count
global void_runtime_service_names
global void_runtime_service_descriptions
global void_runtime_get_service_count
global void_runtime_get_service_name
global void_runtime_get_service_description

section .data
    runtime_name_memory_alloc db "memory.alloc", 0
    runtime_name_memory_free db "memory.free", 0
    runtime_name_type_box db "type.box", 0
    runtime_name_type_unbox db "type.unbox", 0
    runtime_name_gc_reserve db "gc.reserve", 0
    runtime_name_io_print db "io.print", 0
    runtime_name_io_input db "io.input", 0
    runtime_name_io_read_file db "io.read_file", 0
    runtime_name_io_write_file db "io.write_file", 0
    runtime_name_process_spawn db "process.spawn", 0
    runtime_name_web_open_port db "web.open_port", 0
    runtime_name_platform_syscall db "platform.syscall", 0

    runtime_desc_memory_alloc db "Allocate bytes from the unified runtime heap.", 0
    runtime_desc_memory_free db "Free or release a heap allocation when supported.", 0
    runtime_desc_type_box db "Box a primitive or value into a tagged runtime object.", 0
    runtime_desc_type_unbox db "Unbox a tagged runtime object into a raw value.", 0
    runtime_desc_gc_reserve db "Reserve metadata and hooks for future GC integration.", 0
    runtime_desc_io_print db "Write strings or values to stdout or console targets.", 0
    runtime_desc_io_input db "Read text input from stdin or console targets.", 0
    runtime_desc_io_read_file db "Read file contents into runtime-managed memory.", 0
    runtime_desc_io_write_file db "Write buffers or strings to a filesystem target.", 0
    runtime_desc_process_spawn db "Launch child processes for tools, shells, or helpers.", 0
    runtime_desc_web_open_port db "Start or coordinate a local web host on a chosen port.", 0
    runtime_desc_platform_syscall db "Dispatch platform-specific low-level system calls.", 0

    void_runtime_service_count dq 12
    void_runtime_service_names dq runtime_name_memory_alloc, runtime_name_memory_free, runtime_name_type_box
                              dq runtime_name_type_unbox, runtime_name_gc_reserve, runtime_name_io_print
                              dq runtime_name_io_input, runtime_name_io_read_file, runtime_name_io_write_file
                              dq runtime_name_process_spawn, runtime_name_web_open_port, runtime_name_platform_syscall
    void_runtime_service_descriptions dq runtime_desc_memory_alloc, runtime_desc_memory_free, runtime_desc_type_box
                                     dq runtime_desc_type_unbox, runtime_desc_gc_reserve, runtime_desc_io_print
                                     dq runtime_desc_io_input, runtime_desc_io_read_file, runtime_desc_io_write_file
                                     dq runtime_desc_process_spawn, runtime_desc_web_open_port, runtime_desc_platform_syscall

section .text

void_runtime_get_service_count:
    mov rax, [void_runtime_service_count]
    ret

; RCX = service index
void_runtime_get_service_name:
    cmp rcx, [void_runtime_service_count]
    jae .error
    mov rax, [void_runtime_service_names + rcx*8]
    ret

.error:
    xor rax, rax
    ret

; RCX = service index
void_runtime_get_service_description:
    cmp rcx, [void_runtime_service_count]
    jae .error
    mov rax, [void_runtime_service_descriptions + rcx*8]
    ret

.error:
    xor rax, rax
    ret
