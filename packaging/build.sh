#!/bin/sh
# Baut Linux-Export und RPM.  Aufruf aus dem Projektordner:  ./packaging/build.sh
# Benötigt: godot (4.5.x) mit installierten Export-Templates, python3.
set -e
cd "$(dirname "$0")/.."
VERSION=0.1.0
RELEASE=1
GODOT=${GODOT:-godot}

mkdir -p build/linux
"$GODOT" --headless --path . --import
"$GODOT" --headless --path . --export-release "Linux" build/linux/keltenkueste.x86_64

R=build/rpmroot
rm -rf "$R"
install -Dm755 build/linux/keltenkueste.x86_64 "$R/opt/keltenkueste/keltenkueste.x86_64"
install -Dm644 build/linux/keltenkueste.pck    "$R/opt/keltenkueste/keltenkueste.pck"
install -Dm755 packaging/keltenkueste.sh       "$R/usr/bin/keltenkueste"
install -Dm644 packaging/keltenkueste.desktop  "$R/usr/share/applications/keltenkueste.desktop"
install -Dm644 packaging/icons/256.png         "$R/usr/share/icons/hicolor/256x256/apps/keltenkueste.png"
install -Dm644 packaging/icons/512.png         "$R/usr/share/icons/hicolor/512x512/apps/keltenkueste.png"
install -Dm644 packaging/LICENSES.txt          "$R/usr/share/licenses/keltenkueste/LICENSES.txt"

python3 packaging/build_rpm.py "$R" "build/keltenkueste-$VERSION-$RELEASE.x86_64.rpm" \
  --name keltenkueste --version "$VERSION" --release "$RELEASE" \
  --summary "Keltenküste – Kolonie-Aufbaustrategie an der keltischen Küste (Prototyp)" \
  --description "Echtzeit-Aufbaustrategie im Stil klassischer RTS-Spiele: Gründe an einer keltischen Küste eine Kolonie, fälle Holz, fördere Gold, jage Wild und errichte Fachwerkhäuser, Gehöfte, Sägewerk und Waffenschmiede. Prototyp." \
  --license "Proprietary" --group "Amusements/Games/Strategy/Real Time" \
  --own-dir /opt/keltenkueste --own-dir /usr/share/licenses/keltenkueste \
  --license-file /usr/share/licenses/keltenkueste/LICENSES.txt
