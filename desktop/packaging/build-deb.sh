#!/bin/sh
# Sestaví cad3d_1.0_all.deb (Debian/Ubuntu). Při instalaci (postinst) si balíček sám vytvoří venv a stáhne závislosti (potřebuje internet).
# Vyzkoušeno na Debianu 13 (sestavení; instalace dpkg -i vyžaduje sudo a internet).
set -e
cd "$(dirname "$0")/.."; V=1.0; B=build/deb; rm -rf "$B"; mkdir -p "$B/DEBIAN" "$B/opt/cad3d" "$B/usr/bin" "$B/usr/share/applications" "$B/usr/share/icons/hicolor/scalable/apps"
cp -r cad3d requirements.txt "$B/opt/cad3d/"; find "$B" -name __pycache__ -prune -exec rm -rf {} +
cp packaging/cad3d.svg "$B/usr/share/icons/hicolor/scalable/apps/cad3d.svg"
printf '#!/bin/sh\ncd /opt/cad3d && exec /opt/cad3d/.venv/bin/python -m cad3d "$@"\n' > "$B/usr/bin/cad3d"; chmod 755 "$B/usr/bin/cad3d"
printf '[Desktop Entry]\nType=Application\nName=Vertex 3D\nComment=3D modeller with Claude\nExec=/usr/bin/cad3d\nIcon=cad3d\nCategories=Graphics;3DGraphics;Engineering;\nTerminal=false\n' > "$B/usr/share/applications/cad3d.desktop"
cat > "$B/DEBIAN/control" <<EOT
Package: cad3d
Version: $V
Section: graphics
Priority: optional
Architecture: all
Depends: python3, python3-venv, python3-pip, libgl1, libxkbcommon-x11-0, libxcb-cursor0
Maintainer: Vertex 3D <cad3d@localhost>
Description: 3D modeller (Tinkercad-like) with Claude side panel
EOT
printf '#!/bin/sh\nset -e\npython3 -m venv /opt/cad3d/.venv\n/opt/cad3d/.venv/bin/pip install -q -r /opt/cad3d/requirements.txt\n' > "$B/DEBIAN/postinst"; chmod 755 "$B/DEBIAN/postinst"
printf '#!/bin/sh\nrm -rf /opt/cad3d/.venv\n' > "$B/DEBIAN/prerm"; chmod 755 "$B/DEBIAN/prerm"
dpkg-deb --root-owner-group --build "$B" "build/cad3d_${V}_all.deb"; echo "build/cad3d_${V}_all.deb"
