; Generic Inno Setup script for THEYE's Flutter Windows builds. All the
; per-product specifics (display name, exe name, source folder, output
; filename) are passed in from the CI workflow via /D command-line defines
; -- one script covers all eighteen apps in the Windows build matrix.
#ifndef AppName
  #define AppName "THEYE App"
#endif
#ifndef AppExeName
  #define AppExeName "app"
#endif
#ifndef SourceDir
  #define SourceDir "build\windows\x64\runner\Release"
#endif
#ifndef OutputBaseFilename
  #define OutputBaseFilename AppExeName + "-Setup"
#endif

[Setup]
AppName={#AppName}
AppVersion=1.0.0
AppPublisher=7VoidLabs
DefaultDirName={autopf}\{#AppName}
DefaultGroupName={#AppName}
OutputDir=Output
OutputBaseFilename={#OutputBaseFilename}
Compression=lzma
SolidCompression=yes
ArchitecturesAllowed=x64
ArchitecturesInstallIn64BitMode=x64
DisableProgramGroupPage=yes
WizardStyle=modern

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "Create a &desktop shortcut"; GroupDescription: "Additional shortcuts:"

[Files]
Source: "{#SourceDir}\*"; DestDir: "{app}"; Flags: recursesubdirs ignoreversion

[Icons]
Name: "{group}\{#AppName}"; Filename: "{app}\{#AppExeName}.exe"
Name: "{group}\Uninstall {#AppName}"; Filename: "{uninstallexe}"
Name: "{autodesktop}\{#AppName}"; Filename: "{app}\{#AppExeName}.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\{#AppExeName}.exe"; Description: "Launch {#AppName}"; Flags: nowait postinstall skipifsilent
