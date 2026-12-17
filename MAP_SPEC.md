# MAP_SPEC — „Cable Chaos“ Halle 01

Verbindliche Bau- und Schnittstellenspezifikation für das Welt- & Map-Modul.
Grundlage: fünf Referenzscreenshots (Original: „Untangle The Internet“, Loudbox) — **nur als Mechanik-, Stil- und Layout-Referenz gelesen**. Die Screenshots sind nicht Teil dieses Repositories. Es werden keine Original-Assets, -Logos, -Namen, -Schriftzüge oder -Texte übernommen. Alle Meshes, Materialien, Schilder und Texte in „Cable Chaos“ sind prozedural und eigenständig.

> **Verbindlichkeit:** Alle Welt-APIs in Abschnitt 11 werden von `DataCenter` (`res://scripts/world/data_center.gd`, `class_name DataCenter`, Gruppe `world`, Szene `res://scenes/world/data_center.tscn`) exakt so bereitgestellt. Andere Module nutzen ausschließlich diese APIs und die Konfiguration über `ConfigDB`; sie hartcodieren keine Rack- oder Haufenpositionen.

---

## 1. Referenzanalyse

### 1.1 Was die Referenz zeigt (abgeleitet, nicht erfunden)

| Merkmal | Sichtbar in den Screenshots | Ableitung für Cable Chaos |
|---|---|---|
| Halle | Sehr hohe, dunkle Industriehalle; Racks wirken wie kleine Kästen am Boden. Wände mit großen Fels-/Paneeltafeln, gewaltige Pfeiler und Rundrohre. | Raumhöhe ca. 4,5–5 × Rackhöhe. Rackhöhe 2,1–2,3 m ⇒ Decke ≈ 10–11 m. Dunkle Blau-/Schieferpalette. |
| Racks | Dunkle Schrankracks mit Sockel, Lüftungsgitter unten, Frontpanel mit LED-Punkten/Ports, großem weißen Buchstaben-Kärtchen und leuchtender Unterstreichung (Magenta, Mint, Gelb). | Rackmaße ca. 1,1–1,2 m breit × 0,9–1,0 m tief × 2,1–2,3 m hoch. Eigene IDs, eigene Schilder, farbige Unterstreichung in Reihenfarbe, Markierungssymbole. |
| Rack-Gruppierung | Reihen aus mehreren dicht nebeneinander stehenden Racks, davor/dahinter breite Gänge. Gruppen werden von großen dunklen Schildern mit Buchstaben + Bereichsangabe überragt. | 20 eigene Reihen A–T als Cluster aus 3–4 Unterracks, davor große eigene Reihenschilder. Original-Schriftzüge (z. B. „S1–S5“, „A–D“) werden **nicht** verwendet. |
| Boden | Glatter, stark reflektierender hellblau-grauer Boden; Fugenraster; dunkle, geschlitzte Lüftungs-/Gitterstreifen vor den Rackreihen und in den Gängen. | Hellblau-grauer, polierter Boden mit 2-m-Fugenraster, SSR/ReflectionProbe, dunkle Gitterstreifen als Walkable-Deko vor/hinter jeder Reihe. |
| Wände & Licht | Dunkelblaue Wandpaneele; horizontales gelb-oranges Leuchtband auf ca. 4–4,5 m Höhe; warme orange Wandaufhellung; vereinzelte rote/orange Warnlichter; kühle bläuliche Grundstimmung. | Umlaufendes bernsteinfarbenes Leuchtband auf y = 4,25 m, warme Wandaufheller, kühles Ambient-/Mondlicht, bunte Kabel als Glow-Quellen. |
| Decke | Dunkle Dachbinder/Stahlträger, Laufstege mit Geländern, Rohre, herabhängende Kabelschlaufen in Regenbogenfarben, Kabelbahnen. | Sichtbare Stahlbinder, umlaufender Laufsteg + Querbrücke, Kabeltrassen über jeder Reihe, dekorative Kabelschlaufen nur im oberen Bereich (nicht interaktiv). |
| Kabeltrassen | Blau-graue Gitter-/Leiterbahnen ca. 1,0–1,2 m über den Racks, auf Stützen/Trägern. | Pro Reihe eine eigene Ladder-Tray auf y = 3,35 m; eingesteckte Kabel laufen sauber vom Port zur Trasse (Kabelmodul). |
| Kabelhaufen | Mehrere große, wirre, mehrfarbige Kabelnester (ca. 0,6–1,0 m hoch, mehrere Meter breit) auf dem Boden, glänzende Kabel mit sichtbaren Steckern; Deko-Schlaufen hängen von oben herab. | Ein zentraler Haupt-Haufen (eigene Festlegung, Abschnitt 7) mit allen 640 Kabeln; Deko-Schlaufen nur oberhalb y ≥ 5,5 m. |
| Leitstand | Wand mit großem dunklem Display, kleine Monitore, Kaffeemaschine/Automat, Kabel und Technikschrank. | Eigener Leitstand an der Südwand westlich des Eingangs; eigenes Shop-Terminal („Kabelbörse“) daneben. Keine Originaltexte. |
| HUD (nur Kontext) | Oben Fortschrittsbalken, Aufgaben links, Geld/Speed rechts, Slots unten mittig; Fadenkreuz. | HUD wird eigenständig und mit eigenen Texten/Symbolen gebaut. Die Welt liefert nur die 3D-Anker `get_shop_terminal_position()` und `get_console_position()`. |

**Abgeleitete Farbpalette (aus den Screenshots gemittelt, für die Welt verbindlich):**

| Rolle | Hex | Hinweis |
|---|---|---|
| Tiefe Nacht / Hintergrund | `#070D18` | Hintergrund, Decke, Schatten |
| Wandpanel dunkel | `#1B2740` | Wände, Fugen `#0D1525` |
| Wandpanel mittel / Pfeiler | `#26344D` | Pfeiler, Technikschränke |
| Rack-Gehäuse | `#1A2334` | Korpus; Frontblende `#243250`; Kanten `#3A4E70` |
| Boden hell | `#7C8EA8` | reflektierend; Fugen `#2B384D`; Gitter `#121A29` |
| Warmband / Bernstein | `#FFB23F` | Leuchtstreifen, Emission; Kern `#FFE0A0` |
| Warm-Wash Orange | `#FF8E3C` | Wandaufhellung, Akzentringe an Pfeilern |
| Kühles Ambient / Licht | `#8FAEFF` / `#D6E4FF` | Ambient und Spots |
| Schild dunkel / Weiß | `#0A101C` / `#F4F7FB` | Schilder, IDs |
| Status Mint / Warn-Rot | `#4FF0C8` / `#FF4A3D` | Hygiene/OK und Hitzealarm |
| Referenz-Akzent Magenta | `#FF4FA3` | nur für allgemeine Deko-Akzente; Reihenfarben kommen aus `color_config.json` |

### 1.2 Eigene Festlegungen (in der Referenz nicht sichtbar oder nicht lesbar)

Diese Punkte sind **bewusste Design-Entscheidungen** für „Cable Chaos“:

