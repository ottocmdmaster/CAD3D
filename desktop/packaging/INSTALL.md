# Vertex 3D – instalační soubory / install files

Tato větev se **generuje automaticky** (GitHub Actions, workflow `build` ve větvi `windows-app`) a obsahuje vždy jediný commit s čerstvě sestavenými balíčky. Zdrojový kód je ve větvích `main` / `ios-app` (macOS), `linux-app`, `windows-app`.
*This branch is generated automatically by GitHub Actions and holds freshly built packages in a single commit.*

| Soubor | Systém | Poznámka |
|---|---|---|
| `Vertex3D-setup.exe` | Windows 10/11 | instalátor (bez práv správce); sestaveno a kouřově otestováno na Windows runneru |
| `Vertex3D-windows.zip` | Windows 10/11 | přenosná verze, rozbal a spusť `Vertex3D.exe` |
| `cad3d_1.0_all.deb` | Debian / Ubuntu | `sudo apt install ./cad3d_1.0_all.deb` (stáhne závislosti z internetu) |
| `Vertex3D-linux.tar.gz` | Linux | zdroje + instalátor bez sudo: `./install-linux.sh` |
| `Vertex3D-macOS.zip` | macOS 13+ (Apple Silicon) | podepsáno jen ad-hoc |

Soubory jsou nepodepsané: Windows SmartScreen zobrazí varování (*Další informace → Přesto spustit*), na macOS otevři přes pravé tlačítko → *Otevřít*.

Panel s Claude vyžaduje nainstalovaný a přihlášený [Claude Code](https://claude.ai/code) (`claude` v `PATH`).

## Linux bez .deb
```sh
tar xzf Vertex3D-linux.tar.gz && cd Vertex3D-linux
./install-linux.sh     # příkaz `cad3d` + položka v menu;  nebo jen ./run.sh bez instalace
```

# Instalace přes apt a brew

Repozitář je soukromý, takže balíčky se stahují s tvým přihlášením přes [GitHub CLI](https://cli.github.com/) (`gh auth login`, jednou). Hotové balíčky vždy čerstvě sestavuje GitHub Actions do větve `install-files`.

### apt (Debian / Ubuntu)

```sh
gh api -H "Accept: application/vnd.github.raw" \
  "repos/ottocmdmaster/CAD3D/contents/cad3d_1.0_all.deb?ref=install-files" > cad3d.deb
sudo apt install ./cad3d.deb      # apt sám doinstaluje závislosti (python3-venv, …)
cad3d                             # spuštění (nebo z menu aplikací)
```

Při instalaci si balíček sám vytvoří virtuální prostředí v `/opt/cad3d` a stáhne PySide6, manifold3d a numpy, takže potřebuje internet. Aktualizace: stáhni nový `.deb` a spusť `sudo apt install ./cad3d.deb` znovu. Odinstalace: `sudo apt remove cad3d`.

Skutečný apt repozitář (`apt install cad3d` bez stahování souboru) zatím není: u soukromého repa by apt potřeboval přihlášení. Kdyby repo bylo veřejné, stačilo by `curl -LO https://github.com/ottocmdmaster/CAD3D/raw/install-files/cad3d_1.0_all.deb`.

### brew (macOS)

```sh
export HOMEBREW_GITHUB_API_TOKEN=$(gh auth token)   # token pro stažení ze soukromého repa
brew tap ottocmdmaster/cad3d git@github.com:ottocmdmaster/CAD3D.git
brew trust ottocmdmaster/cad3d                       # Homebrew 7 vyžaduje důvěru k cizímu tapu
brew install --cask ottocmdmaster/cad3d/cad3d        # nainstaluje Vertex3D.app do Aplikací
```

Potřebuješ SSH klíč s přístupem k repu (tap se klonuje přes `git@github.com`; klon má ~110 MB, protože repo obsahuje i větev s instalátory). Token je potřeba jen při instalaci. Aktualizace: `brew reinstall --cask cad3d` (token musí být nastavený). Odinstalace: `brew uninstall --cask cad3d` (s `--zap` smaže i `~/.cad3d`). Postup jsem vyzkoušel (tap, trust, instalace, odinstalace).


# Install with apt and brew

The repository is private, so packages are downloaded with your login through the [GitHub CLI](https://cli.github.com/) (`gh auth login`, once). GitHub Actions rebuilds the packages into the `install-files` branch on every build.

### apt (Debian / Ubuntu)

```sh
gh api -H "Accept: application/vnd.github.raw" \
  "repos/ottocmdmaster/CAD3D/contents/cad3d_1.0_all.deb?ref=install-files" > cad3d.deb
sudo apt install ./cad3d.deb      # apt pulls in the dependencies itself (python3-venv, …)
cad3d                             # run it (or from the applications menu)
```

On install the package creates a virtual environment in `/opt/cad3d` and downloads PySide6, manifold3d and numpy, so it needs internet access. To update, download the new `.deb` and run `sudo apt install ./cad3d.deb` again. To remove: `sudo apt remove cad3d`.

There is no real apt repository yet (`apt install cad3d` without downloading a file): for a private repo apt would need credentials. If the repo were public, a plain `curl -LO https://github.com/ottocmdmaster/CAD3D/raw/install-files/cad3d_1.0_all.deb` would do.

### brew (macOS)

```sh
export HOMEBREW_GITHUB_API_TOKEN=$(gh auth token)   # token for downloading from the private repo
brew tap ottocmdmaster/cad3d git@github.com:ottocmdmaster/CAD3D.git
brew trust ottocmdmaster/cad3d                       # Homebrew 7 asks you to trust third-party taps
brew install --cask ottocmdmaster/cad3d/cad3d        # installs Vertex3D.app into Applications
```

You need an SSH key with access to the repo (the tap is cloned over `git@github.com`; the clone is ~110 MB because the repo also holds the installers branch). The token is only needed at install time. To update: `brew reinstall --cask cad3d` (with the token set). To remove: `brew uninstall --cask cad3d` (add `--zap` to also delete `~/.cad3d`). I tested this procedure (tap, trust, install, uninstall).

