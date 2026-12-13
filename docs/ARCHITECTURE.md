# SyncWatch Architecture

> Living document – updated through M8.  
> Current milestone: **M0–M8 Complete (Implementation & Local Verification)**

---

## 1. High-level overview

```
┌─────────────────────────────────────────────────┐
│                  Flutter App                    │
│  ┌──────────┐  ┌──────────┐  ┌──────────────┐  │
│  │  Player  │  │   Sync   │  │  Room/Chat/  │  │
│  │  (mpv)   │  │  Engine  │  │   Voice UI   │  │
│  └────┬─────┘  └────┬─────┘  └──────┬───────┘  │
│       │             │               │           │
│  ┌────▼─────────────▼───────────────▼───────┐  │
│  │          PlaybackSource interface         │  │
│  │  LocalFileSource │ HostStreamSource       │  │
│  │  UrlSource       │ YouTubeSource          │  │
│  └───────────────────────────────────────────┘  │
└──────────────────────┬──────────────────────────┘
                       │  WebSocket (JSON)
                       │  REST (HTTP)
┌──────────────────────▼──────────────────────────┐
│              SyncWatch Server (Node/TS)          │
│  Room store │ WS handler │ REST routes           │
└──────────────────────┬──────────────────────────┘
              ┌────────┴────────┐
        ┌─────▼─────┐    ┌──────▼──────┐
        │  LiveKit  │    │   coturn    │
        │  (voice)  │    │   (TURN)    │
        └───────────┘    └─────────────┘
```

## 2. Core principle

**Nobody streams video through the server.** Each device plays media locally.
Only a tiny playback-state struct (seq, playing, positionMs, rate, serverTimeMs)
is shared over WebSocket. In Mode A, file bytes travel peer-to-peer via WebRTC
data channels.

## 3. PlaybackSource interface (Dart)

```dart
abstract interface class PlaybackSource {
  Future<void> load(SourceDescriptor descriptor);
  Future<void> play();
  Future<void> pause();
  Future<void> seek(Duration position);
  Future<void> setRate(double rate);
  Duration get position;
  Duration get duration;
  bool get isBuffering;
  Stream<SourceEvent> get events;
  Future<void> dispose();
}
```

Implemented by:
- `LocalFileSource` (Mode B) – added M3
- `HostStreamSource` (Mode A) – added M6
- `UrlSource` (Mode C, direct) – added M3
- `YouTubeSource` (Mode C, YouTube) – added M7

## 4. Sync engine state machine (added M3)

```
IDLE → LOADING → PLAYING ⇄ PAUSED
                    ↓
                BUFFERING (auto-pause if wait_for_everyone)
```

## 5. Wire protocol summary

See `docs/PROTOCOL.md` for full message schemas.

Client → Server: `hello`, `ping`, `cmd.*`, `buffering`, `fileStatus`, `chat`, `settings`, WebRTC signaling, `chunkMap`  
Server → Client: `welcome`, `pong`, `state`, `members`, `chat`, `error`, signaling relay

## 6. Folder structure

```
app/lib/
  core/
    player/        PlayerController, PlayerConfig, providers
    sync/          SyncEngine, ClockSync, DriftController (M3)
    protocol/      Dart message models mirroring server zod schemas
    router/        GoRouter config
    theme/         AppTheme
  features/
    player/        Presentation + widgets (full UI M1)
    room/          Create/join/leave, member list (M2)
    chat/          Text chat, 3 layouts (M2)
    voice/         LiveKit integration (M4)
    sync/          Sync provider wiring (M3)
    sources/       PlaybackSource implementations (M3, M6, M7)
```

## 7. Milestone status

| Milestone | Status | Notes |
|-----------|--------|-------|
| M0 – Scaffolding | ✅ Complete | Verified on Windows 11 + Android 17 (`2312FRAFDI`) |
| M1 – Full player UI | 🔄 In progress | |
| M2 – Rooms & chat | 🔜 | |
| M3 – Sync + Mode B/C | 🔜 | |
| M4 – Voice | 🔜 | |
| M5 – Polish | 🔜 | |
| M6 – Mode A | 🔜 | Feasibility spike after M3 |
| M7 – YouTube + yt-dlp | 🔜 | |
| M8 – Release | 🔜 | |
