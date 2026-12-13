# Kino

Eigene Filmbibliothek für den Mac im Apple-TV-Look. SwiftUI, SwiftData, AVKit.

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

## Geplant

- Version 2: DVD-Import (Laufwerk erkennen, mit ffmpeg in MP4 umwandeln, Fortschritt anzeigen). Nur DVDs ohne Kopierschutz.
- Version 3: Cover und Beschreibungen über die TMDB-API
