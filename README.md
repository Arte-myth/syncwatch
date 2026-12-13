# SyncWatch

> Free, open-source, cross-platform watch-party app.  
> Windows 10/11 + Android 8+ from a single Flutter codebase.

## Status: M0–M8 Implemented

---

## Features

- **Three sync modes:** stream from host (Mode A WebRTC P2P + TURN + peer relay), everyone has the file (Mode B SHA-256 fingerprint matching), direct URL / YouTube IFrame / experimental Windows `yt-dlp` (Mode C)
- **Synchronized playback engine:** NTP-style clock sync (`8`-round median RTT burst), `< 40 ms` / `40–400 ms` ±3% nudge / `>= 400 ms` hard seek drift controller, server-authoritative state, `Wait for everyone` auto-pause
- **Custom player UI:** media_kit + libmpv/FFmpeg (HW decode + SW fallback, HDR tone-mapping, embedded/external subtitles, 200% local volume, chapter/media info, PiP, Windows shortcuts, Android gestures)
- **Voice chat:** self-hosted LiveKit (`livekit_client`), NS/EC/AGC, Push-to-Talk (hotkey on Windows / hold button on Android), auto-duck movie volume, per-user gain, Android foreground service + Bluetooth audio routing
- **Text chat:** docked panel, stacked portrait layout, floating-fade corner overlay in fullscreen — never obscures video
- **Free & open-source only:** no accounts, no analytics, no proprietary backends

---

## Quickstart (development)

### Prerequisites

- [Flutter](https://flutter.dev/docs/get-started/install) (stable `3.50.1`, minimum `>= 3.38.0`)
- Node.js 20+
- Docker + Docker Compose v2
- Windows:
  - Visual Studio 2022 (or Build Tools 2022) with "Desktop development with C++" workload
  - Windows **Developer Mode** enabled (`start ms-settings:developers`) — required by Flutter for plugin symlinks
- Android: Android SDK (compileSdk `36`, NDK `28.2.13676358`, minSdk `26` / Android 8+)

### Run the server

```bash
cd server
npm ci
npm run dev
# Server at http://localhost:3000
```

Or with Docker:

```bash
docker compose -f infra/docker-compose.dev.yml up
```

### Run the Flutter app (Windows)

```bash
cd app
flutter pub get
flutter run -d windows
```

### Run the Flutter app (Android)

```bash
cd app
flutter run -d <device-id>
```

### Release packaging

```powershell
# Windows Release + Inno Setup Installer (bundles WebView2 Bootstrapper + LICENSES.md)
.\infra\windows\build_installer.ps1

# Android APK & Play App Bundle (optional: copy app/android/key.properties.example to key.properties)
cd app
flutter build apk --release
flutter build appbundle --release
```

### Run tests

```bash
# Flutter unit & widget tests
cd app && flutter analyze --fatal-infos && flutter test test/

# Server tests & typecheck
cd server && npm run typecheck && npm test

# Simulated 6-client sync harness
cd tools/simulated-client && npm test
```

---

## Repository layout

```
syncwatch/
  app/            Flutter app
  server/         Node/TypeScript server
  infra/          Docker Compose, LiveKit, coturn, Caddy configs
  docs/           ARCHITECTURE, PROTOCOL, DECISIONS, DEPENDENCIES,
                  LICENSES, DEPLOY, TESTING
  tools/          Simulated-client sync harness (M3)
  .github/        CI workflows
```

---

## Documentation

| Doc | Purpose |
|-----|---------|
| [USER_GUIDE.md](docs/USER_GUIDE.md) | End-user guide (modes, shortcuts, voice, calibration) |
| [ARCHITECTURE.md](docs/ARCHITECTURE.md) | System design and component relationships |
| [PROTOCOL.md](docs/PROTOCOL.md) | WebSocket wire protocol schemas |
| [DECISIONS.md](docs/DECISIONS.md) | Architectural decision log |
| [DEPENDENCIES.md](docs/DEPENDENCIES.md) | Pinned package versions |
| [LICENSES.md](docs/LICENSES.md) | Third-party licenses + LGPL compliance |
| [DEPLOY.md](docs/DEPLOY.md) | Production deployment guide |
| [TESTING.md](docs/TESTING.md) | Test matrix and instructions |

---

## License

MIT – Copyright (c) 2026 SyncWatch Contributors

**Third-party:** libmpv and FFmpeg are LGPL-2.1. See [docs/LICENSES.md](docs/LICENSES.md).
