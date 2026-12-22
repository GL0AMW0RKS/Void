# Void Language Assembly-Based Compiler Architecture

## Overview
The Void compiler will be entirely implemented in x64 assembly language, with no external dependencies. This makes it self-hosting and capable of generating pure machine code executables.

## Architecture Components

### 1. Parser (Assembly Implementation)
- **File**: `compiler/parser.asm`
- **Responsibility**: Read `\.void` source files and parse into tokens
- **Features**:
  - File I/O using system calls
  - Character-by-character reading
  - Token recognition (identifiers, numbers, strings, operators)
  - Simple syntax tree construction in memory

### 2. Compiler (Machine Code Generator)
- **File**: `compiler/codegen.asm`
- **Responsibility**: Generate x64 machine code from parsed syntax tree
- **Features**:
  - Register allocation
  - Instruction selection
  - Function prologue/epilogue generation
  - Control flow (if, while, for)
  - Function calls and returns

### 3. PE/ELF/Mach-O Generator
- **File**: `compiler/pe.asm`, `compiler/elf.asm`, `compiler/macho.asm`
- **Responsibility**: Generate executable file formats
- **Features**:
  - Windows PE: COFF headers, sections (.text, .data), relocation
  - Linux ELF: ELF headers, program headers, section headers
  - macOS Mach-O: Mach-O headers, load commands, segments

### 4. Compatibility Layer (Already in progress)
- **Location**: `compat/` directory
- **Status**: Partially implemented in assembly
- **Enhancement**: Ensure complete FFI for all target languages

## Implementation Strategy

### Phase 1: Minimal Viable Compiler
1. Create `compiler/bootstrap.asm` - a simple assembler that can compile itself
2. Implement basic parsing for a subset of Void syntax
3. Generate simple machine code for arithmetic operations
4. Output raw binary (no executable headers yet)

### Phase 2: Self-Hosting Enhancement
1. Use Phase 1 compiler to compile an enhanced version
2. Add more language features
3. Implement executable file format generation
4. Add library calling support

### Phase 3: Full Feature Compiler
1. Complete all Void Language features
2. Optimize code generation
3. Add cross-platform support
4. Integrate with compatibility layers

## File Structure
```
compiler/
├── bootstrap.asm          # Initial minimal compiler
├── parser.asm            # Lexer and parser
├── codegen.asm           # Machine code generation
├── pe.asm                # Windows PE generation
├── elf.asm               # Linux ELF generation
├── macho.asm             # macOS Mach-O generation
├── common/               # Shared utilities
│   ├── memory.asm        # Memory management
│   ├── strings.asm       # String operations
│   └── fileio.asm        # File I/O abstractions
└── tests/                # Test programs
    └── hello\.void        # Sample Void program
```

## Assembly Coding Conventions
- Use NASM syntax for x64 assembly
- Follow System V AMD64 ABI for Linux/macOS
- Follow Microsoft x64 calling convention for Windows
- Use conditional assembly for platform-specific code
- Document registers usage in comments

## Bootstrapping Process
1. Write initial compiler (`bootstrap.asm`) manually in assembly
2. Assemble with NASM/YASM to create `voidc.exe` (Windows) or `voidc` (Linux/macOS)
3. Use `voidc` to compile enhanced compiler source
4. Repeat until full compiler is implemented

## Challenges and Solutions
- **Parsing in assembly**: Use state machines and lookup tables
- **Code generation**: Pre-defined instruction templates
- **Memory management**: Simple arena allocator
- **Cross-platform**: Conditional compilation and abstraction layers

## Next Steps
1. Create `compiler/bootstrap.asm` with minimal functionality
2. Implement file reading and simple tokenization
3. Generate machine code for basic expressions
4. Test with simple Void programs