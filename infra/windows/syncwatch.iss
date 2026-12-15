; Inno Setup 6 Installer Script for SyncWatch (Windows 10/11 x64)
; Requires: flutter build windows --release AND MicrosoftEdgeWebview2Setup.exe in this directory.

#define MyAppName "SyncWatch"
#define MyAppVersion "0.1.0"
#define MyAppPublisher "SyncWatch Contributors"
#define MyAppURL "https://github.com/Arte-myth/syncwatch"
#define MyAppExeName "syncwatch.exe"

[Setup]
AppId={{8F2A91E7-4B09-4C8B-B19C-3E8A44E19F01}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppPublisher={#MyAppPublisher}
AppPublisherURL={#MyAppURL}
AppSupportURL={#MyAppURL}
AppUpdatesURL={#MyAppURL}
DefaultDirName={autopf}\{#MyAppName}
DisableProgramGroupPage=yes
LicenseFile=..\..\docs\LICENSES.md
OutputDir=Output
OutputBaseFilename=SyncWatch-Setup-{#MyAppVersion}-win64
Compression=lzma
SolidCompression=yes
WizardStyle=modern
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
ChangesAssociations=yes
CloseApplications=yes
RestartApplications=yes

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked

[Files]
Source: "..\..\app\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs
Source: "..\..\docs\LICENSES.md"; DestDir: "{app}"; Flags: ignoreversion
Source: "MicrosoftEdgeWebview2Setup.exe"; DestDir: "{tmp}"; Flags: deleteafterinstall

[Icons]
Name: "{autoprograms}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"
Name: "{autodesktop}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; Tasks: desktopicon

[Registry]
; Register syncwatch://join/CODE custom URL protocol handler
Root: HKA; Subkey: "Software\Classes\syncwatch"; ValueType: string; ValueName: ""; ValueData: "URL:SyncWatch Room Protocol"; Flags: uninsdeletekey
Root: HKA; Subkey: "Software\Classes\syncwatch"; ValueType: string; ValueName: "URL Protocol"; ValueData: ""
Root: HKA; Subkey: "Software\Classes\syncwatch\shell\open\command"; ValueType: string; ValueName: ""; ValueData: """{app}\{#MyAppExeName}"" ""%1"""

[Run]
; Install Microsoft Edge WebView2 Runtime if not already present (Amendment 4)
Filename: "{tmp}\MicrosoftEdgeWebview2Setup.exe"; Parameters: "/silent /install"; StatusMsg: "Installing Microsoft Edge WebView2 Runtime (required for YouTube mode)..."; Flags: runhidden waituntilterminated skipifdoesntexist
Filename: "{app}\{#MyAppExeName}"; Description: "{cm:LaunchProgram,{#StringChange(MyAppName, '&', '&&')}}"; Flags: nowait postinstall skipifsilent
