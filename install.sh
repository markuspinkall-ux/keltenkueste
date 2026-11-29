#!/bin/sh
# Keltenküste – Installation per Terminal:
#   curl -fsSL https://raw.githubusercontent.com/markuspinkall-ux/keltenkueste/main/install.sh | sh
set -e
URL="https://github.com/markuspinkall-ux/keltenkueste/releases/latest/download/keltenkueste-x86_64.rpm"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
echo "Lade Keltenküste herunter …"
curl -fL --progress-bar -o "$TMP/keltenkueste-x86_64.rpm" "$URL"
echo "Installiere …"
if command -v dnf >/dev/null 2>&1; then
  sudo dnf install -y "$TMP/keltenkueste-x86_64.rpm"
elif command -v zypper >/dev/null 2>&1; then
  sudo zypper --non-interactive install --allow-unsigned-rpm "$TMP/keltenkueste-x86_64.rpm"
else
  sudo rpm -Uvh "$TMP/keltenkueste-x86_64.rpm"
fi
echo "Fertig! Starten über das Startmenü oder mit: keltenkueste"
