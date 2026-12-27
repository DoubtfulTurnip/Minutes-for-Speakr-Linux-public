#!/usr/bin/env bash
set -euo pipefail

REPO="$(cd "$(dirname "$0")/../.." && pwd)"
FLUTTER="${FLUTTER:-$HOME/flutter/bin/flutter}"
APP_DIR="$HOME/.local/opt/minutes-for-speakr"
BIN_DIR="$HOME/.local/bin"
APPS_DIR="$HOME/.local/share/applications"
ICON_DIR="$HOME/.local/share/icons/hicolor/scalable/apps"

cd "$REPO"
"$FLUTTER" pub get
"$FLUTTER" build linux --release

rm -rf "$APP_DIR"
mkdir -p "$APP_DIR" "$BIN_DIR" "$APPS_DIR" "$ICON_DIR"
cp -r build/linux/x64/release/bundle/. "$APP_DIR/"
mkdir -p "$APP_DIR/data/icons"
cp linux/packaging/minutes-for-speakr.svg "$APP_DIR/data/icons/minutes-for-speakr.svg"
cp linux/packaging/minutes-for-speakr.svg "$ICON_DIR/minutes-for-speakr.svg"
ln -sf "$APP_DIR/speakr_app" "$BIN_DIR/minutes-for-speakr"

cat > "$APPS_DIR/minutes-for-speakr.desktop" <<DESK
[Desktop Entry]
Type=Application
Name=Minutes for Speakr
Comment=Record meetings and send them to Speakr
Exec=env GDK_BACKEND=x11 $APP_DIR/speakr_app
Icon=minutes-for-speakr
Terminal=false
Categories=AudioVideo;Audio;Recorder;Utility;
StartupWMClass=io.github.doubtfulturnip.minutes_for_speakr
DESK

update-desktop-database "$APPS_DIR" 2>/dev/null || true
gtk-update-icon-cache -f -t "$HOME/.local/share/icons/hicolor" 2>/dev/null || true
echo "Installed. Search for 'Minutes for Speakr' in the app menu."
