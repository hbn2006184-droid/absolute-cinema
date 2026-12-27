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
; The app started this itself to update, so it comes back by itself too.
Filename: "{app}\absolute_cinema.exe"; Flags: nowait; Check: Updating

[Messages]
ar.FinishedLabel=تم تنصيب [name]. بعد هاي المرة افتحه من الأيقونة على سطح المكتب، وما تحتاج هذا الملف بعد.

[Code]
function Updating(): Boolean;
begin
  Result := ExpandConstant('{param:UPDATE|0}') = '1';
end;

{ Opening this file again when the same version is already here opens the app instead of installing it once more. }
function InitializeSetup(): Boolean;
var
  Key, Installed, Folder, Exe: String;
  Code: Integer;
begin
  Result := True;
  if WizardSilent() then Exit;
  Key := 'Software\Microsoft\Windows\CurrentVersion\Uninstall\{6F0B0C1E-6B0B-4C55-9E43-2C1C9B7D0A41}_is1';
  if not RegQueryStringValue(HKCU, Key, 'DisplayVersion', Installed) then Exit;
  if not RegQueryStringValue(HKCU, Key, 'InstallLocation', Folder) then Exit;
  Exe := AddBackslash(Folder) + 'absolute_cinema.exe';
  if (Installed <> '{#Version}') or not FileExists(Exe) then Exit;
  if TaskDialogMsgBox('البرنامج منصّب عندك',
      'ما يحتاج تنصبه مرة ثانية. افتحه كل مرة من أيقونة Absolute Cinema على سطح المكتب.',
      mbInformation, MB_YESNO, ['افتح البرنامج', 'نصّبه من جديد'], 0) = IDYES then
  begin
    Exec(Exe, '', Folder, SW_SHOWNORMAL, ewNoWait, Code);
    Result := False;
  end;
end;
