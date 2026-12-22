@echo off
echo ========================================
echo Void Compiler Simple Build Script
echo ========================================
echo.

echo Using:
echo - Linker: D:\VS2022\VC\Tools\MSVC\14.44.35207\bin\Hostx64\x64\link.exe
echo - Lib path: D:\Windows Kits\10\Lib\10.0.26100.0\um\x64
echo.

echo Linking compiler...
pushd "%~dp0.."
if not exist exe mkdir exe
where link.exe >nul 2>nul
if %ERRORLEVEL%==0 (
    link.exe /nologo /LARGEADDRESSAWARE:NO /subsystem:console /entry:_start /out:exe\voidc.exe build\obj\main.obj build\obj\parser.obj build\obj\codegen.obj build\obj\pe.obj kernel32.lib
) else (
    "D:\VS2022\VC\Tools\MSVC\14.44.35207\bin\Hostx64\x64\link.exe" /nologo /LARGEADDRESSAWARE:NO /subsystem:console /entry:_start /out:exe\voidc.exe /LIBPATH:"D:\Windows Kits\10\Lib\10.0.26100.0\um\x64" build\obj\main.obj build\obj\parser.obj build\obj\codegen.obj build\obj\pe.obj kernel32.lib
)

REM Check if executable was created (linker may return warnings but still produce exe)
if exist exe\voidc.exe (
    echo.
    echo [SUCCESS] exe\voidc.exe created!
    echo.
    echo Testing compiler...
    if exist compiler\tests\simple.void (
        echo Running: exe\voidc.exe compiler\tests\simple.void build\bin\test.exe
        exe\voidc.exe compiler\tests\simple.void build\bin\test.exe
        if exist build\bin\test.exe (
            echo [OK] Test program compiled: build\bin\test.exe
            echo Expected runtime output:
            echo   Loop complete
            echo   sum = 100000020000000
            echo   i = 10000000
        ) else (
            echo [WARNING] Test program not created.
            echo The compiler may need debugging.
        )
    ) else (
        echo [INFO] Test file not found, skipping test.
    )
) else (
    echo.
    echo [ERROR] Linking failed - exe\voidc.exe not created.
    echo.
    echo Check:
    echo 1. All .obj files exist in build\obj\ directory
    echo 2. Visual Studio linker is accessible
    echo 3. kernel32.lib path is correct
)

echo.
popd
if not "%CI%"=="true" pause
