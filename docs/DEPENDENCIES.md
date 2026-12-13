# SyncWatch Dependencies

> Last updated: 2026-11-28  
> Flutter channel: **stable** (`3.50.1`, Dart `3.14.0`)

## Flutter / Dart (`app/`)

| Package | Constraint | Resolved (`pubspec.lock`) | Purpose | License |
|---------|------------|---------------------------|---------|---------|
| material_ui | ^1.11.1 | 1.11.1 | Material Design widgets (replaces deprecated `flutter/material.dart` in 3.47+) | BSD-3-Clause |
| media_kit | ^1.2.6 | 1.2.6 | Core libmpv player engine | MIT |
| media_kit_video | ^1.2.5 | 1.3.1 | Video rendering widget | MIT |
| media_kit_libs_video | ^1.0.5 | 1.0.7 | Prebuilt libmpv + FFmpeg LGPL binaries | LGPL-2.1 / MIT |
| flutter_riverpod | ^3.5.0 | 3.5.0 | State management | MIT |
| riverpod_annotation | ^4.0.2 | 4.0.8 | Code-gen annotations | MIT |
| hooks_riverpod | ^3.4.3 | 3.5.0 | Hooks + Riverpod integration | MIT |
| flutter_hooks | ^0.21.3 | 0.21.4 | React-style hooks for Flutter | MIT |
| freezed_annotation | ^3.1.0 | 3.1.0 | Immutable model annotations | MIT |
| json_annotation | ^4.9.0 | 4.12.0 | JSON serialisation annotations | BSD-3-Clause |
| go_router | ^14.8.1 | 14.8.1 | Declarative navigation | BSD-3-Clause |
| web_socket_channel | ^3.0.2 | 3.0.3 | WebSocket client | BSD-3-Clause |
| http | ^1.3.0 | 1.6.0 | REST client | BSD-3-Clause |
| shelf | ^1.4.2 | 1.4.3 | Local HTTP file server (Mode A) | BSD-3-Clause |
| shelf_router | ^1.1.4 | 1.1.5 | Shelf routing | BSD-3-Clause |
| file_picker | ^13.4.1 | 13.4.1 | Native file picker dialog (updated for Android `compileSdk 36` compatibility) | MIT |
| path_provider | ^2.1.5 | 2.1.6 | Platform-specific paths | BSD-3-Clause |
| shared_preferences | ^2.3.5 | 2.5.6 | Local key-value storage | BSD-3-Clause |
| crypto | ^3.0.6 | 3.0.8 | SHA-256 for fingerprinting | BSD-3-Clause |
| path | ^1.9.1 | 1.9.1 | Path manipulation | BSD-3-Clause |
| collection | ^1.19.1 | 1.19.1 | Extended collection utilities | BSD-3-Clause |
| rxdart | ^0.28.0 | 0.28.0 | Reactive stream extensions | Apache-2.0 |
| logger | ^2.5.0 | 2.8.0 | Structured logging | MIT |
| uuid | ^4.5.1 | 4.6.0 | UUID generation | MIT |
| equatable | ^2.0.7 | 2.1.0 | Value equality | MIT |
| window_manager | ^0.7.2 | 0.7.2 | Windows minimum size & fullscreen persistence (M1) | MIT |
| desktop_drop | ^0.8.0 | 0.8.0 | Drag-and-drop media & external subtitle files on Windows (M1) | MIT |
| wakelock_plus | ^1.8.2 | 1.8.2 | Keep screen awake during playback (M1) | BSD-3-Clause |
| livekit_client | ^2.15.0 | 2.15.0 | LiveKit voice chat SDK with EC/NS/AGC & Bluetooth routing (M4) | Apache-2.0 |
| flutter_foreground_task | ^11.0.3 | 11.0.3 | Android foreground microphone service for background voice (M4) | MIT |
| permission_handler | ^13.1.1 | 13.1.1 | Android runtime microphone, Bluetooth & notification permissions (M4) | MIT |
| flutter_webrtc | ^1.7.0 | 1.7.0 | WebRTC DataChannels for Mode A P2P file streaming (M6) | MIT |
| flutter_inappwebview | ^6.2.0-beta.3 | 6.2.0-beta.3 | Cross-platform WebView (WebView2 + Android) for YouTube IFrame (M7; beta.3 required for AGP 9.3.1 proguard fix) | Apache-2.0 |

### Dev dependencies

| Package | Constraint | Resolved (`pubspec.lock`) | Purpose |
|---------|------------|---------------------------|---------|
| build_runner | ^2.15.0 | 2.17.1 | Code generation runner |
| riverpod_generator | ^4.0.10 | 4.0.10 | Riverpod code gen |
| freezed | ^4.0.3 | 4.0.3 | Freezed code gen (analyzer `^14.x` compatible) |
| json_serializable | ^6.9.3 | 6.15.2 | JSON code gen |
| riverpod_lint | ^3.2.0 | 3.2.0 | Riverpod native `analysis_server_plugin` linter |
| flutter_lints | ^5.0.0 | 5.0.0 | Official Flutter lint rules |

### All milestone packages resolved

Every milestone dependency (`livekit_client` M4, `flutter_webrtc` M6, `flutter_inappwebview` M7) is now pinned and resolved in `app/pubspec.lock`.

---

## Server (`server/`)

| Package | Pinned version | Purpose | License |
|---------|---------------|---------|---------|
| ws | 8.23.0 | WebSocket server | MIT |
| zod | 4.6.7 | Schema validation | MIT |

### Dev dependencies

| Package | Pinned version | Purpose |
|---------|---------------|---------|
| typescript | ^5.8.3 | TypeScript compiler |
| tsx | ^4.19.4 | TypeScript runner (dev) |
| vitest | 5.1.2 | Test framework |
| @types/node | ^22.0.0 | Node.js types |
| @types/ws | 8.18.2 | ws types |

---

## Infrastructure

| Component | Version / Image | License |
|-----------|----------------|---------|
| LiveKit Server | livekit/livekit-server:latest (pin to specific digest before prod) | Apache-2.0 |
| coturn | coturn/coturn:latest (pin before prod) | BSD-3-Clause |
| Caddy | caddy:latest | Apache-2.0 |
| Node.js | 20 LTS | MIT |

---

## Native libraries (bundled in `media_kit_libs_video` / `media_kit_libs_android_video` / `media_kit_libs_windows_video`)

| Library | Version / Artifact | License | Notes |
|---------|--------------------|---------|-------|
| libmpv (Android) | `libmpv-android-video-build` `v1.1.7` (`arm64-v8a`, `armeabi-v7a`, `x86_64`, `x86`) | LGPL-2.1+ | Verified fetched during Android APK build |
| FFmpeg (bundled in libmpv) | ≥ 6.x | LGPL-2.1+ | LGPL build (`--enable-gpl` not set) |
| libass | ≥ 0.17 | LGPL-2.1+ | ASS/SSA subtitle rendering |
| dav1d | ≥ 1.3 | BSD-2-Clause | AV1 software decoder |

> **Important:** The `media_kit_libs_video` package ships the **LGPL build** of
> FFmpeg. GPL codecs (`libx264` for encode, etc.) are **not included**.  
> See `docs/LICENSES.md` for LGPL compliance notes and `docs/TESTING.md` for
> actual physical playback test status.
