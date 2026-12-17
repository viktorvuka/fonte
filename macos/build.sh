#!/bin/zsh
# Compile Fonte.app. Identifiant à changer pour votre propre version : FONTE_ID=com.example.fonte ./build.sh
set -e
ID=${FONTE_ID:-io.github.fonte}
ICI=${0:A:h}
CIBLE=${FONTE_SORTIE:-"$ICI/../Fonte.app"}
APP="$(mktemp -d)/Fonte.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
# Même recherche de SDK que Temps : le premier où SwiftUI compile.
SDK=${FONTE_SDK:-}
if [ -z "$SDK" ]; then
  ESSAI=$(mktemp -d)/essai.swift
  print 'import SwiftUI\nstruct V: View { @State var a = 0; var body: some View { Text("") } }' > "$ESSAI"
  for s in "$(xcrun --show-sdk-path)" $(ls -d "$(dirname "$(xcrun --show-sdk-path)")"/MacOSX[0-9]*.sdk | sort -V -r); do
    swiftc -sdk "$s" -typecheck -target arm64-apple-macos14 "$ESSAI" 2>/dev/null && { SDK=$s; break; }
  done
fi
swiftc -sdk "$SDK" -O -parse-as-library -target arm64-apple-macos14 "$ICI"/Fonte.swift "$ICI"/Bibliotheque.swift "$ICI"/Moteur.swift "$ICI"/Forme.swift "$ICI"/Auto.swift "$ICI"/Projets.swift "$ICI"/Planches.swift "$ICI"/Systeme.swift "$ICI"/Theme.swift "$ICI"/Catalogue.swift "$ICI"/Plateau.swift "$ICI"/MisesAJour.swift ${=FONTE_SWIFTFLAGS:-} -o "$APP/Contents/MacOS/Fonte"
cp "$ICI/../affinity/"*.js "$APP/Contents/Resources/"
cp "$ICI/icon/Fonte.icns" "$ICI/fonderies.json" "$APP/Contents/Resources/"
# Anglais dans en.lproj. Les clés sont en français : fr.lproj garde une table vide, sinon le français retomberait sur l'anglais.
mkdir -p "$APP/Contents/Resources/fr.lproj" "$APP/Contents/Resources/en.lproj"
cp "$ICI/en.lproj/"*.strings "$APP/Contents/Resources/en.lproj/"
print "/* Clés en français. */" > "$APP/Contents/Resources/fr.lproj/Localizable.strings"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>Fonte</string>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>CFBundleIdentifier</key><string>$ID</string>
  <key>CFBundleExecutable</key><string>Fonte</string>
  <key>CFBundleIconFile</key><string>Fonte</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0.1</string>
  <key>CFBundleVersion</key><string>1.0.1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>NSAppleEventsUsageDescription</key><string>Lire le fichier ouvert dans InDesign, Illustrator ou Photoshop pour activer ses polices.</string>
</dict></plist>
PLIST
codesign --force --sign "${FONTE_SIGN:--}" "$APP"
rm -rf "$CIBLE" && mv "$APP" "$CIBLE"; echo "$CIBLE"
