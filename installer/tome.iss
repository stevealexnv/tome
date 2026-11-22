; Tome installer (Inno Setup 6). Build with installer\build.ps1, which makes
; the release build first and passes the version from pubspec.yaml.
;
; Per-user install (no admin prompt) into %LOCALAPPDATA%\Programs\Tome, like
; most tray apps. Settings and cached images in %APPDATA%\com.stevealex\tome
; are left alone on uninstall, so a reinstall keeps them.

#ifndef AppVersion
  #error Pass the version: ISCC /DAppVersion=0.1.0 tome.iss (installer\build.ps1 does this)
#endif

#define AppName "Tome"
#define AppExe "tome.exe"
#define Release "..\build\windows\x64\runner\Release"

[Setup]
; Never change AppId: Windows uses it to find this app for upgrades and uninstall.
AppId={{D772F63C-99BC-4606-8DD1-570BA0A09138}
AppName={#AppName}
AppVersion={#AppVersion}
AppVerName={#AppName} {#AppVersion}
AppPublisher=Tome
AppComments=Fast, offline Dota 2 reference. Not affiliated with Valve.
DefaultDirName={localappdata}\Programs\{#AppName}
DefaultGroupName={#AppName}
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0
OutputDir=Output
OutputBaseFilename=Tome-Setup-{#AppVersion}
SetupIconFile=..\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\{#AppExe}
UninstallDisplayName={#AppName}
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
; Tome's single-instance mutex (windows/runner/main.cpp). Setup and uninstall
; ask the user to quit Tome from the tray while it's running, instead of
; failing on files in use. Tome hides rather than closes when asked to close,
; so Windows' "close the app for me" can't do it.
AppMutex=TomeDota2CompanionSingleInstance
CloseApplications=no

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked

[Files]
Source: "{#Release}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\{#AppName}"; Filename: "{app}\{#AppExe}"
Name: "{autodesktop}\{#AppName}"; Filename: "{app}\{#AppExe}"; Tasks: desktopicon

[Run]
Filename: "{app}\{#AppExe}"; Description: "{cm:LaunchProgram,{#AppName}}"; Flags: nowait postinstall skipifsilent

[Registry]
; Remove the "Start with Windows" entry on uninstall (Tome creates it from
; Settings or the tray, under the name "tome"). ValueType none: nothing is
; written at install.
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\Run"; ValueName: "tome"; ValueType: none; Flags: uninsdeletevalue dontcreatekey
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\Explorer\StartupApproved\Run"; ValueName: "tome"; ValueType: none; Flags: uninsdeletevalue dontcreatekey
