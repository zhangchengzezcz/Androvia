; SPDX-License-Identifier: GPL-2.0-or-later
#ifndef ReleaseVersion
#error ReleaseVersion is required
#endif
[Setup]
AppId=Androvia.Link
AppName=Androvia Link
AppVersion={#ReleaseVersion}
VersionInfoVersion={#ReleaseVersion}.0
DefaultDirName={localappdata}\Programs\Androvia Link
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0.22000
DisableProgramGroupPage=yes
SetupIconFile=Androvia.ico
UninstallDisplayIcon={app}\Androvia Link.exe
OutputDir=..\dist
OutputBaseFilename=Androvia-Link-{#ReleaseVersion}-Windows-x64
Compression=lzma2
SolidCompression=yes
WizardStyle=modern

[Files]
Source: "..\dist\Androvia Link.exe"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\dist\androvia-engine.exe"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\dist\README.txt"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\dist\LICENSE"; DestDir: "{app}"; Flags: ignoreversion
Source: "..\dist\NOTICES.txt"; DestDir: "{app}"; Flags: ignoreversion

[Icons]
Name: "{autoprograms}\Androvia Link"; Filename: "{app}\Androvia Link.exe"

[Run]
Filename: "{app}\Androvia Link.exe"; Description: "Launch Androvia Link"; Flags: nowait postinstall skipifsilent