1. **Hallenmaße:** 52,0 m (X) × 40,0 m (Z) × 11,0 m (Y). Die Referenz zeigt keine lesbaren Meterangaben; die Größe ergibt sich aus Rackbreite, Gangbreiten und der Forderung nach 77 Racks in einer großen Halle.
2. **20 Reihen A–T** in einem **4 × 5-Raster** (4 Spalten, 5 Bänder) mit durchgehenden Längs- und Quergängen. Die Referenz zeigt nur Gruppen von ca. 4–8 Racks; das Raster ist unsere Ordnung für 77 Racks.
3. **Unterrack-Anzahl:** In der Referenz ist nicht lesbar, wie viele Unterracks zu einer Reihe gehören. Festlegung laut `rack_config.json`: **H, N und S haben 3 Unterracks** (HA–HC, NA–NC, SA–SC), alle anderen 17 Reihen haben 4. Ergibt **77 Racks**.
4. **Ports pro Unterrack:** Standard 8; C = 6, F und K = 10, P = 12. Ergibt **640 Kabel** (Summe der Ports).
5. **Ein zentraler Kabelhaufen** statt mehrerer Haufen: Alle 640 Kabel liegen in einem großen Nest im Vorplatz. Die Referenz zeigt mehrere kleinere Haufen; für die Kernmechanik („ein gigantischer Haufen“) bündeln wir sie zentral. Deko-Kabelschlaufen ersetzen die optische Vielfalt, ohne interaktive Kabel zu verstecken.
6. **Genaue Reihenpositionen, Schildtexte, Wegweiser, Eingang, Spawn, Leitstand/Shop-Ort** sind eigene Festlegungen (Abschnitte 3–6).
7. **Reihenfarben** werden **nicht** hier hartcodiert, sondern ausschließlich aus `config/color_config.json` über `ConfigDB.get_color_for_row(row)` gelesen (20 Hues A–T). Markierungen: A = einfarbig, B = ein Streifen, C = zwei Streifen, D = Punktmuster (5 Punkte) — Daten aus `color_config.json`.

---

## 2. Koordinaten- und Einheitensystem

- Godot 4.x, metrische Einheiten (1 Unit = 1 m), Y nach oben.
- **Norden = −Z**, **Süden = +Z**, **Westen = −X**, **Osten = +X**.
- Halle innen: `x ∈ [−26.0, +26.0]`, `z ∈ [−20.0, +20.0]`, `y ∈ [0.0, 11.0]`. Wandstärke 0,3 m, Decke bei y = 11,0 (Kollision oberhalb 10,8).
- Rack-Front zeigt lokal nach **+Z**. Alle Reihen haben `yaw = 0.0°`; der Spieler schaut vom Süd-Eingang nach Norden (−Z).
- Bodenhöhe `y = 0.0`. Rack-Ursprung = Fußpunkt in der Mitte der Grundfläche auf dem Boden.

---

## 3. Verbindliche Hallengeometrie

| Konstante | Wert |
|---|---|
| `HALL_MIN` / `HALL_MAX` | X −26,0 … +26,0; Z −20,0 … +20,0; Y 0,0 … 11,0 |
| `COLUMN_X` (4 Spalten C1–C4) | `[-17.7, -5.9, +5.9, +17.7]` |
| `BAND_Z` (5 Bänder B1–B5) | `[-14.0, -9.0, -4.0, +1.0, +6.0]` |
| `RACK_SIZE` | `Vector3(1.15, 2.20, 0.95)` (B × H × T) |
| Rack-Abstand innerhalb Reihe | 0,16 m ⇒ Pitch 1,31 m |
| Clusterbreite | 4 Unterracks: 5,08 m; 3 Unterracks: 3,77 m |
| Unterrack-Offsets X (lokal) | 4er: `[-1.965, -0.655, +0.655, +1.965]`; 3er: `[-1.31, 0.0, +1.31]` |
| Längsgänge (N–S) zwischen Spalten | 6,72 m; Zentren x = −11,8 / 0,0 / +11,8 |
| Außen-Längsgänge West/Ost | 5,76 m (x −26…−20,24 bzw. +20,24…+26) |
| Quergänge (E–W) zwischen Bändern | 4,05 m; Zentren z = −11,5 / −6,5 / −1,5 / +3,5 |
| Nord-Gang | 5,525 m (z −20…−14,475) |
| Süd-Vorplatz | 13,525 m (z +6,475…+20) |
| Kabeltrassen-Höhe | `TRAY_Y = 3.35` |
| Reihenschild-Zentrum | `(colX, 4.90, bandZ + 1.35)`, 1,90 × 1,15 m, Vorderseite +Z (Rückseite gespiegelt) |
| Deckenbuchstabe | `(colX, 8.60, bandZ − 0.2)`, doppelseitig lesbar, Buchstabenhöhe ≈ 2,2 m |
| Spawn | `Vector3(0.0, 0.1, 17.2)`, Blick nach −Z (yaw 0) |
| Eingang | Südwand, x ∈ [−1.8, +1.8], y 0…3.2, z = 20.0 (geschlossene, beleuchtete Doppeltür, nicht begehbar) |
| Kabelhaufen | Zentrum `(0.0, 0.0, 11.0)`, Halbachsen `(6.2, 1.0, 2.3)` ⇒ 12,4 × 4,6 m, Höhe ≈ 1,0 m |
| Leitstand / Shop | Leitstand Südwand westlich: Displayzentrum ca. `(-10.0, 3.0, 19.82)`; Shop-Terminal „Kabelbörse“ bei `(-4.9, 0.0, 18.7)`, Blick nach −Z |
| Techniknische / Deko | Südwand östlich x ∈ [+7.0, +16.0], z ≈ 19.3 (Klima-/Schaltschränke, Kabel); Roboter-Docks davor |

**Spawn-Slots für bis zu 6 Spieler** (`peer_id 1…6`, Index `(peer_id − 1) % 6`):
`(-2.0, 0.1, 17.2)`, `(-1.2, 0.1, 17.2)`, `(-0.4, 0.1, 17.2)`, `(+0.4, 0.1, 17.2)`, `(+1.2, 0.1, 17.2)`, `(+2.0, 0.1, 17.2)`; alle mit yaw 0 (Blick −Z).

---

## 4. Layout der 20 Reihen A–T

### 4.1 ASCII-Karte (Draufsicht, Norden oben)

```
NORDEN  z = -20 ───────────────────────────────────────────────────────────────────────
          C1 x=-17.7       C2 x=-5.9        C3 x=+5.9        C4 x=+17.7
B1 z=-14  [ A  AA–AD ]    [ B  BA–BD ]     [ C  CA–CD ]     [ D  DA–DD ]   (C=6, A/B/D=8 Ports)
             ←──── Quergang 4,05 m, z ≈ -11,5 ────→
B2 z=-9   [ E  EA–ED ]    [ F  FA–FD ]     [ G  GA–GD ]     [ H  HA–HC ]   (F=10, H=3 Racks)
             ←──── Quergang 4,05 m, z ≈ -6,5 ────→
B3 z=-4   [ I  IA–ID ]    [ J  JA–JD ]     [ K  KA–KD ]     [ L  LA–LD ]   (K=10 Ports)
             ←──── Quergang 4,05 m, z ≈ -1,5 ────→
B4 z=+1   [ M  MA–MD ]    [ N  NA–NC ]     [ O  OA–OD ]     [ P  PA–PD ]   (N=3 Racks, P=12 Ports)
             ←──── Quergang 4,05 m, z ≈ +3,5 ────→
B5 z=+6   [ Q  QA–QD ]    [ R  RA–RD ]     [ S  SA–SC ]     [ T  TA–TD ]   (S=3 Racks)
             ←──── Süd-Vorplatz 13,5 m, z = +6,48 … +20 ────→
             ▓▓▓▓▓▓▓▓  KABELHAUFEN  (0, 11.0)  12,4 × 4,6 m  ▓▓▓▓▓▓▓▓
                    ★ Spawn (0, 17.2)   ▲ Eingang (0, 20)
SÜDWAND:  [ Leitstand + Display x≈-16…-4 ] [ Tür x=0 ] [ Kabelbörse -4.9 ] [ Roboter-Docks +7…+14 ]
```

