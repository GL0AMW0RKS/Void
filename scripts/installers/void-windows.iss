; Inno Setup Script for Void 1.1.2 Windows x64 Graphical Installer
; Compiles into Void-1.1.2-Windows-x64-Setup.exe via: iscc scripts\installers\void-windows.iss

#define MyAppName "Void"
#define MyAppVersion "1.1.2"
#define MyAppPublisher "Void Language Contributors"
#define MyAppExeName "voidc.exe"

[Setup]
AppId={{8D6B2A1E-9C4F-4E7A-9B31-5A8E2C1F0100}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppPublisher={#MyAppPublisher}
DefaultDirName={localappdata}\Void
DefaultGroupName={#MyAppName}
LicenseFile=..\..\LICENSE
OutputDir=..\..
OutputBaseFilename=Void-{#MyAppVersion}-Windows-x64-Setup
Compression=lzma2/max
SolidCompression=yes
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
PrivilegesRequired=lowest
ChangesEnvironment=yes
WizardStyle=modern

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "addpath"; Description: "Add Void (voidc.exe) to your User PATH"; GroupDescription: "Environment:"
Name: "installdeps"; Description: "Automatically detect and install missing NASM (optional, via winget)"; GroupDescription: "Dependencies:"

[Files]
Source: "..\..\dist\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs
Source: "..\..\build\voidc.exe"; DestDir: "{app}\bin"; Flags: ignoreversion skipifsourcedoesntexist

[Registry]
Root: HKCU; Subkey: "Environment"; ValueType: expandsz; ValueName: "Path"; ValueData: "{olddata};{app}\bin"; Tasks: addpath; Check: NeedsAddPath(ExpandConstant('{app}\bin'))
Root: HKCU; Subkey: "Software\Classes\.void"; ValueType: string; ValueName: ""; ValueData: "VoidSourceFile"; Flags: uninsdeletevalue
Root: HKCU; Subkey: "Software\Classes\.vd"; ValueType: string; ValueName: ""; ValueData: "VoidSourceFile"; Flags: uninsdeletevalue
Root: HKCU; Subkey: "Software\Classes\VoidSourceFile"; ValueType: string; ValueName: ""; ValueData: "Void Source File"; Flags: uninsdeletekey
Root: HKCU; Subkey: "Software\Classes\VoidSourceFile\DefaultIcon"; ValueType: string; ValueName: ""; ValueData: "{app}\bin\voidc.exe,0"

[Run]
Filename: "powershell.exe"; Parameters: "-NoProfile -ExecutionPolicy Bypass -File ""{app}\install.ps1"" -Prefix ""{app}"""; StatusMsg: "Checking dependencies and configuring Void..."; Flags: runhidden waituntilterminated; Check: not FileExists(ExpandConstant('{app}\bin\voidc.exe'))
Filename: "powershell.exe"; Parameters: "-NoProfile -ExecutionPolicy Bypass -Command ""foreach ($d in @('.vscode','.cursor','.windsurf','.antigravity')) {{ $p = Join-Path $env:USERPROFILE $d; if (Test-Path $p) {{ $ext = Join-Path $p 'extensions\void-lang-1.0.1'; New-Item -ItemType Directory -Force -Path (Split-Path $ext) | Out-Null; Copy-Item -Recurse -Force '{app}\vscode-void' $ext }} }}"""; StatusMsg: "Installing Void syntax highlighting for installed editors..."; Flags: runhidden waituntilterminated
Filename: "powershell.exe"; Parameters: "-NoProfile -ExecutionPolicy Bypass -Command ""if (-not (Get-Command nasm -ErrorAction SilentlyContinue) -and (Get-Command winget -ErrorAction SilentlyContinue)) {{ winget install -e --id NASM.NASM --accept-package-agreements --accept-source-agreements }}"""; StatusMsg: "Installing optional NASM dependency..."; Tasks: installdeps; Flags: runhidden waituntilterminated

[Code]
function NeedsAddPath(Param: string): boolean;
var
  OrigPath: string;
begin
  if not RegQueryStringValue(HKEY_CURRENT_USER, 'Environment', 'Path', OrigPath) then
  begin
    Result := True;
    exit;
  end;
  Result := Pos(';' + Param + ';', ';' + OrigPath + ';') = 0;
end;
