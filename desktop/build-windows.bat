@echo off
rem Sestaveni samostatneho Vertex3D.exe (Windows 10/11). Vystup: dist\Vertex3D\Vertex3D.exe
cd /d "%~dp0"
py -3 -m venv .venv-build || python -m venv .venv-build
.venv-build\Scripts\pip install -q -r requirements.txt pyinstaller || exit /b 1
.venv-build\Scripts\pyinstaller --noconfirm --windowed --name Vertex3D --icon ..\assets\icon.ico --collect-all manifold3d --add-data "cad3d\strings.json;cad3d" --add-data "cad3d\assets;cad3d\assets" run_cad3d.py || exit /b 1
echo Hotovo: dist\Vertex3D\Vertex3D.exe
