; Inno Setup – instalátor CAD3D pro Windows (bez práv správce, instaluje do profilu uživatele)
[Setup]
AppName=CAD3D
AppVersion=1.0
DefaultDirName={autopf}\CAD3D
DefaultGroupName=CAD3D
PrivilegesRequired=lowest
OutputDir=..\dist-installer
OutputBaseFilename=CAD3D-setup
Compression=lzma2
SolidCompression=yes
ArchitecturesInstallIn64BitMode=x64compatible
UninstallDisplayIcon={app}\CAD3D.exe
SetupIconFile=..\..\assets\icon.ico
[Tasks]
Name: "desktopicon"; Description: "Ikona na ploše / Desktop icon"; GroupDescription: "Ikony:"
[Files]
Source: "..\dist\CAD3D\*"; DestDir: "{app}"; Flags: recursesubdirs ignoreversion
[Icons]
Name: "{group}\CAD3D"; Filename: "{app}\CAD3D.exe"
Name: "{autodesktop}\CAD3D"; Filename: "{app}\CAD3D.exe"; Tasks: desktopicon
[Run]
Filename: "{app}\CAD3D.exe"; Description: "Spustit CAD3D"; Flags: postinstall nowait skipifsilent
