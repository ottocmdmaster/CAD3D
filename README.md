# CAD3D

Nativní 3D modelář (jako Tinkercad) s Claude v bočním panelu. / Native 3D modeller (Tinkercad-like) with Claude in a side panel.

- **macOS**: Swift + SceneKit (`swift build -c release`), vlastní BSP CSG, HTTP API na `127.0.0.1:7733`, příkaz `c3d`.
- Claude běží přes `claude` CLI (žádný API klíč), model ovládá příkazem `~/.cad3d/bin/c3d`.
- Formát projektu `.cad3D` (JSON): scéna, díry, skupiny, kroky zpět, historie chatu.
- 18 jazyků (menu Jazyk / Language, výběr při prvním spuštění).
- Knihovna STL: `~/Documents/cad3D`.
