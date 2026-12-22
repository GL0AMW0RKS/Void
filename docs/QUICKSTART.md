# Void Language Quick Start Guide

## The simplest method: use a precompiled compiler

1. **Download the precompiled compiler** (if available):
   ```
   voidc.exe  # Windows
   voidc      # Linux/macOS
   ```

2. **Directly compile the Void program**:
   ```bash
   voidc.exe myprogram.void
   ```

3. **Run the generated executable file**:
   ```bash
   myprogram.exe
   ```

## Build from source code (tools required)

### Windows system

#### Option A: One-click installation (Recommended)

1. Download and install Visual Studio Community (free):
   - https://visualstudio.microsoft.com/
   - Select 'Desktop development with C++' during installation

2. Download the portable version of NASM:
   - https://www.nasm.us/pub/nasm/releasebuilds/2.16.01/win64/nasm-2.16.01-win64.zip
   - Extract it to `d:\Void\nasm\`

3. Run build:
   ```bash
   build_with_nasm.bat
   ```

#### Option B: Manual Installation

1. **Install NASM**:
   - Download: https://www.nasm.us/
   - Run the installer and select 'Add to PATH'
   - Verify: `nasm -v`

2. **Install Visual Studio Build Tools**:
   - https://visualstudio.microsoft.com/downloads/#build-tools-for-visual-studio-2022
   - Install "C++ Build Tools"

3. **Run from the "Developer Command Prompt"**:
   ```bash
   cd d:\Void
   build_with_nasm.bat
   ```

### Linux system (Ubuntu/Debian)

```bash
# Install dependencies
sudo apt update
sudo apt install nasm gcc make

# Build
cd /path/to/Void
make  # or ./build.sh
```

### macOS system

```bash
# Install dependencies
brew install nasm

# Build
cd /path/to/Void
./build.sh
```

## What should I do if the tool is not installed?

### Temporary solution: online compiler

1. Open an online assembly compiler (e.g., https://godbolt.org/)
2. Paste Void compiler source code
3. Download the generated binary file

### Alternative plan: Use Docker

```bash
# If Docker is available
docker build -t Void-compiler .
docker run -v $(pwd):/code Void-compiler
```

## Verify Installation

After the build is successful, you should see:
```
[SUCCESS] Void compiler built!

Files created:
- voidc.exe           (Void compiler)
- test.exe           (Test program)
```

Test compiler:
```bash
voidc.exe compiler\tests\simple.void
test.exe
echo %errorlevel%  # should show 14 (2 + 3 * 4 = 14)
```

## Common Problem Solutions

### "nasm not found"
- Download the portable NASM build into the `nasm\` directory
- Or add to the system PATH

### "link not found"
- Run from 'Developer Command Prompt'
- Or install Visual Studio Build Tools

### "Permission denied"
- Run Command Prompt as Administrator
- Or modify file permissions

### Compilation error
- Make sure to use the correct NASM version (2.16+)
- Check assembly syntax errors

## Next step: Using the Void language

1. Create Your First Void Program:
   ```python
   # hello.void
   print "Hello, Void!"
   ```

2. Compile:
   ```bash
   voidc.exe hello.void
   ```

3. Run:
   ```bash
   hello.exe
   ```

## Get help

- See `compiler_architecture_asm.md` for the compiler design
- See `void_specification.md` for the language syntax
- See `INSTALL_NASM.md` for NASM installation details