Die Längsgänge verlaufen durchgehend Nord–Süd bei x = −11,8 / 0,0 / +11,8; der Gang bei x = 0,0 wird im Süd-Vorplatz vom Kabelhaufen (z 8,1…13,9 inkl. Rand) unterbrochen und ist über die Querachse südlich des Haufens (z ≈ 15,5) sowie westlich/östlich (x ≈ ±7,5) erreichbar.

### 4.2 Reihentabelle (verbindlich)

Alle Reihen: `yaw = 0°`, Front +Z. Cluster-Mittelpunkt = `(colX, 0, bandZ)`.

| Reihe | Band | Spalte | Mittelpunkt X, Z | Unterracks | Anzahl | Ports/Rack | Kabel |
|---|---|---|---|---:|---:|---:|---:|
| A | B1 | C1 | −17,7, −14,0 | AA, AB, AC, AD | 4 | 8 | 32 |
| B | B1 | C2 | −5,9, −14,0 | BA, BB, BC, BD | 4 | 8 | 32 |
| C | B1 | C3 | +5,9, −14,0 | CA, CB, CC, CD | 4 | 6 | 24 |
| D | B1 | C4 | +17,7, −14,0 | DA, DB, DC, DD | 4 | 8 | 32 |
| E | B2 | C1 | −17,7, −9,0 | EA, EB, EC, ED | 4 | 8 | 32 |
| F | B2 | C2 | −5,9, −9,0 | FA, FB, FC, FD | 4 | 10 | 40 |
| G | B2 | C3 | +5,9, −9,0 | GA, GB, GC, GD | 4 | 8 | 32 |
| H | B2 | C4 | +17,7, −9,0 | HA, HB, HC | 3 | 8 | 24 |
| I | B3 | C1 | −17,7, −4,0 | IA, IB, IC, ID | 4 | 8 | 32 |
| J | B3 | C2 | −5,9, −4,0 | JA, JB, JC, JD | 4 | 8 | 32 |
| K | B3 | C3 | +5,9, −4,0 | KA, KB, KC, KD | 4 | 10 | 40 |
| L | B3 | C4 | +17,7, −4,0 | LA, LB, LC, LD | 4 | 8 | 32 |
| M | B4 | C1 | −17,7, +1,0 | MA, MB, MC, MD | 4 | 8 | 32 |
| N | B4 | C2 | −5,9, +1,0 | NA, NB, NC | 3 | 8 | 24 |
| O | B4 | C3 | +5,9, +1,0 | OA, OB, OC, OD | 4 | 8 | 32 |
| P | B4 | C4 | +17,7, +1,0 | PA, PB, PC, PD | 4 | 12 | 48 |
| Q | B5 | C1 | −17,7, +6,0 | QA, QB, QC, QD | 4 | 8 | 32 |
| R | B5 | C2 | −5,9, +6,0 | RA, RB, RC, RD | 4 | 8 | 32 |
| S | B5 | C3 | +5,9, +6,0 | SA, SB, SC | 3 | 8 | 24 |
| T | B5 | C4 | +17,7, +6,0 | TA, TB, TC, TD | 4 | 8 | 32 |
| **Σ** | 5 Bänder | 4 Spalten | | **77 Racks** | | | **640** |

**Summenprüfung:** Zeilenkabel = 32+32+24+32+32+40+32+24+32+32+40+32+32+24+32+48+32+32+24+32 = **640**. Racks = 17×4 + 3×3 = **77**.

**Unterrack-Positionen:** Für eine Reihe mit `n` Unterracks (Reihenfolge aus `rack_config.json`, aufsteigend A…D) gilt
`rackPos = Vector3(colX + SUB_OFFSETS[n][i], 0.0, bandZ)`.
Die Welt liest `n`, IDs, Ports, Hues und Markierungen ausschließlich aus `ConfigDB`; die Tabelle ist die erwartete Standardbelegung.

### 4.3 Beschilderung & Orientierung

- **Reihenschild (groß, an jedem Reihenkopf / Gangende):** dunkle Platte `#0A101C` mit Rahmen in Reihenfarbe, 1,90 × 1,15 m, bei `(colX, 4.90, bandZ + 1.35)`. Inhalt: riesiger Reihenbuchstabe (z. B. „A“) + kleines „REIHE A“, darunter Bereich „AA–AD“ (bzw. „HA–HC“) und für jedes Unterrack ein Chip mit Markierungssymbol (A leer/einfarbig, B ein Balken, C zwei Balken, D fünf Punkte). Zwei dünne Aufhängerstangen zur Decke. Beidseitig (Vorderseite +Z, Rückseite lesbar gespiegelt).
- **Unterrackschild:** an jedem Rack vorn, 0,68 × 0,34 m, Zentrum lokal `(0, 2.00, 0.49)`. Große Klartext-ID („AA“, „KB“, „TD“ …) in Weiß, darunter 0,035 m hohe Leuchtlinie in der Reihenfarbe, rechts daneben das Markierungssymbol (0/1/2 Streifen bzw. 5 Punkte). IDs sind immer sichtbar, auch im Farbenblind-Modus.
- **Deckenbuchstaben:** großer Buchstabe A–T (≈ 2,2 m) in der Reihenfarbe, emissiv, doppelseitig, an `(colX, 8.60, bandZ − 0.2)`. Dient der Orientierung über die gesamte Halle.
- **Bodenmarkierungen:** Vor jeder Reihe ein 0,14 m breiter Streifen in der Reihenfarbe bei `z = bandZ + 1.82` (Länge Clusterbreite + 1,2 m). In der Quergangmitte (z. B. `bandZ + 2.35`) ein flaches Boden-Label „REIHE A · AA–AD“ (lesbar von Süden, 1,7 m breit, hellgrau/Reihenfarbe). Gitterstreifen davor/dahinter stören die Lesbarkeit nicht (Labels liegen auf dem glatten Boden).
- **Wegweiser:** Zwei doppelseitige, hängende Leuchtbretter im Süd-Vorplatz bei `(-11.8, 5.4, 15.5)` und `(+11.8, 5.4, 15.5)`:
  - West: „GANG 1: A · E · I · M · Q“ / „GANG 2: B · F · J · N · R“
  - Ost: „GANG 3: C · G · K · O · S“ / „GANG 4: D · H · L · P · T“
  - Je Zeile ein Farbchip in der Reihenfarbe. Zusätzlich weiße Bodenpfeile (Chevrons) im Süd-Vorplatz vom Eingang in Richtung Halle und in jedem Quergang zur Mitte.
- **Eingangsschild:** über der Südtür `HALLE 01` in ruhigem Mint `#4FF0C8`; kein Originaltext.

---

## 5. Rack-, Port- und Trassengeometrie

