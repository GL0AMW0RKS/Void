# Void 1.1.4 Installer (Windows x64 PowerShell)
# Automatically checks and installs missing dependencies (NASM, MSVC Build Tools if needed),
# links voidc.exe from the bundled Win64 compiler objects, and adds Void to User PATH.
param(
    [string]$Prefix = "$env:LOCALAPPDATA\Void",
    [switch]$DryRun
)

$ErrorActionPreference = "Stop"
$Version = "1.1.4"
$SrcDir = Split-Path -Parent $MyInvocation.MyCommand.Path

function Log($msg)  { Write-Host "[void-install] $msg" -ForegroundColor Cyan }
function Ok($msg)   { Write-Host "[ok] $msg" -ForegroundColor Green }
function Warn($msg) { Write-Host "[warn] $msg" -ForegroundColor Yellow }

Log "Installing Void $Version on Windows x64..."

# 1. Check NASM (optional if prebuilt .obj files are bundled, installed for full rebuilds)
$nasm = Get-Command nasm -ErrorAction SilentlyContinue
if (-not $nasm) {
    Log "NASM not found. Attempting automatic installation..."
    if ($DryRun) {
        Log "[dry-run] Would install NASM via winget or choco"
    } elseif (Get-Command winget -ErrorAction SilentlyContinue) {
        winget install -e --id NASM.NASM --accept-package-agreements --accept-source-agreements
        $env:PATH = "$env:ProgramFiles\NASM;$env:LOCALAPPDATA\bin\NASM;$env:PATH"
    } elseif (Get-Command choco -ErrorAction SilentlyContinue) {
        choco install nasm -y
    } else {
        Warn "Neither winget nor choco found. Proceeding with bundled pre-assembled .obj files."
    }
} else {
    Ok "NASM: $($nasm.Source)"
}

# 2. Locate MSVC link.exe (via PATH or vswhere)
function Find-VcVars {
    $vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
    if (Test-Path $vswhere) {
        $vsPath = & $vswhere -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath 2>$null
        if ($vsPath) {
            $vcvars = Join-Path $vsPath "VC\Auxiliary\Build\vcvars64.bat"
            if (Test-Path $vcvars) { return $vcvars }
        }
    }
    return $null
}

$linkExe = Get-Command link.exe -ErrorAction SilentlyContinue
$vcvars = Find-VcVars
if (-not $linkExe -and -not $vcvars) {
    Log "MSVC linker (link.exe) not found. Installing Visual Studio C++ Build Tools via winget..."
    if ($DryRun) {
        Log "[dry-run] Would install Microsoft.VisualStudio.2022.BuildTools (VCTools)"
    } elseif (Get-Command winget -ErrorAction SilentlyContinue) {
        winget install -e --id Microsoft.VisualStudio.2022.BuildTools `
            --override "--quiet --wait --norestart --add Microsoft.VisualStudio.Workload.VCTools --includeRecommended" `
            --accept-package-agreements --accept-source-agreements
        $vcvars = Find-VcVars
    } else {
        throw "MSVC link.exe not found and winget is unavailable. Please install Visual Studio Build Tools (C++ workload)."
    }
}

if ($DryRun) {
    Log "[dry-run] Would copy files to $Prefix, link voidc.exe, and update User PATH."
    exit 0
}

# 3. Copy files to Prefix
Log "Copying Void files to $Prefix..."
New-Item -ItemType Directory -Force -Path $Prefix | Out-Null
New-Item -ItemType Directory -Force -Path "$Prefix\bin" | Out-Null
foreach ($item in @("compiler", "stdlib", "scripts", "examples", "docs", "tools", "LICENSE", "CHANGELOG.md", "README.md", "main.obj", "parser.obj", "codegen.obj", "pe.obj")) {
    $src = Join-Path $SrcDir $item
    if ((Test-Path $src) -and ((Resolve-Path $SrcDir).Path -ne (Resolve-Path $Prefix).Path)) {
        Copy-Item -Recurse -Force $src $Prefix
    }
}

# 4. Link voidc.exe
Log "Linking voidc.exe..."
$outExe = Join-Path $Prefix "bin\voidc.exe"
$linkCmd = "link /nologo /LARGEADDRESSAWARE:NO /subsystem:console /entry:_start /out:`"$outExe`" `"$Prefix\main.obj`" `"$Prefix\parser.obj`" `"$Prefix\codegen.obj`" `"$Prefix\pe.obj`" kernel32.lib"
if ($vcvars) {
    cmd /c "`"$vcvars`" >nul && $linkCmd"
} else {
    cmd /c $linkCmd
}
if ($LASTEXITCODE -ne 0 -or -not (Test-Path $outExe)) {
    throw "Failed to link voidc.exe"
}
Ok "Built: $outExe"

# 5. Smoke test
Log "Verifying voidc.exe with examples\01_hello.void..."
$testExe = Join-Path $env:TEMP ("void_hello_" + [guid]::NewGuid().ToString("N") + ".exe")
& $outExe (Join-Path $Prefix "examples\01_hello.void") $testExe | Out-Null
if ($LASTEXITCODE -ne 0 -or -not (Test-Path $testExe)) { throw "Self-test compilation failed" }
$output = (& $testExe).Trim()
if ($LASTEXITCODE -ne 0) { throw "Self-test execution failed" }
Remove-Item -Force -ErrorAction SilentlyContinue $testExe
if ($output -ne "hello, void") {
    throw "Self-test failed: expected 'hello, void', got '$output'"
}
Ok "Verified: $output"

# 6. Add to User PATH
$binDir = Join-Path $Prefix "bin"
$userPath = [Environment]::GetEnvironmentVariable("Path", "User")
if ($userPath -notlike "*$binDir*") {
    [Environment]::SetEnvironmentVariable("Path", "$binDir;$userPath", "User")
    Log "Added $binDir to User PATH."
}

Write-Host ""
Write-Host "Void $Version installed successfully!" -ForegroundColor Green
Write-Host "Open a new terminal and run:"
Write-Host "  voidc.exe $Prefix\examples\01_hello.void hello.exe && .\hello.exe"
