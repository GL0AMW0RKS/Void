# Void Folder Compilation Target

This project is the folder-level compilation target for Void completeness.

Success criteria:
- Compile the whole folder, not a single loose file.
- Produce one self-contained native binary.
- Link only against OS-provided libc and system libraries.
- Run the valid suites and end with `=== VOID TARGET COMPLETE ===`.
- Keep compile-time diagnostic samples under `diagnostics/` outside the main binary build.

Suggested commands:
```powershell
void build d:\Void\example\void\compilation_target
void run d:\Void\example\void\compilation_target
```

Project layout:
- `main.a`: top-level orchestration and final success banner.
- `src/`: cross-file feature suites that together define Void completeness.
- `fixtures/`: text, SQL, and static-site assets used by the suites.
- `diagnostics/compile_fail/`: negative samples that should be rejected with clear diagnostics.

What the main binary covers:
- variables, numeric ops, strings, lists, structs, conditionals, loops, functions
- modules, imports, pattern matching, results, options, handled error paths
- FFI memory access, file I/O, HTTP server/client, database, concurrency
- mixed project workflows across multiple source files and fixture directories

What `diagnostics/` covers:
- type mismatch
- undefined symbol
- duplicate field
- missing return on non-void path

The intent is strict:
- `src/` must compile successfully as one folder project.
- `diagnostics/compile_fail/` must fail separately with deterministic error messages.
