# CAD3D – instalační soubory / install files

Tato větev se **generuje automaticky** (GitHub Actions, workflow `build` ve větvi `windows-app`) a obsahuje vždy jediný commit s čerstvě sestavenými balíčky. Zdrojový kód je ve větvích `main` / `ios-app` (macOS), `linux-app`, `windows-app`.
*This branch is generated automatically by GitHub Actions and holds freshly built packages in a single commit.*

| Soubor | Systém | Poznámka |
|---|---|---|
| `CAD3D-setup.exe` | Windows 10/11 | instalátor (bez práv správce); sestaveno a kouřově otestováno na Windows runneru |
| `CAD3D-windows.zip` | Windows 10/11 | přenosná verze, rozbal a spusť `CAD3D.exe` |
| `cad3d_1.0_all.deb` | Debian / Ubuntu | `sudo apt install ./cad3d_1.0_all.deb` (stáhne závislosti z internetu) |
| `CAD3D-linux.tar.gz` | Linux | zdroje + instalátor bez sudo: `./install-linux.sh` |
| `CAD3D-macOS.zip` | macOS 13+ (Apple Silicon) | podepsáno jen ad-hoc |

Soubory jsou nepodepsané: Windows SmartScreen zobrazí varování (*Další informace → Přesto spustit*), na macOS otevři přes pravé tlačítko → *Otevřít*.

Panel s Claude vyžaduje nainstalovaný a přihlášený [Claude Code](https://claude.ai/code) (`claude` v `PATH`).

## Linux bez .deb
```sh
tar xzf CAD3D-linux.tar.gz && cd CAD3D-linux
./install-linux.sh     # příkaz `cad3d` + položka v menu;  nebo jen ./run.sh bez instalace
```
