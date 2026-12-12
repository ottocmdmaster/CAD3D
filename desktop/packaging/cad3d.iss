; Inno Setup – instalátor Vertex 3D pro Windows (bez práv správce, instaluje do profilu uživatele)
[Setup]
AppName=Vertex 3D
AppVersion=1.0
DefaultDirName={autopf}\Vertex 3D
DefaultGroupName=Vertex 3D
PrivilegesRequired=lowest
OutputDir=..\dist-installer
OutputBaseFilename=Vertex3D-setup
Compression=lzma2
SolidCompression=yes
ArchitecturesInstallIn64BitMode=x64compatible
UninstallDisplayIcon={app}\Vertex3D.exe
SetupIconFile=..\..\assets\icon.ico
[Tasks]
Name: "desktopicon"; Description: "Ikona na ploše / Desktop icon"; GroupDescription: "Ikony:"
[Files]
Source: "..\dist\Vertex3D\*"; DestDir: "{app}"; Flags: recursesubdirs ignoreversion
[Icons]
Name: "{group}\Vertex 3D"; Filename: "{app}\Vertex3D.exe"
Name: "{autodesktop}\Vertex 3D"; Filename: "{app}\Vertex3D.exe"; Tasks: desktopicon
[Run]
Filename: "{app}\Vertex3D.exe"; Description: "Spustit Vertex 3D"; Flags: postinstall nowait skipifsilent
