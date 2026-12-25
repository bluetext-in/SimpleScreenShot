; Inno Setup script for the direct-download installer (no admin rights needed: installs for the current user).
; The build workflow runs:
;   ISCC.exe /DAppVersion=1.3.0 /DArch=x64 /DSourceDir=..\out\x64 /DOutputDir=..\dist SimpleScreenShot.iss
; SourceDir is the folder from "dotnet publish" (self-contained, so nothing else needs installing).

#ifndef AppVersion
  #define AppVersion "1.2.0"
#endif
#ifndef Arch
  #define Arch "x64"
#endif
#ifndef SourceDir
  #define SourceDir "..\out\" + Arch
#endif
#ifndef OutputDir
  #define OutputDir "..\dist"
#endif

[Setup]
AppId={{9C1B7F3E-6A2D-4C8B-9E51-3F0D2B7A8C64}
AppName=SimpleScreenShot
AppVersion={#AppVersion}
AppVerName=SimpleScreenShot {#AppVersion}
AppPublisher=BlueTEXT
AppPublisherURL=https://bluetext.in
AppSupportURL=https://github.com/bluetext-in/SimpleScreenShot
AppUpdatesURL=https://github.com/bluetext-in/SimpleScreenShot/releases
AppCopyright=Copyright (c) 2026 Tulsiram Methre
VersionInfoVersion={#AppVersion}
DefaultDirName={localappdata}\Programs\SimpleScreenShot
DisableProgramGroupPage=yes
DisableDirPage=auto
PrivilegesRequired=lowest
OutputDir={#OutputDir}
OutputBaseFilename=SimpleScreenShot-{#AppVersion}-Windows-{#Arch}-Setup
SetupIconFile=..\src\SimpleScreenShot.App\Assets\AppIcon.ico
UninstallDisplayIcon={app}\SimpleScreenShot.exe
UninstallDisplayName=SimpleScreenShot
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
ArchitecturesAllowed={#Arch}
ArchitecturesInstallIn64BitMode={#Arch}
MinVersion=10.0.17763
; Ask a running copy to close before updating (the app holds this mutex while it runs).
AppMutex=BlueTEXT.SimpleScreenShot
CloseApplications=yes
RestartApplications=no

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked

[Files]
Source: "{#SourceDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\SimpleScreenShot"; Filename: "{app}\SimpleScreenShot.exe"
Name: "{autodesktop}\SimpleScreenShot"; Filename: "{app}\SimpleScreenShot.exe"; Tasks: desktopicon

[Registry]
; Remove the "launch at login" entry the app may have added (Settings, General) when uninstalling.
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\Run"; ValueName: "SimpleScreenShot"; Flags: uninsdeletevalue dontcreatekey

[Run]
Filename: "{app}\SimpleScreenShot.exe"; Description: "{cm:LaunchProgram,SimpleScreenShot}"; Flags: nowait postinstall skipifsilent