### 5.1 Rack

- Außenmaße 1,15 × 2,20 × 0,95 m; Sockel 0,06 m hoch; Korpus `#1A2334`, Frontblende `#243250`, Kanten/Handgriff `#3A4E70`.
- Front lokal bei `z = +0.475`. Aufbau von unten nach oben:
  - Sockel y 0,00–0,06
  - Lüftungsgitter y 0,16–0,86 (dunkle Schlitze, MultiMesh/Textur)
  - **Mini-Statusanzeige** y 0,94–1,04: drei 5-Segment-Balken (Hygiene, Hitze, Link), siehe Abschnitt 10
  - Portfeld y 1,06–1,86, x −0,42…+0,42 (eingelassene dunkle Platte mit dezentem Rahmen)
  - **Unterrackschild** y 1,83–2,17 (Zentrum y 2,00)
  - Abschlusskappe y 2,16–2,20
- **Ports:** 2 Spalten × `ceil(ports/2)` Zeilen, Reihenfolge zeilenweise von oben nach unten, links → rechts (Index 0 = oben links). Lokale Portposition:
  - `x = -0.24` (Spalte 0) bzw. `+0.24` (Spalte 1)
  - `y = 1.16 + floor(index / 2) * 0.125` (bei 12 Ports: 1,16 … 1,785)
  - `z = +0.505` (Mündung, 0,03 m vor der Front)
  - Port-ID: `"%s-P%02d" % [rack_id, index + 1]` (z. B. `AA-P01`, `PD-P12`).
  - Port-LED: Ring/Auge 0,04 m, leuchtet in der Reihenfarbe; belegt = hell, frei = gedimmt, locker (`quality < 0.99`) = blinkt bernstein/weiß.
- **Kollision:** pro Rack eine `StaticBody3D`-Box 1,15 × 2,20 × 0,95 auf Layer 1, Zentrum `(rackX, 1.10, rackZ)`. Keine Einzelkollision für Ports (Interaktion läuft über `get_rack_interaction`).

### 5.2 Kabeltrasse pro Reihe

- Leiter-/Gittertrasse (Ladder Tray) auf `y = 3.35`, Tiefe 0,52 m, Zentrum `(colX, 3.35, bandZ − 0.12)`, Länge Clusterbreite + 1,10 m. Farbe `#415A7A` / `#2A3B55`, Sprossen alle 0,35 m (MultiMesh).
- Aufhängung: je 4 dünne Zugstangen (Radius 0,015 m) von der Trasse zu den Dachbindern; **keine Stützen am Boden**, damit Gänge frei bleiben.
- `get_rack_tray_anchor(rack_id)` = `(rackX, 3.35, bandZ − 0.12)`.
- Beim Einstecken legt das Kabelmodul das Kabel als saubere Leuchtlinie vom Port (leicht vorstehend, dann senkrecht nach oben) zur Trasse und entlang der Trasse in der Reihenfarbe; die Trasse selbst bleibt sichtbar.

---

## 6. Decke, Wände, Pfeiler, Boden, Licht

### 6.1 Decke und obere Zone

- Deckenfläche `#0B1424` bei y = 11,0; Dachbinder (Stahlfachwerk, 0,55 m hoch, Unterkante y ≈ 10,2) quer über X an z = −18, −13, −8, −3, +2, +7, +12, +17; zwei Längsunterzüge bei x = ±13. Dunkles Stahl `#162133`, Kanten `#2A3C56`.
- **Laufsteg** (Catwalk) 1,2 m breit, Lauffläche y = 7,40, entlang Nord-, Ost- und Westwand (nicht Süd), Geländer 1,0 m hoch mit Pfosten alle 2 m; dunkles Metall `#1A2436`, Handlauf `#3B506E`.
- **Querbrücke** auf y = 7,55, 1,3 m breit, bei z = −10,5 über die gesamte Breite (verbindet Ost-West-Laufstege); Laufweg/Reling wie oben, mit 3 warmen Mini-Leuchten.
- **Rohre/Kabelkanäle:** 4–6 dunkle Rundrohre (Radius 0,10–0,22 m) unter der Decke längs X/Z, plus Kabelbündel; keine Kollision nötig (y > 7).
- **Deko-Kabelschlaufen:** 8 hängende Schlaufen aus 2–3 Kabelsträngen (Row-Hues, emissiv, dünne Röhren/MultiMesh) an den Seitenzonen und Pfeilern, Aufhängepunkt y = 10,0, tiefster Punkt **y ≥ 5,6**. Sie sind rein dekorativ, nicht interaktiv, nicht kollidierbar und liegen nie in Portnähe.
- **Pfeiler:** 4 große Service-Pfeiler (Zylinder, Radius 0,55 m, Höhe 11,0) bei `(±23.8, 0, −13.5)` und `(±23.8, 0, +3.5)`. Farbe `#26344D`, Sockel 0,5 m, umlaufender oranger Akzentring bei y = 5,4 (`#FF9A3D`, Emission 2,5). Kollision als Zylinder/Box (Layer 1); Navigationshindernis Radius 1,15 m.

### 6.2 Wände

- Wände aus dunklen Paneelen `#1B2740`, Fugen `#0D1525` im Raster 2,0 m (horizontale Bänder, vertikale Stöße), Sockelleiste 0,5 m `#0E1626`, oberer Abschluss bei y = 10,6.
- **Bernstein-Leuchtband:** umlaufend an Nord-, Ost- und Westwand bei y = 4,25 (Höhe 0,10 m), an der Südwand beidseitig der Tür/des Leitstands. Material: Emission `#FFB23F`, Energie 4,0, Kern `#FFE0A0`; davor je 5–6 warme Omni-Lichter (siehe 6.4).
- **Südwand:** Eingangstür mittig (3,6 × 3,2 m, dunkler Rahmen, zwei Flügel `#1E2A40`, Fugen, senkrechte Lichtspalte mint `#4FF0C8`, Schild „HALLE 01“), westlich davon der Leitstand (siehe 6.5), östlich davon Techniknische mit 4 Klima-/Schaltschränken (`#26344D`, Lüftungslamellen) und Kabelkanälen; davor 6 Roboter-Docks.
- **Nordwand:** große Techniktafeln, 2 Wandventilatoren (dekorativ, langsam rotierend) bei x = ±8,5, y = 5,8, ein Wandmonitor mit Hallenstatus (darf Fortschritt/Gesamtfortschritt anzeigen; eigenes Design).
- Keine Originaltexte, keine originalen Grafiken.

### 6.3 Boden

