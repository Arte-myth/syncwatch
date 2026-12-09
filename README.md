# SyncWatch

> Free, open-source, cross-platform watch-party app.  
> Windows 10/11 + Android 8+ from a single Flutter codebase.

## Status: M0 — Scaffolding & Spike

---

## Features (target)

- **Three sync modes:** stream from host (Mode A), everyone has the file (Mode B), URL/YouTube (Mode C)
- **Perfect sync:** NTP-style clock sync, drift correction, server-authoritative state
- **Best-in-class player:** media_kit + libmpv/FFmpeg – every format, hardware decode, HDR, subtitles
- **Voice chat:** self-hosted LiveKit, push-to-talk, auto-duck
- **Text chat:** docked panel, stacked, floating-fade in fullscreen – never covers video
- **No accounts, no analytics, no paid services**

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

### Run tests

```bash
# Flutter
cd app && flutter test

# Server
cd server && npm test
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
