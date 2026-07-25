#!/bin/bash
# Construit PhraseCounterApp.app avec une identité de signature STABLE.
#
# Pourquoi ce script existe : lancer l'app via `swift run` recompile un
# binaire nu à chaque fois, avec une signature ad-hoc DIFFÉRENTE à chaque
# build (empreinte basée sur le contenu). macOS (TCC) associe les
# autorisations qu'on lui accorde (Accessibilité, accès au Group Container
# de djay pour la lecture de la bibliothèque) à cette identité — donc
# chaque recompilation via `swift run` ressemble à une "nouvelle app" et
# refait redemander la permission depuis zéro. C'est ça, la boucle de
# permission.
#
# Ce script construit un vrai bundle .app avec un CFBundleIdentifier FIXE,
# puis le signe avec ce même identifiant à chaque fois (`codesign --sign -
# --identifier <fixe>`) : tant qu'on relance CE script (pas `swift run`)
# pour reconstruire, macOS voit la même identité d'une fois sur l'autre et
# les autorisations déjà accordées survivent.
#
# Usage : ./scripts/build-app.sh
# Résultat : ./build/PhraseCounterApp.app (prêt à lancer/copier ailleurs)

set -euo pipefail
cd "$(dirname "$0")/.."

readonly BUNDLE_ID="com.yannick-djay-phrase-tool.phrasecounterapp"
readonly APP_NAME="PhraseCounterApp"
readonly BUILD_DIR="build"
readonly APP_BUNDLE="$BUILD_DIR/$APP_NAME.app"

echo "→ Compilation (release)…"
swift build -c release --product "$APP_NAME"

readonly BINARY_PATH=".build/release/$APP_NAME"
if [ ! -f "$BINARY_PATH" ]; then
  echo "Binaire introuvable : $BINARY_PATH" >&2
  exit 1
fi

echo "→ Construction du bundle .app…"
rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS"
cp "$BINARY_PATH" "$APP_BUNDLE/Contents/MacOS/$APP_NAME"

cat > "$APP_BUNDLE/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleExecutable</key>
	<string>$APP_NAME</string>
	<key>CFBundleIdentifier</key>
	<string>$BUNDLE_ID</string>
	<key>CFBundleName</key>
	<string>$APP_NAME</string>
	<key>CFBundlePackageType</key>
	<string>APPL</string>
	<key>CFBundleShortVersionString</key>
	<string>1.0</string>
	<key>CFBundleVersion</key>
	<string>1</string>
	<key>LSMinimumSystemVersion</key>
	<string>13.0</string>
	<key>LSUIElement</key>
	<true/>
	<key>NSHighResolutionCapable</key>
	<true/>
</dict>
</plist>
PLIST

echo "→ Signature ad-hoc avec identifiant fixe ($BUNDLE_ID)…"
codesign --force --deep --sign - --identifier "$BUNDLE_ID" "$APP_BUNDLE"

echo "✓ $APP_BUNDLE prêt."
echo "  Identité stable : $BUNDLE_ID — tant que tu reconstruis avec CE script,"
echo "  les autorisations accordées (Accessibilité, accès djay) resteront valables"
echo "  d'une reconstruction à l'autre. Lance-le avec : open \"$APP_BUNDLE\""