- Ebenes Mesh bei y = 0 (52 × 40 m), Material: Basisfarbe `#7C8EA8`, Rauheit 0,22, Metallisch 0,10, Specular 0,60. 2-m-Plattenraster mit leicht variierender Helligkeit (±4 %) und dunklen Fugen (`#2B384D`, 0,025 m) — als prozedurale Textur oder MultiMesh, kein externes Asset nötig.
- **Gitterstreifen:** vor jeder Reihe (z `bandZ + 0.48 … +1.48` bzw. bis +1,62) und hinter jeder Reihe (z `bandZ − 1.48 … −0.48`), Breite = Clusterbreite + 0,8 m, dunkles Metall `#121A29` mit Schlitzmuster (MultiMesh-Slats oder prozedurale Textur, Rauheit 0,45, Metallisch 0,4). Sie sind begehbar (nur Deko, keine Lochkollision) und dürfen die Bodenbeschriftung nicht verdecken.
- **Markierungen:** Farbstreifen + Bodenlabel pro Reihe (Abschnitt 4.3); weiße Pfeil-Chevrons (Decal oder flaches Mesh, `#C9D7EC`, leicht emissiv) im Süd-Vorplatz und in den Quergängen. Eine dünne, dunkle Bodenlinie (`#26344D`) rahmt den Kabelhaufen in 0,8 m Abstand als „Arbeitszone“ ein.
- **Reflexion:** SSRs + eine große `ReflectionProbe` (Box 52 × 11 × 40, Zentrum (0, 5.5, 0), `UPDATE_ONCE` nach dem Aufbau, Intensität 0,8, max_distance 80). Damit spiegeln sich Lichtband, Schilder und Kabel im Boden.

### 6.4 Licht & WorldEnvironment (cozy, atmosphärisch)

- **WorldEnvironment:**
  - Hintergrund: `BG_COLOR`, `#070D18`, Energie 0,55.
  - Ambient: `AMBIENT_SOURCE_COLOR`, `#6E88BC`, Energie 0,48; kein Sky.
  - Tonemap: Filmic, Belichtung 1,05, Weiß 6,0; Kontrast 1,04, Sättigung 1,08.
  - Glow: an, Intensität 0,9, Strength 1,0, Bloom 0,12, HDR-Schwelle 1,0, Blend Screen (1).
  - SSAO: an, Radius 1,2, Intensität 1,8, Power 1,5.
  - SSR: an, Max Steps 48, Fade In 0,15, Fade Out 2,0, Depth Tolerance 0,25.
  - Fog: an, Farbe `#173052`, Dichte 0,0045, Sky-Affect 0,4.
  - Volumetric Fog: an (nur Qualitätsstufe Hoch), Dichte 0,012, Albedo `#A9C2EA`, Emission `#10213A`, Länge 64 m, Ambient-Inject 0,2. Bei `graphics_quality < 1` aus.
- **Lichter (Budget ≤ 36 echte Lichter, nur 1 Schattenwerfer):**
  - 1 × `DirectionalLight3D` kühl `#8FAEFF`, Energie 0,45, aus Nordwesten hoch (Rotation ca. −55° Pitch, −35° Yaw), Schatten an (2048), Entfernung 60 m.
  - 20 × `SpotLight3D` (eine pro Reihe): Position `(colX, 6.8, bandZ + 1.6)`, Blick auf Clusterfront `(colX, 1.1, bandZ)`, Farbe `#D6E4FF`, Energie 1,1, Reichweite 8,5 m, Winkel 58°, Schatten aus.
  - 11 × warme `OmniLight3D` `#FF8E3C`: an Nordwand x = −20, −10, 0, 10, 20 (y 4,0, z −19,2); an Ost-/Westwand je z = −9, +2, +12 (x ±25,2, y 4,0), Energie 1,3, Reichweite 9,5, Schatten aus.
  - 3 × Pile-Glow `OmniLight3D` über dem Haufen: `(0, 1.8, 10.2)` warmweiß `#FFE2B8` Energie 0,9, Reichweite 7; `(−3.4, 1.4, 11.4)` magenta `#FF5BB0` Energie 0,65; `(+3.4, 1.4, 11.4)` cyan `#4FDCFF` Energie 0,65; Schatten aus.
  - Raumfüllendes Ambient kommt aus WorldEnvironment + Emission; Kabel leuchten über Emissive-Materialien (Glow), nicht über hunderte Lichter.
- **Comfort-Deko (World reagiert auf `GameState.get_stat("decor_level")`):** Stufe ≥ 1: 4 Topfpflanzen (prozedurale Töpfe + Blätter) im Süd-Vorplatz; Stufe ≥ 2: warme Lichterkette/Neonbogen über Eingang und Sitznische; Stufe ≥ 3: 2 gemütliche Sitzsäcke + Stehlampen an der West-/Ostwand des Vorplatzes. Deko darf Gänge/Roboterpfade nicht blockieren (nur außerhalb der Navigationsfläche oder ohne Kollision).

### 6.5 Leitstand & Shop-Terminal (Südwand)

- **Leitstand** westlich der Tür, x ≈ −16…−4:
  - Wanddisplay 6,4 × 2,6 m, Zentrum `(-10.0, 2.9, 19.82)`, dunkle Glasfläche `#060B14` mit Dotted-/Scanline-Textur,zeigt dezenten Hallenfortschritt (z. B. „0 %“ eigenes Design, keine Originalgrafik).
  - Pult/Tisch bei `(-10.0, 0, 18.9)` mit 3 kleinen Monitoren, Tastatur-Andeutung, Stuhl; Kollision als Box x −13…−7, z 18,2…19,9 (Navigationshindernis).
- **Shop-Terminal „Kabelbörse“:** freistehender Kiosk bei `(-4.9, 0, 18.7)`, yaw 180° (Front zeigt nach −Z in die Halle), ca. 1,0 × 2,0 × 0,7 m, Gehäuse `#26344D` mit bernsteinfarbenem Display und mintfarbenem Statusstreifen. Kollisionsbox; Interaktionsradius 2,4 m. `get_shop_terminal_position()` liefert `Vector3(-4.9, 1.2, 18.3)` (Front, leicht in die Halle gerückt). Zusätzlich öffnet das UI-Modul den Shop per Taste B.
- **Techniknische** östlich der Tür: 4 Klima-/Schaltschränke bei x = 8,0 / 10,0 / 12,0 / 14,0, z = 19,35, Tiefe 0,8, Höhe 2,4, mit Lamellen und kleinen Status-LEDs; davor 6 Roboter-Docks.
- **Roboter-Docks:** 6 flache Leuchtplatten (0,8 × 0,8 m) bei `(7.5 + slot*1.3, 0.02, 17.6)`, `slot = 0…5`, Farbe `#233450` mit Mint-Ring; `get_robot_dock(slot)` liefert `(7.5 + clamp(slot,0,5)*1.3, 0.0, 17.4)`.

---

## 7. Zentraler Kabelhaufen

- **Zentrum:** `MAIN_HEAP_CENTER = Vector3(0.0, 0.0, 11.0)`.
- **Halbachsen:** `rx = 6.2 m`, `rz = 2.3 m`, `height = 1.0 m` ⇒ `MAIN_HEAP_SIZE = Vector3(12.4, 1.0, 4.6)`. Sichtbare Ausdehnung x ∈ [−6.2, +6.2], z ∈ [8.7, 13.3], Oberkante ca. y = 1.0.
- **Navigations-Sperrfläche (inkl. 0,6 m Rand):** Rechteck x ∈ [−6.8, +6.8], z ∈ [8.1, 13.9]. Physische Kollision für Spieler: 5 überlappende Boxen entlang der Ellipse (Layer 1, Höhe 0,9 m), damit der Spieler nicht durch den Haufen läuft, aber an allen Seiten bis auf Greifreichweite herankommt.
- **Stichprobe für Kabelspawn** (`get_pile_sample_point(rng)`), deterministisch pro RNG-Seed:
  - `r = sqrt(rng.randf())`, `θ = rng.randf() * TAU`
  - `x = 6.2 * r * cos θ`, `z = 11.0 + 2.3 * r * sin θ`
  - `y = 0.04 + 0.86 * pow(max(0.0, 1.0 - r*r), 0.6) * rng.randf()`
  - Rückgabe `Vector3(x, y, z)`. Kabel liegen als gekrümmte Segmente um diese Punkte; der Haufen ist in der Mitte am höchsten und läuft zum Rand flach aus.
