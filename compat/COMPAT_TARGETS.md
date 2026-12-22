# Void Compatibility Targets

Compatibility in `compat/` means standard library and third-party ecosystem interop after lowering to Void IR.

Target ecosystems include:
- asm
- c / libc and platform ABI
- cpp / STL and native libraries
- csharp / .NET BCL and CLR hosting
- go / packages and runtime-linked exports
- html / template and DOM-oriented ecosystems
- java / JDK and JVM interop
- javascript / npm or JS host interop
- lua / embedding and native modules
- php / extensions and runtime ecosystem
- python / builtins, stdlib, and native packages
- rust / crates, FFI, and static/shared libraries
- typescript / tsconfig, emit pipeline, and JS ecosystem

Near-term rule:
- Syntax frontends live in `compiler/frontends/`.
- `compat/` is reserved for stdlib or external ecosystem binding.
- Unified execution target remains `Void IR -> assembly runtime`.
