#ifndef AppVersion
  #define AppVersion "3.10.3"
#endif
#ifndef SourceDir
  #define SourceDir "..\..\build\windows\x64\runner\Release"
#endif
#ifndef OutputDir
  #define OutputDir "..\..\build\release_assets"
#endif

[Setup]
AppId=VYRO.Desktop.App
AppName=VYRO
AppVersion={#AppVersion}
AppPublisher=VYRO
AppPublisherURL=https://thewiche.github.io/vyro/
AppSupportURL=https://github.com/TheWiche/vyro/issues
AppUpdatesURL=https://thewiche.github.io/vyro/
AppCopyright=Copyright (C) 2026 VYRO. All rights reserved.
; Same identity as the app's own version resource (windows/runner/Runner.rc):
; a consistent, complete publisher block is what SmartScreen and antivirus
; heuristics look at when there is no code-signing certificate.
VersionInfoCompany=VYRO
VersionInfoDescription=VYRO Setup
VersionInfoProductName=VYRO
VersionInfoVersion={#AppVersion}.0
VersionInfoProductVersion={#AppVersion}.0
VersionInfoCopyright=Copyright (C) 2026 VYRO. All rights reserved.
DefaultDirName={localappdata}\Programs\VYRO
DefaultGroupName=VYRO
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog
OutputDir={#OutputDir}
OutputBaseFilename=vyro_v{#AppVersion}_windows_x64_setup
SetupIconFile=..\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\VYRO.exe
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern dark windows11
CloseApplications=yes
RestartApplications=yes
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible

[Languages]
Name: "spanish"; MessagesFile: "compiler:Languages\Spanish.isl"
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"

[Files]
Source: "{#SourceDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{group}\VYRO"; Filename: "{app}\VYRO.exe"
Name: "{group}\{cm:UninstallProgram,VYRO}"; Filename: "{uninstallexe}"
Name: "{autodesktop}\VYRO"; Filename: "{app}\VYRO.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\VYRO.exe"; Description: "{cm:LaunchProgram,VYRO}"; Flags: nowait postinstall skipifsilent