- **Sichtbarkeit:** 640 Kabel, 20 Reihenfarben aus `color_config.json`, leuchtende Emissive-Materialien (Energie 1,5–2,2) plus Glow; Stecker mit Markierungsbändern (A keins, B 1 Ring, C 2 Ringe, D 5 Punkte) am Kabelende; im Farbenblind-Modus Buchstabenlabel am Stecker (Kabelmodul). Das Kabelmodul verwaltet Rendering/Physik; die Welt liefert nur Zentrum, Größe, Stichprobe und Kollisionsfläche.
- **Kabelanzahl:** Pro Unterrack genau so viele Kabel wie Ports (Summe 640). Keine zusätzlichen interaktiven Kabel außerhalb des Haufens. Deko-Schlaufen (6.1) sind klar getrennt und nicht anvisierbar.

---

## 8. Kollisionen, Begehbarkeit, Roboternavigation

- **Kollisions-Layer:** 1 = Welt (Boden, Wände, Racks, Pfeiler, Haufen, Möbel), 2 = Spieler, 3 = Roboter, 4 = Kabel-Proxys (falls nötig).
- **Boden:** statische Box/Plane y = 0, gesamte Halle.
- **Wände:** 4 Boxen (Dicke 0,3 m) außerhalb der Innenmaße; Decke bei y = 11,0.
- **Racks:** 77 einzelne Boxen (5.1).
- **Haufen:** 5 Boxen (Abschnitt 7).
- **Pfeiler:** 4 Zylinder/Boxen (6.1).
- **Leitstand-Pult** und **Shop-Kiosk**, **Technikschränke** (6.5) als Boxen. Sitzsäcke/Deko ohne Kollision.
- **Begehbare Fläche:** alle Gänge, Vorplatz außerhalb des Haufens, Bereich vor Racks (0,6 m Abstand reicht für den Spieler; Kapselradius ≤ 0,4 m).
- **Navigationsraster für Roboter:** 0,5-m-Raster über x ∈ [−25,25], z ∈ [−19,19]; blockiert, wenn eine Zelle näher als 0,55 m an Rack-Boxen, Haufen-Sperrfläche, Pfeilern, Pult, Shop, Technikschränken oder 0,6 m an Wänden liegt. 8-Nachbar-A*, kein Diagonal-Quetschen durch Ecken, danach Sichtlinien-Glättung. `find_path(from, to)` projiziert Start/Ziel auf die nächste freie Zelle und liefert `PackedVector3Array` mit y = 0,0 (Roboter heben sich selbst auf Hover-Höhe). Falls kein Pfad: leere Liste; Aufrufer bleibt stehen.
- **Engste roboter-taugliche Stellen:** Quergänge 4,05 m, Haufen-Südseite ≥ 2,9 m bis zum Spawn, Haufen-Nordseite 1,6 m (3 Zellen) — ausreichend für Radius 0,55 m.
- **Spieler-Kapsel:** Radius 0,35 m, Höhe 1,8 m (Spielermodul). Rack-Front ist bis auf 0,5 m begehbar; Interaktionsreichweite Basis ≥ 3,0 m.

---

## 9. Wegfindung für Spieler & Roboter (Übersicht)

- **Reihe → Gang:** Jede Reihe ist von Süden (Front, +Z) und Norden (Rückseite, −Z) über Quergänge erreichbar. Der Haupteingang liegt im Süden; von dort führen der West-/Ost-Rand um den Haufen oder der Weg über die Querachse z ≈ 15,5 zu den Längsgängen x = ±11,8 und 0.
- **Kabel holen:** Spieler/Helfer starten am Haufen (Süd-Vorplatz), laufen durch einen Längsgang nach Norden und biegen in den passenden Quergang zur Reihe ab. Die Reihe steht auf dem Reihenschild, dem Deckenbuchstaben, dem Bodenlabel und dem Rack-Schild.
- **Robot-Docks:** Südwand Ost (6.5). Roboter pendeln zwischen Dock, Haufenrand (Sample-Punkt mit y = 0) und `get_rack_front_position(rack_id)`.

---

## 10. Zustandsvisuals (Welt liest `GameState`, keine eigene Simulation)

Die Welt simuliert nichts; sie liest `GameState.racks[rack_id]`, `GameState.row_progress`, `GameState.hall_online` und reagiert auf `Events`. Schwellwerte kommen aus `config/balance.json` (`disturbances.heat_warn_threshold`, `disturbances.dust_warn_threshold`), nicht aus Magic Numbers.

| Zustand | Visualisierung |
|---|---|
| **Staub** (`rack.dust` 0–1) | Halbtransparente Staubschicht (Ebene/Overlay `#C9B48C`, Alpha = 0,55 × dust) über Portfeld und Lüftungsgitter; trübe, gedimmte Port-LEDs (Helligkeit × (1 − 0,6 × dust)); kleine Staubflocken (MultiMesh/GPUParticles, max. 4 pro Rack, nur sichtbar ab dust > 0,25). |
| **Hygiene-Anzeige** | Erster 5-Segment-Balken der Mini-Anzeige: Füllstand = `1 − dust`; Farbe lerp `#4FF0C8` → `#FFB23F` → `#FF4A3D`. |
| **Hitze** (`rack.heat` 0–1) | Zweiter 5-Segment-Balken: Füllstand = heat, Farbe lerp `#59B8FF` → `#FFB23F` → `#FF4A3D`. Ab `heat_warn_threshold`: rote Warn-LED blinkt an der Rack-Oberkante (Frequenz 2 Hz), Hitzeflimmern über dem Rack (transparente, hochscrollende Shader-Quads mit Noise, y 2,2–3,1, Alpha = clamp((heat − Schwelle) × 1,4, 0, 0,35); max. 1 Shader-Quad pro heißem Rack). |
| **Link / Speed** | Dritter 5-Segment-Balken: Füllstand = belegte Ports / Ports; Farbe = Reihenfarbe; bei gebrochener Verbindung (Port `quality < 0.99`) blinkt das mittlere Segment weiß/bernstein. |
| **Wackelkontakt** | Port-LED des betroffenen Ports blinkt bernstein/weiß (1,5 Hz); Kabel selbst steht laut Kabelmodul leicht aus dem Port; Unterrackschild-Unterstreichung flackert leicht, solange ein loses Kabel im Rack steckt. |
| **Unterrack fertig** (`rack.completed`) | Leuchtlinie am Rack (Sockel/Kanten) geht von dezent auf volle Reihenfarbe (Emission 2,4); Rack-Schildrahmen leuchtet; alle Port-LEDs ruhig in Reihenfarbe. |
| **Reihe fertig** (`Events.row_completed(row)`) | 3,0 s Lichtwelle von links nach rechts über alle Racks der Reihe (Kanten + LED-Leisten), Reihenschild und Trassenstreifen flammen in Reihenfarbe auf, temporäres OmniLight (Reihenfarbe, Energie 2,5, Reichweite 9) blendet über 4 s aus. Danach bleibt die Reihe dauerhaft in „Online“-Optik (Leuchtstreifen der Trasse in Reihenfarbe). |
| **Halle online** (`Events.hall_online`) | 6,0 s Welle über alle 20 Reihen in Alphabet-Reihenfolge (A→T): Rack-Kanten, Trassen, Schilder, Deckenbuchstaben pulsieren; Bernstein-Wandband wechselt in langsam fließendes Regenbogen-/Reihenfarben-Schimmer; Ambient-/Pile-Licht +25 % für 6 s; danach bleibt ein ruhiger, hellerer „Online“-Zustand mit grünem/mintfarbenem Türlicht. |
| **Kabel-Aktionen** | Welt muss keine Kabelphysik visualisieren; Audio/Partikel für Einrasten/Ablehnen kommen aus Kabel- und UI-Modul. Welt kann `Events.rack_cleaned` / `rack_vented` für kurze Staubwolken- bzw. Kühlwellen-Impulse am Rack nutzen (optional). |
| **Leitstand-Display** | Zeigt Gesamtfortschritt in % (aus `GameState.row_progress` / `sorted_count / total_ports`), eigenes minimalistisches Design, keine Originalgrafik. |

