# Cable Chaos

[![Godot 4.7.2](https://img.shields.io/badge/Godot-4.7.2-478CBF?logo=godotengine&logoColor=white)](https://godotengine.org)
[![License: MIT](https://img.shields.io/badge/License-MIT-yellow.svg)](LICENSE)
[![Platform: Windows](https://img.shields.io/badge/Platform-Windows-0078D6?logo=windows&logoColor=white)](#windows-export)
[![Koop: 1–6 Spieler](https://img.shields.io/badge/Koop-1%E2%80%936%20Spieler-4ff0c8)](#koop-26-spieler)

Ein gemütlicher Koop-Kabelsortierer für Godot 4. In einer riesigen Rechenzentrums-Halle liegen 640 leuchtende Kabel als wirbelnder Haufen auf dem Boden. Zieh ein Kabel heraus, finde anhand von **Farbe + Markierung** das richtige Unterrack, steck es ein – und sieh zu, wie sich die Halle mit sauberen, leuchtenden Kabelbahnen füllt.

> **Eigenständiges Open-Source-Projekt (MIT):** Alle Meshes, Schilder, UI-Elemente, Sounds und Texte sind prozedural bzw. eigenständig erstellt. Es wurden keine Assets, Logos, Namen oder Texte aus dem Referenzmaterial übernommen. Die als Referenz genutzten Screenshots sind nicht Teil dieses Repositories; sie dienten nur als Mechanik-, Layout- und Stimmungsreferenz (siehe `MAP_SPEC.md`).

![Cable Chaos – Blick in die Rechenzentrumshalle mit Kabelhaufen, Rack-Reihen und HUD](docs/media/hall.jpg)

| Startmenü | Shop „Kabelbörse“ |
|---|---|
| ![Startmenü](docs/media/menu.jpg) | ![Shop „Kabelbörse“](docs/media/shop.jpg) |

---

## Godot-Version & Renderer

- **Entwickelt und getestet mit:** Godot **4.7.2 stable** (GDScript, Forward+; Mobile-Fallback in den Projekteinstellungen).
- **Auflösung:** 1280×720 Basis-Viewport, `canvas_items`-Stretch, getestet bei 1280×720 und 1920×1080.
- **Keine Addons, keine externen Assets:** Physik, Welt, Licht, UI-Theme, Karten, Sounds und Musik werden zur Laufzeit erzeugt.

## Starten

**Fertige Windows-Version:** [Aktuelles Release](https://github.com/pupserjapi7-crypto/cable-chaos/releases/latest) herunterladen. `CableChaos.exe` und `CableChaos.pck` in denselben Ordner legen und `CableChaos.exe` starten.

**Aus dem Quellcode:**

```bash
git clone https://github.com/pupserjapi7-crypto/cable-chaos.git
cd cable-chaos
```

1. Projekt in Godot 4.7.2 öffnen (`project.godot`) und **F5** drücken.
2. Alternativ über die Kommandozeile (Godot 4.7.2 im PATH):

```bash
godot --path .
```

Die Startsequenz baut die Halle in ca. 0,1–0,3 s auf und zeigt das Hauptmenü vor der 3D-Halle. Über **Solo spielen** beginnt eine neue Schicht; **Fortsetzen** erscheint, sobald ein Spielstand existiert.

## Steuerung

| Eingabe | Aktion |
|---|---|
| `W A S D` / Pfeiltasten | Bewegen |
| Maus | Umsehen |
| `Leertaste` | Springen |
| `Shift` | Sprinten |
| **Linke Maustaste** | Kabel greifen · Kabel einstecken · loses Kabel nachdrücken |
| **Rechte Maustaste (halten)** | Rack reinigen (Staub entfernen) |
| `V` (halten) | Rack lüften (Hitze senken) |
| `Q` | Scanner ein-/ausschalten (nach Kauf des Scanner-Upgrades) |
| `G` | Aktives Kabel fallen lassen (`Shift+G`: alle) |
| Mausrad | Zwischen getragenen Kabeln wechseln |
| `F` | Taschenlampe (nach Upgrade) |
| `B` | Shop „Kabelbörse“ öffnen/schließen |
| `M` oder `Tab` | Hallenplan öffnen/schließen (Klick in die Karte = Ping) |
| Mittlere Maustaste | Ping auf den Boden setzen |
| `1` – `4` | Emote (Winken, Daumen hoch, Tanzen, Kaffee) |
| `Enter` | Chat öffnen; `Enter` sendet, `Esc` schließt |
| `Esc` | Pause / Menü schließen |

Gamepad (optional): linker Stick bewegt, rechter Stick schaut, `A` springt, `X` interagiert, `B` lässt fallen, `Y` reinigt, `LB` Scanner, `RB` lüften, `Back` Karte, `Start` Pause.

## Spielprinzip

- **20 Rack-Reihen A–T** in einem 4×5-Raster, **77 Unterracks** (H, N und S haben 3 Unterracks, alle anderen 4) und **640 Kabel**. Jedes Unterrack hat 6–12 Ports (Standard 8; C = 6, F/K = 10, P = 12).
- **Farbe + Markierung:** Die Grundfarbe steht für die Reihe (20 Hues, A–T). Die Markierung steht für das Unterrack: **A** = einfarbig, **B** = ein Streifen, **C** = zwei Streifen, **D** = fünf Punkte. Jedes Unterrack akzeptiert nur Kabel mit exakt passender Kombination; falsche Kabel werden mit Sound, rotem Blitz und Toast abgelehnt.
- **Farbenblind-Modus:** Zusätzliche Buchstaben-Labels an Kabelsteckern (3D und HUD-Swatch), Schilder zeigen immer Klartext-ID + Markierungssymbol.
- **Scanner:** Ohne Scanner zeigt das HUD nur Farbe + Markierung. Erst das Scanner-Upgrade blendet die Ziel-Rack-ID ein und lässt das Rack im Gang pulsieren.
- **Speed = Einkommen:** Jedes eingesteckte Kabel erhöht die Mbit/s der Halle. Jedes weitere Kabel im selben Unterrack/Reihe ist mehr wert als das vorherige; volle Unterracks, volle Reihen und je 5 volle Reihen geben zusätzliche Boni. Geld pro Sekunde = Download-Speed × Multiplikatoren.
- **Störungen:**
  - **Staub** sammelt sich mit der Zeit an (Hygiene-Anzeige in %, trübe LEDs, Staubschicht). Reinigung per rechter Maustaste (Tuch/Druckluft-Upgrade) oder Reinigungsroboter.
  - **Hitze** steigt mit belegten Ports und Laufzeit (rote Warn-LED, Hitzeflimmern, Dämpfung). Abkühlen per `V`, Kühlmodule (passiv + Kühlroboter).
  - **Wackelkontakt:** Kabel rutschen mit steigender Hitze/Staub teilweise heraus, liefern reduzierten Speed und fallen nach weiterem Herausrutschen ganz heraus. Nachdrücken per linker Maustaste oder Wartungsroboter; Premium-Stecker senken die Wahrscheinlichkeit.
- **Abschluss:** Volles Unterrack → Rack-Bonus + Meldung. Alle Unterracks einer Reihe → Reihen-Bonus, Belohnung, Lichtwelle. Alle 20 Reihen → **Halle online** mit großem Banner, Fanfare und dauerhaftem Online-Look.
- **Shop „Kabelbörse“ (`B`):** 27 Upgrades in 5 Kategorien (Speed & Einkommen, Automatisierung, Werkzeuge, Spieler, Komfort). Preise steigen exponentiell (`ceil(base_cost * cost_multiplier^level)`), alle Werte stehen in `config/balance.json`.
- **Roboter:** Sortier-, Reinigungs-, Wartungs- und Kühlroboter (bis zu 4/3/3/4). Jeder Roboter ist über den Shop einer ganzen Halle (`ALL`), einer Reihe (`ROW:X`) oder einem Unterrack (`RACK:XX`) zuweisbar. Sie laufen sichtbar durch die Halle, holen Kabel aus dem Haufen, putzen, drücken lose Kabel fest und kühlen. Handarbeit bleibt immer sinnvoll und bei kleinen Roboterschwärmen schneller.
- **Komfort:** Taschenlampe, freischaltbare Ambient-Musik, Deko-Pflanzen/Neon/Lichterketten im Vorplatz.

## Koop (2–6 Spieler)

- **Host:** Hauptmenü → *Koop hosten* → Name, Port (Standard `7777`), max. Spieler (2–6) → *Lobby öffnen* → in der Lobby auf Beitritte warten → *Schicht starten*.
- **Beitreten:** Hauptmenü → *Beitreten* → Name, Host-Adresse (z. B. `127.0.0.1` im LAN oder die IP des Hosts), Port → *Verbinden*. Nach dem Verbinden erscheint die Lobby; der Host startet die Schicht. Ein Beitritt während einer laufenden Schicht ist möglich (Late Join).
- **Netzwerk:** ENet (UDP). Der Host ist autoritativ: Kasse, Speed, Upgrades, Kabelzustände, Staub, Hitze, Wackelkontakt, Roboter und Abschlüsse werden vom Host simuliert und über komprimierte Snapshots (ca. 8 Hz + ereignisbasiert) an die Clients verteilt. Kabel-Aktionen, Käufe, Reinigung, Roboteraufträge und Spielerpositionen laufen als validierte Aktionen zum Host.
- **Firewall:** Beim ersten Hosten fragt Windows ggf. nach einer Freigabe für Godot bzw. die exportierte EXE. UDP-Port `7777` (oder der gewählte Port) im lokalen Netzwerk freigeben. Für Internet-Spiele Port-Weiterleitung auf den Host-Rechner einrichten.
- **Chat & Emotes:** `Enter` öffnet den Text-Chat. `1`–`4` senden Emotes, die bei allen als Sprechblase über dem Spieler erscheinen. Karten-Pings (`M`, Klick in die Karte) sind für alle sichtbar.
- **Reconnect:** Bei einem Verbindungsabbruch zeigt der Client einen Reconnect-Dialog und versucht bis zu 3 Mal (max. je 2,5 s Watchdog, damit ein geschlossener Port nicht 30 s pro Versuch blockiert) erneut verbunden zu werden. Schlägt alles fehl, geht es mit Hinweis zurück ins Hauptmenü. Ein manueller Abbruch ist über *Zum Hauptmenü* möglich. Verlässt der Host die Schicht, trennt er alle Clients sauber.

## Speichern & Einstellungen

- **Spielstand:** `user://save.json` (versioniert, `version: 1`). Gespeichert werden Geld, Upgrades, Racks/Ports, Kabelzustände, Staub/Heat, Abschluss-Flags, Statistiken und Roboteraufträge. Gespeichert wird über das Pause-Menü (*Speichern*, nur Host/Solo) und automatisch alle 20 s. *Fortsetzen* im Hauptmenü lädt den Stand.
- **Einstellungen:** `user://settings.json` (Sprache DE/EN, Maus-Empfindlichkeit, Y umkehren, Lautstärken Gesamt/Musik/SFX, Grafikqualität Niedrig/Mittel/Hoch, Vollbild, Farbenblind-Modus, Musik erlauben). Änderungen wirken sofort und werden gespeichert.
- **Sprache:** Alle UI-Texte, Upgrade-Namen/-Beschreibungen und Toasts sind auf Deutsch und Englisch verfügbar. Umschalten in den Einstellungen oder über den `DE/EN`-Knopf im Hauptmenü.

## Audio

Alle Geräusche und die Musik werden zur Laufzeit als 16-Bit-WAV synthetisiert (`scripts/ui/audio_manager.gd`):

- SFX: Greifen, Fallenlassen, Einrasten, Ablehnen, Wackelkontakt, Nachdrücken, Reinigen, Lüften, Upgrade, Rack fertig, Reihe fertig, Halle online, Klick, Fehler, Emote, Chat.
- Ruhige Hallen-Atmosphäre (Lüfterrauschen + Raumbrummen, nahtlos geloopt) und der originelle Ambient-Loop „Night Shift Glow“ (D-Dur-Progression, 8,8 s Loop). Die Musik ist im Menü hörbar und in der Schicht erst nach Kauf von *Hallensound* freigeschaltet; sie folgt dem Setting *Musik erlauben* und den Lautstärkereglern (Busse Master/Music/SFX).

## Projektstruktur

```
project.godot            Godot-Projekt (Forward+, Autoloads, Hauptszene scenes/main.tscn)
icon.svg                 Eigenes prozedurales Icon
LICENSE                  MIT-Lizenz
THIRD_PARTY_NOTICES.md   Lizenzhinweise (Godot Engine)
COPYRIGHT.txt            vollständige Copyright-/Lizenzhinweise der Godot Engine 4.7.2
config/                  rack_config.json, color_config.json, balance.json (datengetrieben)
shared/                  Autoloads (ConfigDB, Events, GameState, Net) + Datenklassen
scenes/main.tscn         Hauptszene (scripts/main.gd = Integrator)
scenes/world/            data_center.tscn (Halle 01, prozedural aus MAP_SPEC.md)
scenes/physics/          cable_manager.tscn (Kabelhaufen, Verlet-Ropes, MultiMesh, saubere Bahnen)
scenes/player/           player.tscn (Ego-Controller), remote_player.tscn (Koop-Modell)
scenes/economy/          economy.tscn (Simulation, Shop-Logik, Roboter, Save/Load)
scenes/net/              net_controller.tscn (Aktionsrouter, Snapshots, Remote-Spieler)
scenes/ui/               ui_root.tscn (Menü/HUD/Pause/Shop/Karte/Einstellungen) + QA-Szenen
scripts/world/           Halle, Navigation, Zustandsvisuals, Shader
scripts/physics/         Kabel-LOD, Ropes, Pile-Builder, CableManager-API
scripts/player/          Ego-Controller + Remote-Player-Modell
scripts/economy/         EconomySim, RobotManager, Roboter-Visuals
scripts/net/             NetController, SnapshotCodec
scripts/ui/              UI-Root, GameHUD, Theme, Widgets, Panels, Loc, AudioManager
scripts/main.gd          Integration + optionale QA-Hooks
docs/media/              Screenshots für dieses README (nicht im Spiel-Export)
assets/                  reserviert für optionale Assets (aktuell keine nötig)
MAP_SPEC.md              verbindliche Hallen-/Layout-Spezifikation (aus der Referenz abgeleitet)
CONTRACTS.md             Architektur- und Schnittstellenvertrag aller Module
build/windows/           lokaler Zielordner für den Windows-Export (nicht versioniert)
reference/               lokale Referenzscreenshots (nicht Teil des Repositories)
```

## Windows-Export

- **Release:** [v1.0.0](https://github.com/pupserjapi7-crypto/cable-chaos/releases/tag/v1.0.0) enthält `CableChaos.exe` (105 MB) und `CableChaos.pck` (582 KB) für Windows x86_64. Beide Dateien müssen im selben Ordner bleiben.
- Export-Preset: **Windows Desktop** (x86_64), Ziel `build/windows/CableChaos.exe` (Konfiguration in `export_presets.cfg`). Der Ordner `build/` ist nicht versioniert; ein eigener Export legt ihn neu an.
- Voraussetzung für einen neuen Export: passende **Export-Templates für Godot 4.7.2** (Editor → *Editor → Manage Export Templates…* → herunterladen/installieren; alternativ Template-Archiv nach `%APPDATA%\Godot\export_templates\4.7.2.stable\` entpacken).
- Export über Editor: *Projekt → Exportieren… → Windows Desktop → Exportieren*. Alternativ per CLI:

```bash
godot --headless --path . --export-release "Windows Desktop" build/windows/CableChaos.exe
```

- Der Export enthält `project.godot`, `scenes/`, `scripts/`, `shared/`, `config/`, `icon.svg`; `reference/`, `docs/`, QA-Testdateien und Build-Ordner sind ausgeschlossen.
- Geprüft: `build/windows/CableChaos.exe --headless --quit-after 180` startet mit Exit 0 und baut die Halle (77 Racks, 640 Ports); der Solo-Hook `-- --qa-auto=solo --qa-seconds=2` läuft ebenfalls mit Exit 0.

## QA & Tests

Alle Tests wurden mit Godot 4.7.2 auf Windows ausgeführt.

| Test | Befehl | Ergebnis |
|---|---|---|
| Import / Parsen | `godot --headless --path . --import` | Exit 0, keine Fehler |
| Hauptszene-Start | `godot --headless --path . --quit-after 120` | Exit 0, keine Fehler/Warnungen, keine Objekt-Leaks |
| Solo-Smoke-Test (96 Checks) | `godot --headless --fixed-fps 60 --path . res://scenes/ui/_qa_solo.tscn` | **96/96 bestanden** |
| Koop-Test Host (19 Checks) | `godot --headless --path . res://scenes/ui/_qa_coop.tscn -- --role=host --port=7794 --name=HostQA` | **19/19 bestanden**, keine Fehler |
| Koop-Test Client (19 Checks) | `godot --headless --path . res://scenes/ui/_qa_coop.tscn -- --role=client --port=7794 --name=ClientQA` | **19/19 bestanden**, keine Fehler |
| Koop-Test 6 Spieler (Host 18, je Client 10 Checks) | `res://scenes/ui/_qa_coop6.tscn` mit 1 Host + 5 Clients inkl. Late Join (Ablauf unten) | **18/18 Host, je 10/10 Clients bestanden** |
| Fenster-/Sichtprüfung | QA-Screenshots (1280×720 und 1920×1080) | Menü, HUD, Shop, Karte, Pause und Einstellungen visuell geprüft; nichts abgeschnitten |
| Performance (Fenster, Forward+, RTX 5060) | `… -- --qa-auto=solo --qa-perf=1 --qa-frames=10 --qa-seconds=1` | **Ø 468 FPS**, min. 133 FPS, 2,14 ms Ø-Frame, 674 Draw Calls, 640 Kabel; Ziel 60 FPS deutlich erreicht |

**Solo-Testabdeckung (`scripts/ui/_qa_solo.gd`):** Menüstart, Solo-Start über UI, Audio-Streams, Greifen, falsches Rack (Ablehnung), Einstecken, volles Rack AA (Abschluss), Einkommen, Wackelkontakt/Nachdrücken, Staub/Hitze + manuelles Reinigen/Lüften, Shop-Käufe (Speed, Roboter, Scanner, Taschenlampe, Druckluft, Hallensound), Roboter-Spawn + Zuweisung `ROW:K`, Scanner-Zielanzeige (nur mit Scanner), Farbenblind-Label, Karte inkl. Ping, Hotkeys (`B` Shop, `M` Karte, `Enter`/`Esc` Chat, `Esc` Pause) über die echte `_input`-Behandlung, Pause (SceneTree pausiert), Speichern, Einstellungen aus Pause inkl. Sprachwechsel und Farbenblind-Toggle, Fortsetzen aus dem Menü, DE/EN-Umschaltung, tatsächliche Kabel-Lieferung durch den Sortierroboter, saubere Rückkehr ins Menü.

**Koop-Testabdeckung (`scripts/ui/_qa_coop.gd`):** Vollständiger UI-Fluss in zwei Prozessen (Host-Lobby über Formular, Client-Beitritt, Lobby-Liste, Start), Remote-Spieler-Spawn auf beiden Seiten, host-autoritatives Greifen/Einstecken durch den Client, gemeinsamer Kauf (Client kauft Taschenlampe), Roboter-Zuweisung durch Client, Chat in beide Richtungen, Bewegungssynchronisation des Remote-Spielers (2,31 m übertragen), Host verlässt Schicht → Client zeigt Reconnect-Überlagerung, drei Versuche, Rückkehr ins Hauptmenü mit Hinweis.

**6-Spieler-Koop-Test (`scripts/ui/_qa_coop6.gd`):** Ein Host und fünf Client-Prozesse. Die ersten vier Clients treten der Lobby bei (5 Spieler, 1 freier Platz), der Host startet die Schicht, der fünfte Client tritt per Late Join bei. Geprüft werden 6 Spieler in der Lobby, 6 getrennte Spawn-Plätze, host-autoritatives Greifen/Einstecken durch alle fünf Clients (je ein Kabel in AB, AC, AD, BA, BB; Host in AA), gemeinsamer Roboter-Kauf, Roboter-Zuweisung durch Client 1, Chat von allen Clients zum Host und Host-Chat an alle, Bewegungs-Synchronisation aller fünf Clients und die Rückmeldung aller Teilnehmer. Ablauf: Host mit `--role=host --port=7796 --name=Host6` starten, Clients 1–4 mit `--role=client --port=7796 --name=Client1 --idx=1` bis `--name=Client4 --idx=4` starten, ca. 9 s warten (der Test-Host startet, sobald 4 Clients in der Lobby sind), dann Client 5 mit `--name=Client5 --idx=5` starten.

**Getestete Einschränkungen / Hinweise:**

- Koop wurde automatisiert mit **2 Instanzen** (1 Host + 1 Client, je 19 Checks) und mit **6 Instanzen** (1 Host + 5 Clients inklusive Late Join; Host 18 Checks, je Client 10 Checks) getestet. Ein manueller Durchlauf mit 6 echten Personen an getrennten Rechnern steht aus.
- Die Kabelanzahl entspricht der Spezifikation (60–80 Racks, 6–12 Ports → **640 Kabel**). Das Performanceziel 60 FPS wird erreicht; die Kabelphysik simuliert nur nahe/gehaltene Kabel, der Rest ist MultiMesh/gesleept.
- Prozedurale Audio-Erzeugung ist auf hörbaren, ruhigen Klang ausgelegt; eine musikalische Bewertung per Ohr fand im automatisierten Test nicht statt.
- Beim Beenden eines **Fenster**-Laufs meldet der Godot-Renderer beim Herunterfahren ggf. `7 RIDs of type "Texture" were leaked` (Engine-Shutdown-Hinweis, kein Laufzeitfehler; im Headless-Betrieb tritt er nicht auf).
- Für einen eigenen Windows-Export müssen die Godot-4.7.2-Export-Templates installiert sein.
- QA-Hooks in `scripts/main.gd` (nur nach `--`): `--qa-auto=solo|host|join`, `--qa-overlay=shop|map|pause|settings|settings_menu`, `--qa-screenshot=<pfad>`, `--qa-frames=N`, `--qa-perf=1`, `--qa-seconds=N`, `--qa-port`, `--qa-addr`, `--qa-name`. Sie sind im Normalbetrieb inaktiv.

## Beitragen

Issues und Pull Requests sind willkommen. Bitte vor einem PR die vorhandenen QA-Szenen (siehe oben) headless ausführen und Änderungen an Schnittstellen in `CONTRACTS.md` nachziehen. Der Code ist GDScript; alle spielerseitigen Texte liegen auf Deutsch und Englisch vor.

## Lizenz

Der Quellcode und alle im Repository enthaltenen eigenen Inhalte (prozedurale Meshes, UI, Sounds, Texte und Screenshots) stehen unter der [MIT-Lizenz](LICENSE).

Die als Inspirations- und Layout-Referenz genutzten Screenshots eines anderen Spiels sind aus urheberrechtlichen Gründen **nicht Teil dieses Repositories** und werden nicht veröffentlicht. Genannte Marken und Spielnamen gehören ihren jeweiligen Rechteinhabern; es besteht keine Verbindung zu ihnen. Die Godot Engine wird mit dem Windows-Export weitergegeben; ihre MIT-Lizenz und die vollständigen Drittanbieterhinweise stehen in [COPYRIGHT.txt](COPYRIGHT.txt) und [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
