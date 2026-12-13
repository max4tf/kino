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

`Kino.xcodeproj` wird aus `project.yml` erzeugt und gehört nicht ins Repo.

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

## Abspielen

Kino spielt Videos mit einer eingebauten mpv-Abspiel-Technik (libmpv) ab: MP4, MKV, AVI, WebM, MPEG-2, M2TS und ISO-Dateien von Video-DVDs laufen direkt, ohne Umwandeln. Tonspuren und Untertitel lassen sich im Player umschalten. Bei ISOs wird der Hauptfilm (größter Titel) abgespielt; das DVD-Menü wird nicht angezeigt. Kopiergeschützte ISOs werden erkannt und nicht abgespielt.

Tastatur im Player: Leertaste (Pause), ←/→ (10 Sekunden), ↑/↓ (Lautstärke), F (Vollbild).

## Importieren

„Importieren“ (⌘O) oder Dateien ins Fenster ziehen. Dateien werden unverändert nach `~/Movies/Kino/` kopiert; Laufzeit und Vorschaubild ermittelt Kino mit dem eingebauten ffmpeg.

## Selbst bauen

Nur Apple Silicon, macOS 15 oder neuer.

```bash
brew install xcodegen mpv
xcodegen generate
open Kino.xcodeproj
```

Der GitHub-Build bündelt libmpv und ffmpeg mit allen Abhängigkeiten in die App und prüft vor jeder Veröffentlichung, ob eine MKV-Testdatei und eine Test-DVD als ISO abgespielt werden können.

## Geplant

- Cover und Beschreibungen über die TMDB-API
- DVD-Menüs bei ISO-Dateien