Alle Zustandsvisuals müssen auch im Farbenblind-Modus über Form/Text unterscheidbar bleiben: Schilder tragen immer Klartext-ID und Markierungssymbol; Statusbalken haben feste Positionen.

---

## 11. Verbindliche World-API (`DataCenter`)

Datei: `res://scripts/world/data_center.gd`, `class_name DataCenter`, extends `Node3D`.
Szene: `res://scenes/world/data_center.tscn`. Der Wurzelknoten ist in Gruppe `"world"`. Andere Module finden die Welt mit `get_tree().get_first_node_in_group("world")` und rufen die Methoden über `has_method()`-sichere Nutzung auf. Alle Methoden sind lesend und werden im Hauptthread aufgerufen.

```gdscript
# --- Konstanten (Klassennamen in DataCenter) ---
const HALL_MIN := Vector3(-26.0, 0.0, -20.0)
const HALL_MAX := Vector3(26.0, 11.0, 20.0)
const COLUMN_X: Array[float] = [-17.7, -5.9, 5.9, 17.7]
const BAND_Z: Array[float] = [-14.0, -9.0, -4.0, 1.0, 6.0]
const RACK_SIZE := Vector3(1.15, 2.20, 0.95)
const TRAY_Y := 3.35
const MAIN_HEAP_CENTER := Vector3(0.0, 0.0, 11.0)
const MAIN_HEAP_SIZE := Vector3(12.4, 1.0, 4.6)   # X-Durchmesser, Höhe, Z-Durchmesser
const SPAWN_POINT := Vector3(0.0, 0.1, 17.2)
const SHOP_TERMINAL_POS := Vector3(-4.9, 1.2, 18.3)
const CONSOLE_POS := Vector3(-10.0, 1.2, 18.6)

# --- Spieler / Orientierung ---
func get_spawn_transform(peer_id: int = 1) -> Transform3D
# Online: Spawn-Slot = stabiler color_index des Spielers (auch bei Late Join kollisionsfrei); offline: peer_id-basiert.
func get_shop_terminal_position() -> Vector3
func get_console_position() -> Vector3
func get_robot_dock(slot: int) -> Vector3

# --- Racks & Ports ---
func get_rack_transform(rack_id: String) -> Transform3D
# Ursprung = Rackmitte auf dem Boden (y=0), +Z = Front, yaw=0.
func get_rack_front_position(rack_id: String) -> Vector3
# Begehbarer Standpunkt 1,25 m vor der Rackfront, y=0 (für Roboter/Spieler).
func get_rack_sign_position(rack_id: String) -> Vector3
# Weltzentrum des Unterrackschilds (für Scanner-Hervorhebung).
func get_rack_tray_anchor(rack_id: String) -> Vector3
# (rackX, 3.35, bandZ - 0.12)
func get_port_transform(rack_id: String, port: Variant) -> Transform3D
# port = Port-ID ("AA-P01") oder Index (int, 0-basiert).
# Ursprung = Portmündung in Weltkoordinaten, +Z zeigt aus dem Rack heraus.
func get_rack_port_positions(rack_id: String) -> Array[Vector3]
# Alle Portmündungen in Index-Reihenfolge (0..ports-1).

# --- Reihen ---
func get_row_transform(row: String) -> Transform3D
# Cluster-Mittelpunkt (colX, 0, bandZ), yaw=0.
func get_row_center(row: String) -> Vector3
func get_row_sign_position(row: String) -> Vector3

# --- Kabelhaufen ---
func get_pile_center() -> Vector3
func get_pile_size() -> Vector3
func get_pile_sample_point(rng: RandomNumberGenerator) -> Vector3

# --- Interaktion (analytisch oder Raycast, ohne Kabel-Proxys) ---
func get_rack_interaction(camera_origin: Vector3, camera_dir: Vector3, max_distance: float = 5.0) -> Dictionary
# Rückgabe:
# { "hit": bool, "kind": "none"|"rack"|"loose", "rack_id": String, "port_id": String,
#   "loose_cable_id": int (-1 wenn keins), "distance": float, "position": Vector3, "normal": Vector3 }
# "loose": Strahl traf ein Rack und der Treffer liegt ≤ 0,24 m an einem Port mit lockerem Kabel
#          (GameState.racks[rack_id].ports[i].occupied und quality < 0.99).
# "rack":  Strahl traf ein Rack (Front/Seite); port_id = nächstgelegener Port oder "".
# "none":  kein Rack im Strahl / außerhalb max_distance.

# --- Navigation ---
func is_walkable(x: float, z: float) -> bool
func find_path(from: Vector3, to: Vector3) -> PackedVector3Array
# A* auf 0,5-m-Raster (Abschnitt 8); y=0; leere Liste, wenn kein Pfad.
```

**Fehlerverhalten der API:** Unbekannte `rack_id`/`row`/`port` dürfen keine Exceptions werfen; gib eine sinnvolle Ersatztransformation (z. B. `Transform3D.IDENTITY`) zurück und gib eine `push_warning`-Meldung aus. `get_rack_interaction` muss auch ohne initialisierte Physikwelt (z. B. im Headless-Test) funktionieren — bevorzugt analytischer Strahl-/Box-Test gegen die Rack-Boxen.

**Weitere Pflichtpunkte für das Weltmodul:**
- Welt in `_ready()` aus `ConfigDB` aufbauen (Reihen, Unterracks, Ports, Farben, Markierungen), nicht aus fest verdrahteten 77 Rack-Namen. Die Tabelle in 4.2 ist die Standard-Config.
- `Events.row_completed(row, bonus)`, `Events.hall_online(...)`, `Events.game_reset()` und `Events.settings_changed()` abonnieren bzw. Zustand pollen; keine doppelten Animationen bei bereits fertigen Reihen nach Laden/Snapshot.
- Sichtbarkeitsmerkmale aus Abschnitt 13 erfüllen.
- Gruppe `"world"` setzen; Kollisions-Layer 1 für alle statischen Kollisionen.

---

## 12. Godot-Umsetzungsvorgaben & Performance-Budget

