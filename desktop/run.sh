#!/bin/sh
# Spuštění ze zdrojů (Linux/macOS): vytvoří .venv, doinstaluje závislosti a spustí Vertex 3D.
cd "$(dirname "$0")" || exit 1
[ -d .venv ] || python3 -m venv .venv || { echo "Chybí python3-venv (sudo apt install python3-venv)"; exit 1; }
.venv/bin/pip install -q -r requirements.txt || exit 1
exec .venv/bin/python -m cad3d "$@"
