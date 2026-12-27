; Builds one installer file. Run: iscc /DVersion=0.4.0 installer\setup.iss
#ifndef Version
  #define Version "0.0.0"
#endif
#define Built "..\build\windows\x64\runner\Release"

[Setup]
; Names the installed app to Windows. Never change it, or updates would install beside the old copy.
AppId={{6F0B0C1E-6B0B-4C55-9E43-2C1C9B7D0A41}
AppName=Absolute Cinema
AppVersion={#Version}
AppPublisher=HBN
VersionInfoVersion={#Version}
DefaultDirName={autopf}\Absolute Cinema
DefaultGroupName=Absolute Cinema
DisableProgramGroupPage=yes
DisableDirPage=yes
; Installs for this user only, so Windows does not ask for an administrator.
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0
OutputDir=..\build\installer
OutputBaseFilename=AbsoluteCinema-Setup
SetupIconFile=..\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\absolute_cinema.exe
Compression=lzma2/ultra64
SolidCompression=yes
WizardStyle=modern
CloseApplications=yes
RestartApplications=no
LanguageDetectionMethod=none
ShowLanguageDialog=no

[Languages]
Name: "ar"; MessagesFile: "compiler:Languages\Arabic.isl"

[InstallDelete]
; Files a newer version no longer has must not stay behind. The library and login live elsewhere.
Type: filesandordirs; Name: "{app}\data"

[Files]
Source: "{#Built}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\Absolute Cinema"; Filename: "{app}\absolute_cinema.exe"
Name: "{autodesktop}\Absolute Cinema"; Filename: "{app}\absolute_cinema.exe"

[Run]
Filename: "{app}\absolute_cinema.exe"; Description: "{cm:LaunchProgram,Absolute Cinema}"; Flags: nowait postinstall skipifsilent
