@echo off
echo ========================================
echo Void Compiler Manual Build Script
echo ========================================
echo.
echo This script will use the x64 linker directly.
echo.

echo Step 1: Checking for x64 link.exe...
set X64_LINKER=D:\VS2022\VC\Tools\MSVC\14.44.35207\bin\Hostx64\x64\link.exe
set X64_LIBPATH=D:\Windows Kits\10\Lib\10.0.26100.0\um\x64

if not exist "%X64_LINKER%" (
    echo [ERROR] x64 link.exe not found at: %X64_LINKER%
    echo.
    echo Please check Visual Studio installation.
    echo.
    pause
    exit /b 1
)

if not exist "%X64_LIBPATH%\kernel32.lib" (
    echo [ERROR] kernel32.lib not found at: %X64_LIBPATH%\kernel32.lib
    echo.
    echo Please check Visual Studio installation or library path.
    echo.
    pause
    exit /b 1
)

echo [OK] x64 link.exe found: %X64_LINKER%
echo [OK] Library path found: %X64_LIBPATH%
echo.
pushd "%~dp0.."

echo Step 2: Checking .obj files...

echo Checking: build\obj\main.obj
if not exist build\obj\main.obj (
    echo [ERROR] Missing: build\obj\main.obj
    echo.
    echo Please run NASM assembly first:
    echo   nasm\nasm.exe -f win64 compiler\main.asm -o build\obj\main.obj
    echo   (Other .obj files should already exist from previous builds)
    echo.
    pause
    exit /b 1
)

echo Checking: build\obj\parser.obj
if not exist build\obj\parser.obj (
    echo [ERROR] Missing: build\obj\parser.obj
    goto :obj_error
)

echo Checking: build\obj\codegen.obj
if not exist build\obj\codegen.obj (
    echo [ERROR] Missing: build\obj\codegen.obj
    goto :obj_error
)

echo Checking: build\obj\pe.obj
if not exist build\obj\pe.obj (
    echo [ERROR] Missing: build\obj\pe.obj
    goto :obj_error
)

echo Checking: build\obj\memory.obj
if not exist build\obj\memory.obj (
    echo [ERROR] Missing: build\obj\memory.obj
    goto :obj_error
)

echo Checking: build\obj\strings.obj
if not exist build\obj\strings.obj (
    echo [ERROR] Missing: build\obj\strings.obj
    goto :obj_error
)

echo Checking: build\obj\fileio.obj
if not exist build\obj\fileio.obj (
    echo [ERROR] Missing: build\obj\fileio.obj
    goto :obj_error
)

echo [OK] All .obj files found.
echo.
goto :obj_check_done

:obj_error
echo.
echo Some .obj files are missing. Please run NASM assembly.
echo.
pause
exit /b 1

:obj_check_done

echo Step 3: Linking compiler...
echo.

"%X64_LINKER%" /nologo /LARGEADDRESSAWARE:NO /subsystem:console /entry:_start /out:exe\voidc.exe ^
    /LIBPATH:"%X64_LIBPATH%" ^
    build\obj\main.obj ^
    build\obj\parser.obj ^
    build\obj\codegen.obj ^
    build\obj\pe.obj ^
    build\obj\memory.obj ^
    build\obj\strings.obj ^
    build\obj\fileio.obj ^
    kernel32.lib

if %errorlevel% neq 0 (
    echo.
    echo [ERROR] Linking failed!
    echo.
    echo Possible reasons:
    echo 1. Missing .obj files (run NASM assembly first)
    echo 2. Incorrect Visual Studio environment
    echo 3. Missing kernel32.lib
    echo.
    pause
    exit /b 1
)

echo [OK] exe\voidc.exe created successfully!
echo.

echo Step 4: Testing compiler...
echo.

if exist compiler\tests\simple.void (
    echo Compiling test program...
    exe\voidc.exe compiler\tests\simple.void build\bin\test.exe
    
    if exist build\bin\test.exe (
        echo [OK] Test executable created: build\bin\test.exe
        echo.
        echo To run: build\bin\test.exe
        echo Expected runtime output:
        echo   Loop complete
        echo   sum = 100000020000000
        echo   i = 10000000
    ) else (
        echo [WARNING] Test executable not created.
        echo The compiler may need further development.
    )
) else (
    echo [INFO] Test file not found, skipping test.
)

echo.
echo ========================================
echo Build Complete
echo ========================================
echo.
echo Files created:
echo - exe\voidc.exe (Void compiler)
if exist build\bin\test.exe echo - build\bin\test.exe (Test program)
echo.
echo Usage:
echo   exe\voidc.exe input.void [output.exe]
echo.
popd
pause
exit /b 0
