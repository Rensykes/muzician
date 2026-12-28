#!/usr/bin/env bash
# Rigenera icone e splash di tutte le piattaforme da assets/branding/icon-lime.jpg
# (icona di installazione) e icon-mint.jpg (icona del tema Mint). Solo su macOS.
set -euo pipefail
cd "$(dirname "$0")/.."
trap 'echo "Icone non rigenerate: il passo qui sopra è fallito." >&2; exit 2' ERR

for tool in swift flutter dart; do
  if ! command -v "$tool" >/dev/null; then
    echo "Non trovo $tool nel PATH." >&2
    exit 2
  fi
done

echo "Dipendenze"
flutter pub get >/dev/null

echo "Icone Android, icona Mint per iOS, immagine dello splash"
swift scripts/app_icons.swift sources

echo "Icone Lime per iOS, web, macOS e Windows"
# flutter_launcher_icons cambia per errore anche impostazioni del progetto Xcode
# che non sono icone: dopo il suo giro il progetto torna com'era.
project=ios/Runner.xcodeproj/project.pbxproj
backup=$(mktemp)
cp "$project" "$backup"
trap 'cp "$backup" "$project"; rm -f "$backup"' EXIT
dart run flutter_launcher_icons

# Le icone maskable del web hanno bisogno di più margine: si rifanno dopo.
swift scripts/app_icons.swift maskable

echo "Splash"
dart run flutter_native_splash:create
# A ogni giro lo strumento aggiunge righe vuote a web/index.html: ne resta una.
page=$(awk 'NF || filled { print } { filled = NF }' web/index.html)
printf '%s\n' "$page" > web/index.html

echo "Fatto. Controlla le modifiche con git diff."
