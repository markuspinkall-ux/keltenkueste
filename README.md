# Keltenküste

Echtzeit-Aufbaustrategie (Prototyp, Godot 4.5): Gründe an einer keltischen Küste eine Kolonie –
Holz fällen, Gold fördern, Wild jagen, Fachwerkhäuser, Gehöft, Sägewerk und Waffenschmiede bauen.

## Installation (jede x86_64-Linux-Distribution, ohne sudo)

```sh
curl -fsSL https://raw.githubusercontent.com/markuspinkall-ux/keltenkueste/main/install.sh | sh
```

Lädt die Spieldaten und die Godot-4.5.1-Laufzeit, installiert nach `~/.local/share/keltenkueste`,
legt einen Startmenü-Eintrag und den Befehl `keltenkueste` an. Erneut ausführen = aktualisieren.

Deinstallieren:

```sh
curl -fsSL https://raw.githubusercontent.com/markuspinkall-ux/keltenkueste/main/install.sh | sh -s -- --uninstall
```

## RPM selbst bauen

Godot 4.5.1 mit Export-Templates, dann `./packaging/build.sh` → `build/keltenkueste-*.rpm`.

## Steuerung

WASD/Bildschirmrand: Kamera · Mausrad: Zoom · Q/E: drehen · Linksklick/Rahmen: auswählen ·
Rechtsklick: laufen, arbeiten, bauen, jagen · F1: Hilfe
