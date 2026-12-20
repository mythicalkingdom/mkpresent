; Inno Setup 6 script for mkpresent.
; Build it with `make installer` on Linux (cross compiler and wine, see installer/README.md) or installer\build-installer.bat.

#ifndef MyVersion
  #define MyVersion "0.0.0"
#endif
#define MyName "mkpresent"
#define MyExe "mkpresent.exe"

#if !FileExists(SourcePath + "..\build\" + MyExe)
  #error "..\build\mkpresent.exe is missing: build the 64 bit exe first (make win)."
#endif

[Setup]
; the id marks this program for upgrades and the uninstaller: never change it
AppId={{6E1B9D52-3C74-4A0F-9B85-C2D7F10A4E63}
AppName={#MyName}
AppVersion={#MyVersion}
AppVerName={#MyName} {#MyVersion}
AppPublisher=mkpresent
AppPublisherURL=https://github.com/mythicalkingdom/mkpresent
AppSupportURL=https://github.com/mythicalkingdom/mkpresent/issues
AppUpdatesURL=https://github.com/mythicalkingdom/mkpresent/releases
DefaultDirName={autopf}\{#MyName}
DefaultGroupName={#MyName}
DisableProgramGroupPage=yes
LicenseFile=..\LICENSE
OutputDir=Output
OutputBaseFilename=mkpresent-{#MyVersion}-setup
SetupIconFile=..\gui\mkpresent.ico
UninstallDisplayIcon={app}\{#MyExe}
Compression=lzma2
SolidCompression=yes
WizardStyle=modern
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
; a per user install by default (no administrator needed); the dialog lets the user choose all users
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "Create a &desktop shortcut"; Flags: unchecked
Name: "odpassoc"; Description: "Open .&odt files with {#MyName}"; Flags: unchecked

[Files]
Source: "..\build\{#MyExe}"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\README.md"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\LICENSE"; DestDir: "{app}"; Flags: ignoreversion

[Icons]
Name: "{autoprograms}\{#MyName}"; Filename: "{app}\{#MyExe}"
Name: "{autodesktop}\{#MyName}"; Filename: "{app}\{#MyExe}"; Tasks: desktopicon

; offered as an extra way to open .odp files (listed under Open with), not as the default program
[Registry]
Root: HKA; Subkey: "Software\Classes\Applications\{#MyExe}\shell\open\command"; ValueType: string; ValueData: """{app}\{#MyExe}"" ""%1"""; Tasks: odpassoc; Flags: uninsdeletekey
Root: HKA; Subkey: "Software\Classes\.odp\OpenWithList\{#MyExe}"; ValueType: none; Tasks: odpassoc; Flags: uninsdeletekey

[Run]
Filename: "{app}\{#MyExe}"; Description: "Start {#MyName}"; Flags: nowait postinstall skipifsilent
