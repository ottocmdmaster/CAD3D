@echo off
rem Spusteni ze zdroju (Windows): vytvori .venv, doinstaluje zavislosti a spusti Vertex 3D.
cd /d "%~dp0"
if not exist .venv ( py -3 -m venv .venv || python -m venv .venv )
.venv\Scripts\pip install -q -r requirements.txt || exit /b 1
.venv\Scripts\python -m cad3d %*
