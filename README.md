<p align="center"><img src="assets/icon.png" width="128" alt="Vertex 3D logo"></p>

# Vertex 3D

**Česky** · [English](README.en.md)

3D modelář ve stylu Tinkercadu, ve kterém je **Claude přímo v bočním panelu**: napíšeš, co má postavit, a Claude model vyrobí, prohlédne si ho na screenshotu a opraví.
*A Tinkercad-style 3D modeller with **Claude built into a side panel**: say what to build, Claude builds it, looks at a screenshot and fixes it.*

Claude běží přes příkazový řádek **`claude` CLI** (tvoje přihlášení, žádný API klíč) a appku ovládá příkazem `c3d` přes **soukromý socket** (žádný localhost ani síťový port, appka je čistě lokální).

## Verze / Versions

| Platforma | Větev | Technologie | Stav |
|---|---|---|---|
| macOS (Swift, nativní) | [`ios-app`](https://github.com/ottocmdmaster/CAD3D/tree/ios-app) (kopie `main`) | Swift 5.10, SwiftUI, SceneKit, vlastní BSP CSG | funguje, vyzkoušeno |
| Linux | [`linux-app`](https://github.com/ottocmdmaster/CAD3D/tree/linux-app) | Python 3.10+, Qt (PySide6), manifold3d | sestaveno a kouřově otestováno na Debianu 13 a v CI (ruční klikání na Linuxu zatím ne) |
| Windows | [`windows-app`](https://github.com/ottocmdmaster/CAD3D/tree/windows-app) | totéž co Linux (`desktop/`) + PyInstaller, instalátor Inno Setup | sestaveno a kouřově otestováno v CI (na skutečném PC zatím ne) |
| iPhone + iPad | [`ios-app-mobile`](https://github.com/ottocmdmaster/CAD3D/tree/ios-app-mobile) | Swift, SwiftUI, SceneKit (sdílí model a geometrii s macOS), Xcode projekt z `ios/project.yml` | sestaveno a spuštěno v simulátoru, na skutečném zařízení zatím ne |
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
- **Knihovna STL:** tlačítko `STL` vlevo nahoře otevře seznam souborů ze složky `~/Documents/Vertex3D` s náhledy; klik vloží model do scény.
- **Export:** STL (binární) a OBJ.
- **Formát projektu `.vertex3D`:** JSON s celou scénou (včetně děr a skupin), historií kroků zpět/vpřed, konverzací s Claude a nastavením. Scéna se ukládá automaticky (`~/.vertex3d/autosave.vertex3D`) a po spuštění se obnoví i s chatem. Formát je shodný na všech platformách.
- **18 jazyků:** čeština, English, Deutsch, Français, Español, Italiano, Polski, Slovenčina, Português, Nederlands, Русский, Українська, 日本語, 中文, 한국어, Türkçe, Svenska, Magyar. Jazyk se volí v menu *Jazyk / Language*, při prvním spuštění se appka zeptá. Claude odpovídá ve zvoleném jazyce.

## Claude v panelu

Panel spouští `claude -p … --output-format stream-json` v pracovní složce `~/.vertex3d/ws`, kde appka při každé zprávě vygeneruje `CLAUDE.md` s popisem API. Claude smí použít jen příkaz `c3d` a nástroj `Read` (pro prohlížení screenshotů). Konverzace se ukládá a navazuje (`--resume`).

Požadavek: nainstalované a přihlášené [Claude Code](https://claude.ai/code) (`claude` v `PATH`).

### Příkaz `c3d` a ovládání appky

Appka **nepoužívá žádný síťový port ani localhost**. Ovládá se přes soukromý kanál, který vidí jen tvůj uživatel:

- macOS a Linux: Unix socket `~/.vertex3d/vertex3d.sock` (oprávnění `0600`, složka `0700`),
- Windows: pojmenovaná roura `\\.\pipe\cad3d-<uživatel>` (přístup jen pro tvého uživatele).

Protokol je jednoduchý: pošleš **jeden JSON na řádek** a dostaneš **jednu JSON odpověď na řádek**. Prohlížeč ani jiný počítač se k němu nedostanou. Z terminálu:

```sh
~/.vertex3d/bin/c3d '{"op":"add","kind":"box","size":[40,40,10],"color":"#8B5A2B"}'
~/.vertex3d/bin/c3d list
~/.vertex3d/bin/c3d shot /tmp/model.png iso     # screenshot (kamera se sama vycentruje)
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
| `save`, `load` | `path` (`.vertex3D`) |
| `clear`, `undo`, `redo`, `list` | |

Více příkazů najednou: `{"ops":[{…},{…}]}`.

## Instalace přes apt a brew

Repozitář je veřejný, takže stahování nepotřebuje žádné přihlášení ani token. Hotové balíčky vždy čerstvě sestavuje GitHub Actions do větve `install-files`.

### apt (Debian / Ubuntu)

```sh
curl -LO https://github.com/ottocmdmaster/CAD3D/raw/install-files/cad3d_1.0_all.deb
sudo apt install ./cad3d.deb      # apt sám doinstaluje závislosti (python3-venv, …)
cad3d                             # spuštění (nebo z menu aplikací)
```

Při instalaci si balíček sám vytvoří virtuální prostředí v `/opt/cad3d` a stáhne PySide6, manifold3d a numpy, takže potřebuje internet. Aktualizace: stáhni nový `.deb` a spusť `sudo apt install ./cad3d.deb` znovu. Odinstalace: `sudo apt remove cad3d`.

Skutečný apt repozitář (`apt install cad3d` bez stahování souboru) zatím není, jen tento přímý odkaz na `.deb`.

### brew (macOS)

```sh
brew tap ottocmdmaster/vertex3d https://github.com/ottocmdmaster/CAD3D.git
brew trust ottocmdmaster/vertex3d                       # Homebrew 7 vyžaduje důvěru k cizímu tapu
brew install --cask ottocmdmaster/vertex3d/vertex3d     # nainstaluje Vertex3D.app do Aplikací
```

Nepotřebuješ SSH klíč ani token (tap se klonuje přes HTTPS; klon má ~110 MB, protože repo obsahuje i větev s instalátory). Aktualizace: `brew reinstall --cask vertex3d`. Odinstalace: `brew uninstall --cask vertex3d` (s `--zap` smaže i `~/.vertex3d`).

## Instalace a spuštění

### macOS

```sh
swift build -c release        # binárka v .build/release/Vertex3D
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

## Mobilní appka (iPhone a iPad)

Větev [`ios-app-mobile`](https://github.com/ottocmdmaster/CAD3D/tree/ios-app-mobile). Je to nativní appka (SwiftUI + SceneKit), která sdílí model, geometrii (booleany, díry, skupiny) a formát `.vertex3D` s macOS verzí.

- **Ovládání dotykem:** jedním prstem otáčíš kameru, dvěma posouváš a zoomuješ. Klepnutím vybereš tvar, vybraný tvar táhneš po podložce. Tlačítko „Více“ zapne výběr více tvarů. Pozici, rozměry, rotaci, barvu a díru měníš ve Vlastnostech.
- **iPad:** Vlastnosti a Claude jsou trvale v panelu vpravo. **iPhone:** otevírají se v dolním panelu.
- **Úložiště modelů je lokální v zařízení:** složka `cad3D` v dokumentech appky (vidíš ji v appce Soubory pod Vertex 3D). Menu (…) → Knihovna: modely STL s náhledy (klepnutí je vloží), projekty `.vertex3D`, ukládání projektu i STL do zařízení a přidání souboru ze Souborů.
- **Claude přes API a přihlášení:** na iPhonu neběží `claude` CLI, proto appka volá Anthropic API přímo. Napíšeš `/login` do chatu a otevře se menu způsobu přihlášení ve stylu Claude Code: (1) Claude account with subscription – není dostupné, Anthropic povoluje přihlášení předplatným jen v Claude Code, (2) Anthropic Console account – otevře stránku s API klíči a klíč vložíš do pole, (3) 3rd-party platform (Bedrock, Foundry, Vertex AI) – zatím nepodporováno. `/logout` klíč smaže. Klíč je jen v Keychainu zařízení a posílá se jen na `api.anthropic.com`. Claude má nástroj na úpravy modelu a nástroj na screenshot pro kontrolu výsledku. Model lze zvolit (Sonnet, Opus, Haiku 5.5).
- **Přenos přes iCloud:** výchozí místo ukládání zůstává složka `cad3D` (na Macu `~/Documents/cad3D`). iCloud jen kopíruje soubory `.stl` a `.cad3D` mezi touto složkou a iCloud Drive → Vertex 3D (novější přepíše starší, mazání se nepřenáší), takže modely z iPhonu a iPadu se objeví na Macu. Na Macu synchronizuje tlačítko v knihovně STL, na iPhonu se synchronizuje při spuštění a ukládání (vypnutí v Nastavení). **Vyžaduje jednorázovou registraci kontejneru** `iCloud.cz.otto.cad3d` ve vývojářském účtu: v Xcode u targetu Vertex 3D → Signing & Capabilities → + iCloud → iCloud Documents, pak `cd ios && xcodegen generate --spec project-icloud.yml`. Bez toho appka běží, jen iCloud hlásí „není dostupný“. Zatím neověřeno.
- **Sestavení pro zařízení:** `brew install xcodegen`, pak `cd ios && xcodegen generate` a otevři `CAD3D.xcodeproj` v Xcode (pro zařízení nastav Team pro podepisování).
- **Zatím chybí/liší se:** nové texty mobilní appky nejsou přeložené do všech 18 jazyků (mimo češtinu a angličtinu se zobrazí anglicky), nesestavuje se v GitHub Actions a nemá přihlášení přes Google.

## Vertex 3D v TestFlightu (iOS a macOS)

Appka se v App Store Connect jmenuje **Vertex 3D** (jeden záznam pro iOS i macOS, Bundle ID `cz.otto.cad3d.mobile`) a distribuuje se přes TestFlight. Zdroje jsou ve větvi [`ios-app-mobile`](https://github.com/ottocmdmaster/CAD3D/tree/ios-app-mobile): iOS cíl `Vertex3D` a macOS cíl `Vertex3D-mac` v `ios/project.yml`.

- **iOS (iPhone, iPad):** nahrán do TestFlightu.
- **macOS:** nahrán do TestFlightu. Tato verze běží v **App Sandboxu**, takže se liší od verze z `brew`/`install-files`: chat volá Anthropic API (stejně jako na iPhonu, `/login` v chatu, klíč v Keychainu) místo `claude` CLI, není v ní ovládací socket ani příkaz `c3d`, modely se ukládají do kontejneru appky nebo přes dialogy Otevřít/Uložit. Verze z `brew` a `install-files` zůstává s `claude` CLI.
- **Nahrání nového buildu:** `brew install xcodegen`, `cd ios && xcodegen generate`, pak `xcodebuild archive` (iOS: schéma `CAD3D`, cíl `generic/platform=iOS`; macOS: schéma `CAD3D-mac`, `generic/platform=macOS`, `DEVELOPMENT_TEAM=Q95ZFA68VM`) a `xcodebuild -exportArchive` s `ExportOptions` `method=app-store-connect`, `destination=upload`. Před každým dalším nahráním zvyš `CURRENT_PROJECT_VERSION` v `ios/project.yml`.
- **Stav:** buildy se nahrály a Apple je zpracovává; testování na zařízení přes TestFlight zatím neproběhlo.

## Přejmenování CAD3D → Vertex 3D

macOS appka (větev `main`) se kromě zobrazovaného názvu přejmenovala i technicky: Swift cíl/binárka `Vertex3D`, složka `Sources/Vertex3D`, pracovní složka `~/.vertex3d`, socket `~/.vertex3d/vertex3d.sock`, knihovna `~/Documents/Vertex3D`, přípona projektů `.vertex3D`. Při prvním spuštění se stará data (`~/.cad3d`, `~/Documents/cad3D`, autosave) přesunou automaticky a soubory `.cad3D` jdou dál otevřít.

Beze změny zůstává GitHub repo `ottocmdmaster/CAD3D`, Bundle ID `cz.otto.cad3d.*` (App Store Connect, iCloud) a větve `linux-app`, `windows-app`, `ios-app-mobile` a `install-files`, které si zatím drží staré názvy (`cad3d`, `CAD3D`).

## Struktura

```
Sources/Vertex3D/   macOS appka (Swift): Model, Geometry (BSP CSG), Viewport, API, ChatPanel, Library, Project, Lang/Strings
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
