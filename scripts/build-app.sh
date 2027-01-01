#!/usr/bin/env bash
# Construit AIM.app (macOS 14+ Apple Silicon), génère son icône, signe le bundle,
# et avec --install l'installe dans /Applications puis relance l'app.
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "AIM.app se compile uniquement sur macOS 14+." >&2
  exit 1
fi

ICNS="$ROOT/Resources/AIM.icns"
if [[ ! -f "$ICNS" ]] || [[ "$ROOT/scripts/generate-icon.swift" -nt "$ICNS" ]]; then
  echo "Génération de l'icône AIM.icns…"
  swift "$ROOT/scripts/generate-icon.swift" "$ICNS"
fi

echo "Compilation release (arm64)…"
swift build -c release --product AIMApp --arch arm64
BIN_DIR="$(swift build -c release --product AIMApp --arch arm64 --show-bin-path)"
BINARY="$BIN_DIR/AIMApp"
if [[ ! -x "$BINARY" ]]; then
  echo "Binaire introuvable : $BINARY" >&2
  exit 1
fi

INSTALL_MODE=false
if [[ "${1:-}" == "--install" ]]; then
  INSTALL_MODE=true
fi

STAGE_DIR=""
if $INSTALL_MODE; then
  STAGE_DIR="$(mktemp -d)"
  trap 'rm -rf "$STAGE_DIR"' EXIT
  APP="$STAGE_DIR/AIM.app"
else
  APP="$ROOT/dist/AIM.app"
  rm -rf "$APP"
fi
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BINARY" "$APP/Contents/MacOS/AIM"
chmod +x "$APP/Contents/MacOS/AIM"
strip -S "$APP/Contents/MacOS/AIM"
cp "$ICNS" "$APP/Contents/Resources/AIM.icns"
mkdir -p "$APP/Contents/Resources/ProviderLogos"
cp "$ROOT"/Resources/ProviderLogos/*.svg "$APP/Contents/Resources/ProviderLogos/"

cat > "$APP/Contents/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key>
  <string>fr</string>
  <key>CFBundleLocalizations</key>
  <array>
    <string>fr</string>
  </array>
  <key>CFBundleExecutable</key>
  <string>AIM</string>
  <key>CFBundleIconFile</key>
  <string>AIM.icns</string>
  <key>CFBundleIdentifier</key>
  <string>com.aim.monitor</string>
  <key>CFBundleInfoDictionaryVersion</key>
  <string>6.0</string>
  <key>CFBundleName</key>
  <string>AIM</string>
  <key>CFBundleDisplayName</key>
  <string>AIM</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>3.3.0</string>
  <key>CFBundleVersion</key>
  <string>11</string>
  <key>LSMinimumSystemVersion</key>
  <string>14.0</string>
  <key>LSUIElement</key>
  <true/>
  <key>NSHighResolutionCapable</key>
  <true/>
  <key>NSPrincipalClass</key>
  <string>NSApplication</string>
  <key>NSHumanReadableCopyright</key>
  <string>AIM — Moniteur de quotas IA</string>
</dict>
</plist>
EOF

SIGN_ID=""
SIGN_LABEL=""
if LINE="$(security find-identity -p codesigning 2>/dev/null | grep '"AIM Dev"' | head -n 1)" && [[ -n "$LINE" ]]; then
  SIGN_ID="$(echo "$LINE" | awk '{print $2}')"
  SIGN_LABEL="AIM Dev"
fi

if [[ -n "$SIGN_ID" ]]; then
  echo "Signature avec l'identité stable « $SIGN_LABEL » ($SIGN_ID)…"
  codesign --force --deep --sign "$SIGN_ID" "$APP"
else
  echo "Signature ad-hoc…"
  codesign --force --deep --sign - "$APP"
fi
codesign --verify --deep --strict "$APP"

echo "Bundle prêt : $APP"

if $INSTALL_MODE; then
  DEST="/Applications/AIM.app"
  pkill -f "AIM\.app/Contents/MacOS/AIM" 2>/dev/null || true
  sleep 0.3
  rsync -a --delete "$APP/" "$DEST/"
  xattr -rd com.apple.quarantine "$DEST" 2>/dev/null || true
  # Remove any stale local dist/AIM.app so Spotlight and LaunchServices only ever see /Applications/AIM.app.
  if [[ -e "$ROOT/dist/AIM.app" ]]; then
    /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -u "$ROOT/dist/AIM.app" 2>/dev/null || true
    rm -rf "$ROOT/dist/AIM.app"
    rmdir "$ROOT/dist" 2>/dev/null || true
  fi
  echo "Installé dans $DEST"
  if [[ "${2:-}" == "--background" ]]; then
    open -g "$DEST" --args --background
  else
    open "$DEST"
  fi
else
  echo "Pour installer et ouvrir : scripts/build-app.sh --install"
fi
