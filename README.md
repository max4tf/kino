# Kino

Eigene Filmbibliothek für den Mac, Dark Mode. SwiftUI, SwiftData, AVKit, ffmpeg.

## Version 1

- Mediathek mit großem Bereich oben, „Weiterschauen“, „Zuletzt hinzugefügt“ und „Heimvideos“
- Ansichten für Filme, Zuletzt hinzugefügt und Heimvideos, dazu eine Suche
- Player in eigenem Fenster (Vollbild, Bild-in-Bild); merkt sich, wo du warst
- Vorschaubilder und Laufzeit werden automatisch aus den Videos gelesen
- Titel und Jahr werden aus dem Dateinamen erkannt, z. B. `Salzwind (2021).mp4`
- Details bearbeiten: Titel, Jahr, Genre, Film oder Heimvideo

Die Videos liegen in `~/Movies/Kino/`. Neue Dateien kommen per Drag & Drop ins Fenster, über ⌘O oder du legst sie direkt in den Ordner und klickst auf „Aktualisieren“.

## Einrichten

```bash
brew install xcodegen ffmpeg
xcodegen generate
open Kino.xcodeproj
```

In Xcode oben das Ziel „My Mac“ wählen und ⌘R drücken.

`Kino.xcodeproj` wird aus `project.yml` erzeugt und gehört nicht ins Repo. Neue Swift-Dateien anlegen, dann `xcodegen generate` erneut ausführen.

## GitLab

```bash
git init
git add .
git commit -m "Kino: Version 1"
git branch -M main
git remote add origin git@gitlab.com:<DEIN-NAME>/kino.git
git push -u origin main
```

Videodateien sind in `.gitignore` ausgeschlossen.

## App weitergeben

Jeder Push auf `main` (außer reine README-Änderungen) baut die App und veröffentlicht sie automatisch als neues Release `v0.1.<Build-Nummer>` mit `Kino.dmg`. Installierte Apps holen sich das beim nächsten Start.

Ein Release mit Download-Link: auf GitHub unter „Releases“ → „Draft a new release“ einen neuen Tag mit höherer Version anlegen (z. B. `v0.1.1`) und „Publish release“ klicken. Nach ein paar Minuten hängt die DMG am Release. Die App ist nicht von Apple notarisiert: Beim ersten Start auf einem anderen Mac einmal in Systemeinstellungen → Datenschutz & Sicherheit auf „Dennoch öffnen“ klicken.

## Automatische Updates

Beim Start prüft Kino, ob es auf GitHub ein neueres Release gibt (`releases/latest`). Ist eins da, lädt die App die DMG im Hintergrund und zeigt unten rechts „Neu starten“. Wer nicht neu startet, bekommt das Update beim nächsten Beenden installiert. Manuell: Kino → „Nach Updates suchen …“.

Voraussetzung: Die App liegt im Ordner „Programme“ (bzw. einem Ordner mit Schreibrechten). Beim Starten aus Xcode (Debug) wird nicht geprüft.

Neue Version veröffentlichen: neues Release mit höherer Versionsnummer anlegen, z. B. `v0.1.1`.

## Importieren

„Importieren“ (⌘O) oder Dateien ins Fenster ziehen. MP4, M4V und MOV werden direkt kopiert. MKV und andere Formate (AVI, WebM, M2TS, MPG …) wandelt Kino mit ffmpeg in MP4 um: H.264/HEVC wird ohne Qualitätsverlust übernommen, alles andere neu kodiert, Ton als AAC. ISO-Dateien von Video-DVDs bindet Kino im Hintergrund ein, wandelt jeden Titel ab ca. 50 MB in ein eigenes MP4 um und hängt die ISO danach wieder aus. Kopiergeschützte ISOs werden erkannt und abgelehnt. Fortschritt und Restzeit stehen unten rechts.

ffmpeg steckt in der App (Apple Silicon). Auf Intel-Macs wird ein über Homebrew installiertes ffmpeg genutzt.

## Geplant

- Version 2: DVD-Import (Laufwerk erkennen, mit ffmpeg in MP4 umwandeln, Fortschritt anzeigen). Nur DVDs ohne Kopierschutz.
- Version 3: Cover und Beschreibungen über die TMDB-API
