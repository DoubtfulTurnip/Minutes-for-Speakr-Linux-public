#!/usr/bin/env bash
set -euo pipefail

REPO="$(cd "$(dirname "$0")/../.." && pwd)"
FLUTTER="${FLUTTER:-$HOME/flutter/bin/flutter}"
VERSION="${DEB_VERSION:-$(sed -n 's/^version: \([0-9.]*\).*/\1/p' "$REPO/pubspec.yaml")}"
PKG=minutes-for-speakr
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT

cd "$REPO"
"$FLUTTER" pub get
"$FLUTTER" pub run build_runner build --delete-conflicting-outputs
"$FLUTTER" build linux --release --build-name "$VERSION"

DEBVER="${VERSION}${DEB_REVISION:+-$DEB_REVISION}"
ROOT="$STAGE/${PKG}_${DEBVER}_amd64"
mkdir -p "$ROOT/DEBIAN" "$ROOT/opt/$PKG" "$ROOT/usr/bin" \
  "$ROOT/usr/share/applications" "$ROOT/usr/share/icons/hicolor/scalable/apps"
cp -r build/linux/x64/release/bundle/. "$ROOT/opt/$PKG/"
mkdir -p "$ROOT/opt/$PKG/data/icons"
cp linux/packaging/minutes-for-speakr.svg "$ROOT/opt/$PKG/data/icons/"
cp linux/packaging/minutes-for-speakr.svg "$ROOT/usr/share/icons/hicolor/scalable/apps/"
ln -s "/opt/$PKG/speakr_app" "$ROOT/usr/bin/$PKG"

cat > "$ROOT/usr/share/applications/$PKG.desktop" <<DESK
[Desktop Entry]
Type=Application
Name=Minutes for Speakr
Comment=Record meetings and send them to Speakr
Exec=env GDK_BACKEND=x11 /opt/$PKG/speakr_app
Icon=minutes-for-speakr
Terminal=false
Categories=AudioVideo;Audio;Recorder;Utility;
StartupWMClass=io.github.doubtfulturnip.minutes_for_speakr
DESK

cat > "$ROOT/DEBIAN/control" <<CTL
Package: $PKG
Version: $DEBVER
Section: sound
Priority: optional
Architecture: amd64
Depends: libgtk-3-0, libmpv2, libsecret-1-0, libayatana-appindicator3-1, ffmpeg, pulseaudio-utils
Maintainer: DoubtfulTurnip <noreply@example.invalid>
Description: Minutes for Speakr (Linux)
 Record meetings (microphone and system audio) and upload them to a
 self-hosted Speakr server.
CTL

mkdir -p "$ROOT/usr/share/doc/$PKG"
cp LICENSE "$ROOT/usr/share/doc/$PKG/copyright"
cp assets/fonts/OFL-*.txt "$ROOT/usr/share/doc/$PKG/"
OUT="$REPO/build/${PKG}_${DEBVER}_amd64.deb"
dpkg-deb --root-owner-group --build "$ROOT" "$OUT"
echo "Built $OUT"
echo "Install with: sudo apt install $OUT"
