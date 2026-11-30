#!/bin/sh
# Celtic Gods – Installation per Terminal (ohne sudo, für den aktuellen Benutzer):
#   curl -fsSL https://raw.githubusercontent.com/markuspinkall-ux/keltenkueste/main/install.sh | sh
# Deinstallation:
#   curl -fsSL https://raw.githubusercontent.com/markuspinkall-ux/keltenkueste/main/install.sh | sh -s -- --uninstall
set -e

GODOT_VERSION="4.5.1"
GODOT_URL="${GODOT_URL:-https://github.com/godotengine/godot/releases/download/${GODOT_VERSION}-stable/Godot_v${GODOT_VERSION}-stable_linux.x86_64.zip}"
SRC_URL="${SRC_URL:-https://github.com/markuspinkall-ux/keltenkueste/archive/refs/heads/main.tar.gz}"

DATA="${XDG_DATA_HOME:-$HOME/.local/share}"
DIR="$DATA/celtic-gods"
BIN="$HOME/.local/bin"
APPS="$DATA/applications"
ICONS="$DATA/icons/hicolor/256x256/apps"

# Alte Installation unter dem früheren Namen „Keltenküste“ entfernen
rm -rf "$DATA/keltenkueste"
rm -f "$BIN/keltenkueste" "$APPS/keltenkueste.desktop" "$ICONS/keltenkueste.png"

if [ "$1" = "--uninstall" ]; then
  rm -rf "$DIR"
  rm -f "$BIN/celtic-gods" "$APPS/celtic-gods.desktop" "$ICONS/celtic-gods.png"
  echo "Celtic Gods wurde entfernt."
  exit 0
fi

[ "$(uname -m)" = "x86_64" ] || { echo "Nur für x86_64 verfügbar."; exit 1; }
command -v curl >/dev/null || { echo "Bitte zuerst curl installieren."; exit 1; }
command -v tar >/dev/null || { echo "Bitte zuerst tar installieren."; exit 1; }

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

echo "==> Lade Spieldaten (ca. 80 MB) …"
curl -fL --progress-bar -o "$TMP/spiel.tar.gz" "$SRC_URL"

echo "==> Lade Godot-Laufzeit $GODOT_VERSION (ca. 70 MB) …"
curl -fL --progress-bar -o "$TMP/godot.zip" "$GODOT_URL"

echo "==> Entpacke …"
mkdir -p "$TMP/src"
tar -xzf "$TMP/spiel.tar.gz" -C "$TMP/src" --strip-components=1
if command -v unzip >/dev/null; then
  unzip -q -o "$TMP/godot.zip" -d "$TMP/godot"
else
  python3 -m zipfile -e "$TMP/godot.zip" "$TMP/godot"
fi

rm -rf "$DIR"
mkdir -p "$DIR" "$BIN" "$APPS" "$ICONS"
mv "$TMP/src" "$DIR/spiel"
rm -rf "$DIR/spiel/tools" "$DIR/spiel/packaging" "$DIR/spiel/export_presets.cfg"
mv "$TMP"/godot/Godot_v*_linux.x86_64 "$DIR/godot"
chmod +x "$DIR/godot"

echo "==> Bereite 3D-Modelle und Texturen auf (einmalig, 1–3 Minuten) …"
"$DIR/godot" --headless --path "$DIR/spiel" --import >"$DIR/import.log" 2>&1 || {
  echo "Aufbereitung fehlgeschlagen, siehe $DIR/import.log"; exit 1; }

cat > "$BIN/celtic-gods" <<EOS
#!/bin/sh
exec "$DIR/godot" --path "$DIR/spiel" "\$@"
EOS
chmod +x "$BIN/celtic-gods"

cp "$DIR/spiel/icon.png" "$ICONS/celtic-gods.png"
cat > "$APPS/celtic-gods.desktop" <<EOS
[Desktop Entry]
Type=Application
Name=Celtic Gods
GenericName=Göttersimulation
Comment=Sei der Gott eines keltischen Inselvolkes
Exec=$BIN/celtic-gods
Icon=celtic-gods
Terminal=false
Categories=Game;StrategyGame;
EOS
command -v update-desktop-database >/dev/null && update-desktop-database "$APPS" 2>/dev/null || true

echo ""
echo "Fertig! Celtic Gods starten über das Startmenü oder im Terminal mit:  celtic-gods"
case ":$PATH:" in *":$BIN:"*) ;; *) echo "(Hinweis: $BIN ist nicht im PATH – sonst direkt: $BIN/celtic-gods)";; esac