- **Renderer:** Forward+ (Projekt), GDScript. Keine externen Assets nötig; alle Meshes prozedural (`BoxMesh`, `CylinderMesh`, `QuadMesh`, `PrismMesh`, `ImmediateMesh`/`ArrayMesh`, `MultiMeshInstance3D`). Materialien als `StandardMaterial3D`/`ShaderMaterial` im Code. Keine kopierten Texturen, Modelle, Sounds, Logos.
- **Struktur:** `scenes/world/data_center.tscn` + `scripts/world/data_center.gd`. Unterordner `scripts/world/` für Helfer (z. B. `hall_builder.gd`, `rack_view.gd`, `sign_factory.gd`, `nav_grid.gd`, `world_fx.gd`) sind erlaubt. Module außerhalb von `scripts/world/**` und `scenes/world/**` bleiben unverändert.
- **Batching:** Bodenplatten, Gitter, Wandpaneele, Träger, Trassensprossen, Geländer, Decken-Kabelschlaufen als `MultiMeshInstance3D`; Rackkörper nach Möglichkeit als MultiMesh (Fronten/Schilder/Status bleiben pro Rack). Rack-Schilder/IDs als `Label3D` mit `no_depth_test = false`, `fixed_size = false`, `font_size` so, dass sie ab 15 m lesbar sind; `outline_size` für Kontrast. Zeichenaufwand im Budget halten (Label3D-Anzahl: 77 Unterrackschilder + 20 Reihenschilder + 20 Deckenbuchstaben + 20 Bodenlabels + Wegweiser ≈ 145; das ist akzeptabel, aber keine zusätzlichen Pro-Rack-Textlabeln).
- **Statisches Budget:** ≤ 350 Draw Calls für die Welt ohne Kabel, ≤ 250k Dreiecke statisch, ≤ 36 echte Lichter, ≤ 1 Schattenlicht, ≤ 8 dynamische Partikelsysteme gleichzeitig, keine Echtzeit-GI, keine Spiegel-Render-Targets. Rack-Zustandsvisuals teilen sich Materialien; heiße Racks max. 1 Shader-Quad; Staub max. 1 Overlay + 1 Partikelsystem pro Rack (Partikel nur bei Bedarf sichtbar).
- **Laufzeit:** Zustandsupdate (Dust/Heat/LEDs) max. 5 Hz gebündelt; Animationen (Puls, Flackern, Lichtwellen) im `_process` mit Delta. Weltaufbau in `_ready()` < 1,5 s.
- **Qualitätsstufen:** `GameState.get_setting("graphics_quality", 2)` (0 = Niedrig, 1 = Mittel, 2 = Hoch). Niedrig: SSR/Volumetric Fog/SSAO aus, weniger Partikel, weniger Deko-Kabel; Hoch: alles an. Die Welt muss alle Stufen ohne Fehler starten.
- **Kamera-Startblick:** Spawn bei (0, 0.1, 17.2) mit Blick nach −Z zeigt: glänzenden Boden mit Fugen/Gittern, zentralen Kabelhaufen, dahinter die Reihen Q–T mit Schildern, darüber Deckenbuchstaben, Trassen, Reihenschilder weiterer Bänder, Laufsteg, Dachbinder, bernsteinfarbenes Wandband und bunte Glow-Akzente. Dieser Blick muss die Referenzstimmung (dunkelblau, warme Akzente, leuchtende Kabel, große Halle) erkennbar treffen.
- **Headless-Test:** Die Welt muss mit `godot --headless --path .` fehlerfrei laden (keine Parser-/Laufzeitfehler, keine fehlenden Nodes). Ein kleiner Check (z. B. Aufbau im `_ready`) darf keine Rendersachen erzwingen.

---

## 13. Abnahmeliste / Sichtbarkeitsmerkmale

Die fertige Halle gilt als spec-konform, wenn die folgenden Punkte erfüllt sind. Status: umgesetzt und durch Welt-API-Test, QA-Szenen und Screenshots geprüft.

- [x] Halle 52 × 40 × 11 m, Spawn (0, 0.1, 17.2), Blick −Z, komplett begehbar, Wände/Decke/Boden dicht.
- [x] **20 Reihen A–T** an den Tabellenpositionen (4 Spalten × 5 Bänder), **77 Racks**, **640 Kabel**; H/N/S mit 3, alle anderen mit 4 Unterracks; Ports 6/8/10/12 laut Config.
- [x] Alle Rack-IDs im Schema `Reihenbuchstabe + Unterbuchstabe` (AA…TD), lückenlos; Unterrackschilder zeigen ID, Reihenfarbstreifen und Markierungssymbol.
- [x] Große Reihenschilder an jedem Clusterkopf mit Reihenbuchstabe, Bereich (z. B. „AA–AD“) und Markierungs-Chips; zusätzlich Deckenbuchstaben, Bodenlabels und Wegweiser.
- [x] Rackfarben und Markierungen kommen aus `ConfigDB`/`color_config.json`; keine hartcodierten Ersatzfarben.
- [x] Zentraler Kabelhaufen bei (0, 0, 11.0), 12,4 × 4,6 × 1,0 m, Kollision und Navigationssperre; `get_pile_sample_point` deterministisch.
- [x] Kabeltrassen auf y = 3,35 über jeder Reihe, `get_rack_tray_anchor` korrekt; Portpositionen/Transformationen exakt nach 5.1.
- [x] Boden reflektierend mit 2-m-Raster und dunklen Gitterstreifen vor/hinter jeder Reihe; Reihen-Farbstreifen und Bodenlabels lesbar.
- [x] Dunkelblaue Paneele, umlaufendes bernsteinfarbenes Leuchtband bei y = 4,25, warme Wandaufhellung, 4 Service-Pfeiler mit orangem Ring, Dachbinder, Laufsteg + Querbrücke, hängende Deko-Kabelschlaufen (y ≥ 5,6, nicht interaktiv).
- [x] Leitstand mit Display/Pult, Shop-Kiosk „Kabelbörse“ bei (−4,9, 18,7), Techniknische und 6 Roboter-Docks vorhanden.
- [x] Zustandsvisuals für Staub, Hitze, Wackelkontakt, volle Unterracks, fertige Reihen, Halle online und Leitstand-Prozentanzeige funktionieren und respektieren `balance.json`-Schwellen.
- [x] `find_path` findet zuverlässig Wege zwischen Docks, Haufenrand und jeder Rackfront; `get_rack_interaction` erkennt Racks und lose Kabel.
- [x] Keine Originalnamen, -logos, -schriftzüge oder -texte (kein „Untangle The Internet“, kein „Loudbox“, kein „S1“–„S5“).
- [x] Headless-Start ohne Fehler; 60-FPS-Budget eingehalten (Abschnitt 12).

---

## 14. Zahlen-Nachweis

- Reihen: 20 (A–T), Bänder: 5, Spalten: 4 → 20 Cluster.
- Racks: 17 Reihen × 4 + 3 Reihen × 3 (H, N, S) = 68 + 9 = **77**.
- Ports/Kabel: A 32, B 32, C 24, D 32, E 32, F 40, G 32, H 24, I 32, J 32, K 40, L 32, M 32, N 24, O 32, P 48, Q 32, R 32, S 24, T 32 → **640**.
- Haufen: 640 Kabel, 20 Farben; Kabel pro Unterrack = dessen Portzahl (6, 8, 10 oder 12).
- Spawn-Slots: 6 (Koop bis 6 Spieler).
