; Void Frontend Registry (x64 Assembly)
; Enumerates all language shells that are expected to lower into Void IR.

bits 64
default rel

global void_frontend_registry_count
global void_frontend_registry_names
global void_frontend_registry_entry_files
global void_frontend_registry_kind_tags
global void_frontend_registry_get_count
global void_frontend_registry_get_name
global void_frontend_registry_get_entry_file
global void_frontend_registry_get_kind_tag

section .data
    frontend_name_void db "void", 0
    frontend_name_asm db "asm", 0
    frontend_name_c db "c", 0
    frontend_name_cpp db "cpp", 0
    frontend_name_csharp db "csharp", 0
    frontend_name_dart db "dart", 0
    frontend_name_go db "go", 0
    frontend_name_html db "html", 0
    frontend_name_java db "java", 0
    frontend_name_javascript db "javascript", 0
    frontend_name_kotlin db "kotlin", 0
    frontend_name_lua db "lua", 0
    frontend_name_objectivec db "objectivec", 0
    frontend_name_perl db "perl", 0
    frontend_name_php db "php", 0
    frontend_name_python db "python", 0
    frontend_name_ruby db "ruby", 0
    frontend_name_rust db "rust", 0
    frontend_name_scala db "scala", 0
    frontend_name_swift db "swift", 0
    frontend_name_typescript db "typescript", 0
    frontend_name_zig db "zig", 0

    frontend_entry_void db "compiler/parser.asm", 0
    frontend_entry_asm db "compiler/frontends/asm_frontend.asm", 0
    frontend_entry_c db "compiler/frontends/c_frontend.asm", 0
    frontend_entry_cpp db "compiler/frontends/cpp_frontend.asm", 0
    frontend_entry_csharp db "compiler/frontends/csharp_frontend.asm", 0
    frontend_entry_dart db "compiler/frontends/dart_frontend.asm", 0
    frontend_entry_go db "compiler/frontends/go_frontend.asm", 0
    frontend_entry_html db "compiler/frontends/html_frontend.asm", 0
    frontend_entry_java db "compiler/frontends/java_frontend.asm", 0
    frontend_entry_javascript db "compiler/frontends/javascript_frontend.asm", 0
    frontend_entry_kotlin db "compiler/frontends/kotlin_frontend.asm", 0
    frontend_entry_lua db "compiler/frontends/lua_frontend.asm", 0
    frontend_entry_objectivec db "compiler/frontends/objectivec_frontend.asm", 0
    frontend_entry_perl db "compiler/frontends/perl_frontend.asm", 0
    frontend_entry_php db "compiler/frontends/php_frontend.asm", 0
    frontend_entry_python db "compiler/frontends/python_frontend.asm", 0
    frontend_entry_ruby db "compiler/frontends/ruby_frontend.asm", 0
    frontend_entry_rust db "compiler/frontends/rust_frontend.asm", 0
    frontend_entry_scala db "compiler/frontends/scala_frontend.asm", 0
    frontend_entry_swift db "compiler/frontends/swift_frontend.asm", 0
    frontend_entry_typescript db "compiler/frontends/typescript_frontend.asm", 0
    frontend_entry_zig db "compiler/frontends/zig_frontend.asm", 0

    frontend_tag_void db "native-void", 0
    frontend_tag_asm db "inline-asm", 0
    frontend_tag_c db "c-shell", 0
    frontend_tag_cpp db "cpp-shell", 0
    frontend_tag_csharp db "clr-shell", 0
    frontend_tag_dart db "dart-shell", 0
    frontend_tag_go db "go-shell", 0
    frontend_tag_html db "template-shell", 0
    frontend_tag_java db "jvm-shell", 0
    frontend_tag_javascript db "js-shell", 0
    frontend_tag_kotlin db "jvm-shell", 0
    frontend_tag_lua db "script-shell", 0
    frontend_tag_objectivec db "objc-shell", 0
    frontend_tag_perl db "script-shell", 0
    frontend_tag_php db "php-shell", 0
    frontend_tag_python db "python-shell", 0
    frontend_tag_ruby db "ruby-shell", 0
    frontend_tag_rust db "rust-shell", 0
    frontend_tag_scala db "jvm-shell", 0
    frontend_tag_swift db "swift-shell", 0
    frontend_tag_typescript db "ts-shell", 0
    frontend_tag_zig db "zig-shell", 0

    void_frontend_registry_count dq 22
    void_frontend_registry_names dq frontend_name_void, frontend_name_asm, frontend_name_c, frontend_name_cpp
                               dq frontend_name_csharp, frontend_name_dart, frontend_name_go, frontend_name_html
                               dq frontend_name_java, frontend_name_javascript, frontend_name_kotlin, frontend_name_lua
                               dq frontend_name_objectivec, frontend_name_perl, frontend_name_php, frontend_name_python
                               dq frontend_name_ruby, frontend_name_rust, frontend_name_scala, frontend_name_swift
                               dq frontend_name_typescript, frontend_name_zig
    void_frontend_registry_entry_files dq frontend_entry_void, frontend_entry_asm, frontend_entry_c, frontend_entry_cpp
                                     dq frontend_entry_csharp, frontend_entry_dart, frontend_entry_go, frontend_entry_html
                                     dq frontend_entry_java, frontend_entry_javascript, frontend_entry_kotlin, frontend_entry_lua
                                     dq frontend_entry_objectivec, frontend_entry_perl, frontend_entry_php, frontend_entry_python
                                     dq frontend_entry_ruby, frontend_entry_rust, frontend_entry_scala, frontend_entry_swift
                                     dq frontend_entry_typescript, frontend_entry_zig
    void_frontend_registry_kind_tags dq frontend_tag_void, frontend_tag_asm, frontend_tag_c, frontend_tag_cpp
                                   dq frontend_tag_csharp, frontend_tag_dart, frontend_tag_go, frontend_tag_html
                                   dq frontend_tag_java, frontend_tag_javascript, frontend_tag_kotlin, frontend_tag_lua
                                   dq frontend_tag_objectivec, frontend_tag_perl, frontend_tag_php, frontend_tag_python
                                   dq frontend_tag_ruby, frontend_tag_rust, frontend_tag_scala, frontend_tag_swift
                                   dq frontend_tag_typescript, frontend_tag_zig

section .text

void_frontend_registry_get_count:
    mov rax, [void_frontend_registry_count]
    ret

; RCX = frontend index
void_frontend_registry_get_name:
    cmp rcx, [void_frontend_registry_count]
    jae .error
    mov rax, [void_frontend_registry_names + rcx*8]
    ret

.error:
    xor rax, rax
    ret

; RCX = frontend index
void_frontend_registry_get_entry_file:
    cmp rcx, [void_frontend_registry_count]
    jae .error
    mov rax, [void_frontend_registry_entry_files + rcx*8]
    ret

.error:
    xor rax, rax
    ret

; RCX = frontend index
void_frontend_registry_get_kind_tag:
    cmp rcx, [void_frontend_registry_count]
    jae .error
    mov rax, [void_frontend_registry_kind_tags + rcx*8]
    ret

.error:
    xor rax, rax
    ret
