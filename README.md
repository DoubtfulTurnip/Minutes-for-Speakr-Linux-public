# Minutes for Speakr Ã¢â‚¬â€œ Linux

[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
[![Linux](https://img.shields.io/badge/Linux-amd64-orange.svg)](#install)
[![Latest release](https://img.shields.io/github/v/release/DoubtfulTurnip/Minutes-for-Speakr-Linux-public)](https://github.com/DoubtfulTurnip/Minutes-for-Speakr-Linux-public/releases/latest)
[![CI](https://github.com/DoubtfulTurnip/Minutes-for-Speakr-Linux-public/actions/workflows/ci.yml/badge.svg)](https://github.com/DoubtfulTurnip/Minutes-for-Speakr-Linux-public/actions/workflows/ci.yml)

An unofficial Linux desktop client for your self-hosted [Speakr](https://github.com/learnedmachine/speakr) server. Record meetings, upload audio and review transcripts and summaries in one place.

This independent Linux port is based on [Minutes for Speakr](https://github.com/Inrego/Minutes-for-Speakr), created by **RenÃƒÂ© Scott Simonsen (Inrego)**. It adds Linux recording, desktop integration and Debian packaging. For the original Android, iOS and Windows project, visit the upstream repository.

This Linux adaptation is maintained primarily for my own use, with substantial help from AI. I share it in the hope it may be useful to others; feedback is welcome.

## Contents

- [Features](#features)
- [Install](#install)
- [Getting started](#getting-started)
- [Build from source](#build-from-source)
- [Privacy and limitations](#privacy-and-limitations)
- [Credits and license](#credits-and-license)

## Features

- Record microphone and system audio on Linux.
- Pause and resume recordings; use the mini recorder and tray integration.
- Upload existing recordings to your Speakr server.
- View recordings, transcripts, AI-generated summaries, tags and processing status.
- Use your own server URL and API token through secure storage.

## Install

Download the amd64 Debian package and SHA256SUMS from the [latest release](https://github.com/DoubtfulTurnip/Minutes-for-Speakr-Linux-public/releases/latest) and install it:

```bash
sha256sum -c SHA256SUMS --ignore-missing
sudo apt install ./minutes-for-speakr_amd64.deb
```

**Upgrading from an earlier Linux build?** Install the newer package normally. The neutral desktop application identifier may require entering your server URL and API token again. Existing recordings on your Speakr server are unaffected.

The package depends on the GTK, mpv, libsecret, Ayatana AppIndicator, FFmpeg and PulseAudio client libraries available on Debian/Ubuntu. Releases are built on Ubuntu 24.04. Other distribution/architecture compatibility is not yet verified.

## Getting started

1. Launch **Minutes for Speakr** from your desktop application menu.
2. Enter your Speakr server URL (for example, `https://speakr.example.com`).
3. Create and enter an API token from your Speakr account.
4. Record or import audio and send it to your server.

See [upstream screenshots](docs/screenshots/) (Android and Windows, synthetic example data) for a preview of the shared UI. They are not Linux screenshots.

## Build from source

Requirements: Flutter stable with Dart 3.11+, Clang, CMake, Ninja, pkg-config, GTK, mpv, libsecret, Ayatana AppIndicator, jsoncpp and lzma development libraries.

```bash
sudo apt-get install clang cmake ninja-build pkg-config libgtk-3-dev libmpv-dev libsecret-1-dev libayatana-appindicator3-dev libjsoncpp-dev liblzma-dev
flutter pub get
dart run build_runner build --delete-conflicting-outputs
flutter analyze --no-fatal-infos
flutter test
flutter run -d linux

# Build a Debian package
FLUTTER=flutter ./linux/packaging/build-deb.sh
```

The Linux release workflow builds tagged versions, validates the package and publishes SHA-256 checksums. The source retains the original cross-platform code for development and attribution; this fork publishes Linux only.

## Privacy and limitations

- Connects to the server you enter; use HTTPS wherever possible.
- Audio is sent to your chosen Speakr server. Record meetings only with appropriate permission.
- API tokens are stored using the platform's secure storage.
- Linux support is the scope of this fork. The original project's Android and Windows releases are available from the upstream author.

## Credits and license

- **Original application:** [Inrego/Minutes-for-Speakr](https://github.com/Inrego/Minutes-for-Speakr) by RenÃƒÂ© Scott Simonsen, MIT licensed. This port derives from upstream 0.3.1 (commit [261b820](https://github.com/Inrego/Minutes-for-Speakr/commit/261b820fb12960a89cd0617b8692e477c40577ef)).
- **Speakr server:** [learnedmachine/speakr](https://github.com/learnedmachine/speakr), a separate upstream project.
- **Linux port:** DoubtfulTurnip.
- **Bundled fonts:** Inter Tight, Source Serif 4 and JetBrains Mono; original notices are in [assets/fonts](assets/fonts).

The original MIT copyright and permission notice are retained in [LICENSE](LICENSE). This is an independent community port and is not an official release by the upstream author.
