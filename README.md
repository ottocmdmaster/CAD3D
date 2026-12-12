<p align="center"><img src="assets/icon.png" width="128" alt="Vertex 3D logo"></p>

# Vertex 3D

3D modelář ve stylu Tinkercadu, ve kterém je **Claude přímo v bočním panelu**: napíšeš, co má postavit, a Claude model vyrobí, prohlédne si ho na screenshotu a opraví.
*A Tinkercad-style 3D modeller with **Claude built into a side panel**: say what to build, Claude builds it, looks at a screenshot and fixes it.*

Claude běží přes příkazový řádek **`claude` CLI** (tvoje přihlášení, žádný API klíč) a appku ovládá příkazem `c3d` přes **soukromý socket** (žádný localhost ani síťový port, appka je čistě lokální).

## Verze / Versions

| Platforma | Větev | Technologie | Stav |
|---|---|---|---|
| macOS (Swift, nativní) | [`ios-app`](https://github.com/ottocmdmaster/CAD3D/tree/ios-app) (kopie `main`) | Swift 5.10, SwiftUI, SceneKit, vlastní BSP CSG | funguje, vyzkoušeno |
| Linux | [`linux-app`](https://github.com/ottocmdmaster/CAD3D/tree/linux-app) | Python 3.10+, Qt (PySide6), manifold3d | sestaveno a kouřově otestováno na Debianu 13 a v CI (ruční klikání na Linuxu zatím ne) |
| Windows | [`windows-app`](https://github.com/ottocmdmaster/CAD3D/tree/windows-app) | totéž co Linux (`desktop/`) + PyInstaller, instalátor Inno Setup | sestaveno a kouřově otestováno v CI (na skutečném PC zatím ne) |
| Instalátory | [`install-files`](https://github.com/ottocmdmaster/CAD3D/tree/install-files) | generuje GitHub Actions | `Vertex3D-setup.exe`, `.deb`, macOS `.zip`, … |

Větev `ios-app` obsahuje appku pro Apple počítače (macOS); jméno větve je historické. Linux a Windows sdílejí jeden kód ve složce `desktop/`.

## Co umí

- **Tvary:** box, koule, válec, kužel, torus, jehlan, klín, 3D text.
- **Díry:** tvar označený jako díra se odečte od překrývajících se těles.
- **Booleany:** sjednocení, odečtení, průnik.
- **Skupiny:** sjednotí tvary do jednoho; každý člen si drží svou barvu, díry se odečtou; jde je zase rozdělit.
- **Ovládání myší:** tažením se otáčí kamera, pravé tlačítko/kolečko posouvá a přibližuje, klik vybírá, tažení vybraného tvaru ho posouvá po podložce (s Option/Alt nahoru a dolů).
- **Inspektor:** pozice, rozměry, rotace, barva, díra.
- **Undo/redo**, duplikování, mazání.
- **Knihovna STL:** tlačítko `STL` vlevo nahoře otevře seznam souborů ze složky `~/Documents/cad3D` s náhledy; klik vloží model do scény.
- **Export:** STL (binární) a OBJ.
- **Formát projektu `.cad3D`:** JSON s celou scénou (včetně děr a skupin), historií kroků zpět/vpřed, konverzací s Claude a nastavením. Scéna se ukládá automaticky (`~/.cad3d/autosave.cad3D`) a po spuštění se obnoví i s chatem. Formát je shodný na všech platformách.
- **18 jazyků:** čeština, English, Deutsch, Français, Español, Italiano, Polski, Slovenčina, Português, Nederlands, Русский, Українська, 日本語, 中文, 한국어, Türkçe, Svenska, Magyar. Jazyk se volí v menu *Jazyk / Language*, při prvním spuštění se appka zeptá. Claude odpovídá ve zvoleném jazyce.

## Claude v panelu

Panel spouští `claude -p … --output-format stream-json` v pracovní složce `~/.cad3d/ws`, kde appka při každé zprávě vygeneruje `CLAUDE.md` s popisem API. Claude smí použít jen příkaz `c3d` a nástroj `Read` (pro prohlížení screenshotů). Konverzace se ukládá a navazuje (`--resume`).

Požadavek: nainstalované a přihlášené [Claude Code](https://claude.ai/code) (`claude` v `PATH`).

### Příkaz `c3d` a ovládání appky

Appka **nepoužívá žádný síťový port ani localhost**. Ovládá se přes soukromý kanál, který vidí jen tvůj uživatel:

- macOS a Linux: Unix socket `~/.cad3d/cad3d.sock` (oprávnění `0600`, složka `0700`),
- Windows: pojmenovaná roura `\\.\pipe\cad3d-<uživatel>` (přístup jen pro tvého uživatele).

Protokol je jednoduchý: pošleš **jeden JSON na řádek** a dostaneš **jednu JSON odpověď na řádek**. Prohlížeč ani jiný počítač se k němu nedostanou. Z terminálu:

```sh
~/.cad3d/bin/c3d '{"op":"add","kind":"box","size":[40,40,10],"color":"#8B5A2B"}'
~/.cad3d/bin/c3d list
~/.cad3d/bin/c3d shot /tmp/model.png iso     # screenshot (kamera se sama vycentruje)
```

(V Linux/Windows verzi je totéž `cad3d --cli …`.) Souřadnice jsou v mm, osa Z směřuje nahoru, `position` je střed základny a spodek tvaru.

| `op` | parametry |
|---|---|
| `add` | `kind` (box, sphere, cylinder, cone, torus, pyramid, wedge, text), `name`, `position`, `size`, `rotation`, `color`, `hole`, `text`, `sides` |
| `update` | `id` + libovolná z polí výše |
| `delete`, `duplicate`, `select` | `id` / `ids` |
| `group`, `ungroup` | `ids`, `name`, `color` / `id` |
| `boolean` | `type` (union, subtract, intersect), `ids` (první minus ostatní) |
| `camera` | `preset` (iso, front, right, left, back, top) |
| `screenshot` | `path` (uloží PNG aktuálního pohledu) |
| `import`, `export` | `path`, `scale`, `position` / `format` (stl, obj), `path` |
| `save`, `load` | `path` (`.cad3D`) |
| `clear`, `undo`, `redo`, `list` | |

Více příkazů najednou: `{"ops":[{…},{…}]}`.

## Instalace přes apt a brew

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

## Instalace a spuštění

### macOS

```sh
swift build -c release        # binárka v .build/release/CAD3D
```

Chceš-li `.app`, zabal binárku do `Vertex3D.app/Contents/MacOS/` s `Info.plist` a podepiš ad-hoc: `codesign --force --sign - Vertex3D.app`. Při blokaci Gatekeeperem otevři přes pravé tlačítko → Otevřít.

### Linux (`linux-app`, složka `desktop/`)

```sh
cd desktop
./run.sh                      # vytvoří .venv, doinstaluje závislosti a spustí
./install-linux.sh            # nebo trvalá instalace bez sudo (příkaz `cad3d` + položka v menu)
packaging/build-deb.sh        # nebo balíček .deb (Debian/Ubuntu)
```

Potřebuje Python 3.10+ a `python3-venv`. Viewport je softwarový (QPainter), takže nepotřebuje OpenGL.

### Windows (`windows-app`, složka `desktop/`)

```bat
cd desktop
run.bat                       & rem ze zdrojů
build-windows.bat             & rem samostatný dist\Vertex3D\Vertex3D.exe (PyInstaller)
```

## Struktura

```
Sources/CAD3D/      macOS appka (Swift): Model, Geometry (BSP CSG), Viewport, API, ChatPanel, Library, Project, Lang/Strings
desktop/cad3d/      Linux/Windows appka (Python): core (model+geometrie), viewport, app (Qt UI), chat, api (socket/roura), commands, i18n
desktop/tests/      kouřový test (spustí appku offscreen a ovládá ji přes soukromý socket)
assets/             logo a ikony (svg, png, icns, ico)
Casks/              Homebrew cask (tap)
.github/workflows/  sestavení všech instalátorů + testy (větev windows-app)
```

## Omezení

- Skupina má při exportu do STL jedno sjednocené těleso; barvy se do STL nepřenášejí.
- Barevné díly skupiny: při překrytí vyhrává později vybrané těleso; vnořená skupina se bere jako jedna barva.
- Desktop verze kreslí softwarově (stovky až nízké tisíce trojúhelníků plynule, velmi složité modely zpomalí).
- Linux a Windows verze nebyly zkoušeny na cílových systémech, jen na macOS (offscreen).

---

## English summary

Vertex 3D is a Tinkercad-style 3D modeller with a Claude side panel. Claude runs through the `claude` CLI (no API key) and drives the app over a private Unix socket / named pipe (no localhost, no network port) with the `c3d` command. Shapes, holes, booleans, colour-preserving groups, 3D text, STL library, undo/redo, `.cad3D` project files, 18 UI languages. macOS: Swift (`swift build -c release`); Linux/Windows: Python + Qt in `desktop/`; installers are built by GitHub Actions into the `install-files` branch.
