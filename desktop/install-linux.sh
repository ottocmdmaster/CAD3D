#!/bin/sh
# Instalace pro uživatele (bez sudo): ~/.local/share/cad3d + příkaz cad3d + položka v menu aplikací.
set -e
SRC="$(cd "$(dirname "$0")" && pwd)"; DST="$HOME/.local/share/cad3d"
mkdir -p "$DST" "$HOME/.local/bin" "$HOME/.local/share/applications" "$HOME/.local/share/icons/hicolor/scalable/apps"
cp -r "$SRC/cad3d" "$SRC/requirements.txt" "$DST/"
python3 -m venv "$DST/.venv" || { echo "Chybí python3-venv: sudo apt install python3-venv"; exit 1; }
"$DST/.venv/bin/pip" install -q -r "$DST/requirements.txt"
cat > "$HOME/.local/bin/cad3d" <<EOT
#!/bin/sh
cd "$DST" && exec "$DST/.venv/bin/python" -m cad3d "\$@"
EOT
chmod +x "$HOME/.local/bin/cad3d"
cp "$SRC/packaging/cad3d.svg" "$HOME/.local/share/icons/hicolor/scalable/apps/cad3d.svg"
cat > "$HOME/.local/share/applications/cad3d.desktop" <<EOT
[Desktop Entry]
Type=Application
Name=Vertex 3D
Comment=3D modeller with Claude
Exec=$HOME/.local/bin/cad3d
Icon=cad3d
Categories=Graphics;3DGraphics;Engineering;
Terminal=false
EOT
echo "Hotovo. Spusť příkazem 'cad3d' nebo z menu aplikací (Vertex 3D). Claude panel vyžaduje nainstalované 'claude' CLI."
