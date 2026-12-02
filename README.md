# Plattenwerk

Festplatten- und SSD-Zustand für den Mac – im Stil von CrystalDiskInfo.

- Reiter für jedes Laufwerk mit Ampel (Gut / Vorsicht / Schlecht)
- Zustand mit Restlebensdauer, Temperatur mit Tageshöchstwert
- Betriebsstunden, Einschaltvorgänge, gelesene/geschriebene Datenmenge
- komplette SMART-Tabelle (NVMe und SATA), Attributnamen auf Deutsch
- Menüleisten-Symbol mit Temperatur und Kurzübersicht
- Mitteilung, wenn ein Laufwerk schlechter wird; Prüfintervall einstellbar

Die Werte liest `smartctl` aus den smartmontools. Es wird in die App eingebaut, eine Installation ist nicht nötig.

## Installieren

1. Unter **Releases** die neueste `Plattenwerk.zip` laden und entpacken.
2. `Plattenwerk.app` in den Ordner *Programme* ziehen.
3. Die App ist nicht von Apple beglaubigt. Beim ersten Start deshalb im Terminal:
   `xattr -dr com.apple.quarantine /Applications/Plattenwerk.app`
   oder Rechtsklick → *Öffnen*.

## Hinweise

- Interne SSDs und NVMe-Laufwerke in Thunderbolt-Gehäusen liefern zuverlässig Werte.
- USB-Gehäuse geben SMART-Daten unter macOS oft nicht weiter – dann zeigt die App „keine SMART-Daten“.
- Läuft auf Apple-Silicon-Macs ab macOS 13.

## Selbst bauen

```
brew install smartmontools
scripts/build-app.sh
```

Jeder Push auf `main` baut die App automatisch über GitHub Actions und legt ein neues Release an.
