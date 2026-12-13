# SyncWatch Decisions Log

> Format: `D-NNN | Date | Decision | Rationale | Alternatives considered`

---

## D-001 | 2026-11-28 | PlaybackSource interface as the sole seam between sync engine and media

**Decision:** The sync engine knows only the `PlaybackSource` interface (`load`, `play`, `pause`, `seek`, `setRate`, `position`, `duration`, `isBuffering`, `events`, `dispose`). It has zero knowledge of Mode A/B/C.

**Rationale:** Allows Mode A (WebRTC), B (local file), C (URL/YouTube) to evolve or be removed independently without touching the core sync logic.

**Alternatives:** Enum-based dispatch inside the sync engine – rejected (tight coupling, harder to test).

---

## D-002 | 2026-11-28 | Server authoritative, last-writer-wins

**Decision:** The server holds the canonical playback state. It increments `seq` on every command and broadcasts the new state to all members including the sender. If two commands arrive simultaneously, the last one received by the server wins.

**Rationale:** Simpler than OT/CRDT for playback state; acceptable UX since simultaneous seeks are rare and the state converges immediately.

**Alternatives:** Client-side conflict resolution (e.g., highest `seq` wins), vector clocks – rejected (over-engineered for the use case).

---

## D-003 | 2026-11-28 | LGPL-only FFmpeg build

**Decision:** Use `media_kit_libs_video` (LGPL build). Do not ship or link any GPL-only codec.

**Rationale:** Keeps the app distributable without requiring full source disclosure for the application layer. Covers all required playback codecs (H.264, H.265, AV1, VP9, AC3, DTS, TrueHD – all LGPL).

**Alternatives:** GPL build (more codec options for encode) – rejected (licence incompatibility risk).

---

## D-004 | 2026-11-28 | Single WebView package (flutter_inappwebview) for both platforms

**Decision:** Use `flutter_inappwebview` on both Windows and Android. It supports Windows via the `flutter_inappwebview_windows` endorsed federation package (backed by WebView2). `webview_windows` is dropped.

**Rationale:** `flutter_inappwebview` now has stable Windows support through federation; using one package reduces the abstraction layer. Verified during M7 spike.

**Alternatives:** `webview_windows` on Windows + `flutter_inappwebview` on Android behind a `WebViewAdapter` – retained as fallback if federation package proves unstable in M7.

---

## D-005 | 2026-11-28 | yt-dlp: Windows only, off by default, user-initiated download

**Decision:** yt-dlp is an opt-in experimental feature on Windows only. The binary is not bundled; the user downloads it. Disabled on Android (documented as future work). Shown in Advanced settings with a one-time ToS notice.

**Rationale:** Binary size, AV false positives, Android cross-compilation complexity, potential ToS issues for users.

---

## D-006 | 2026-11-28 | Room password hashing: crypto.scrypt (Node built-in)

**Decision:** Use `crypto.scrypt` from Node's built-in `node:crypto` module with parameters `N=16384, r=8, p=1, keylen=32`. Salt stored with the hash. No native dependency.

**Rationale:** Argon2id is superior but requires a native Node addon (argon2 npm package) which complicates Alpine Docker builds. `crypto.scrypt` is memory-hard, audit-friendly and ships with Node.

**Alternatives:** Argon2id via `argon2` npm – deferred to v2 when build complexity is acceptable.

---

## D-007 | 2026-11-28 | Peer-assisted relay integrity: SHA-256 per chunk

**Decision:** When a viewer serves cached chunks to another viewer (Mode A peer relay), each chunk is verified against a SHA-256 hash supplied by the host at share time.

**Rationale:** Prevents a malicious viewer from corrupting the stream for others. Host is the trust anchor.

---

## D-008 | 2026-11-28 | All server config via environment variables

**Decision:** Every secret and tunable is an environment variable. `.env.example` is committed; actual `.env` is gitignored. CI uses GitHub Actions secrets.

**Rationale:** Standard 12-factor practice; prevents accidental secret leakage.

---

## D-009 | 2026-11-28 | Flutter stable channel pinned to 3.50.1 in CI

**Decision:** CI pins Flutter stable to `3.50.1` (Dart `3.14.0`). Local development should match; `flutter upgrade` to advance.

**Rationale:** Reproducible builds; `file_picker ^13.4.1` and `riverpod_lint ^3.2.0` target modern Flutter `>=3.38.0` / Dart `>=3.13.0`.

---

## D-010 | 2026-11-28 | PGS subtitles on Android: documented limitation, no workaround in v1

**Decision:** PGS (Blu-ray bitmap) subtitles are detected and selectable on Android but do not render (libmpv mobile limitation). This is documented in LICENSES.md and shown as a warning in the UI when a PGS track is selected on Android.

**Rationale:** No viable in-app workaround without server-side OCR transcoding, which is out of scope for v1.

---

## D-011 | 2026-11-28 | Zod v4 on server

**Decision:** Use Zod 4.x on the server (`zod: 4.6.7`). Note: Zod v4 has a different import path for some utilities; validate all usage against v4 docs before M2.

**Rationale:** v4 is current stable with improved performance and tree-shaking.

---

## D-012 | 2026-11-28 | M0 Flutter 3.50.1 & Android SDK 36 dependency alignments

**Decision:**
1. Set Android `minSdk = 26` in `app/android/app/build.gradle.kts` (Android 8+, per spec) and declare `READ_MEDIA_VIDEO` / `READ_MEDIA_AUDIO` / `READ_EXTERNAL_STORAGE` (maxSdk 32) permissions in `AndroidManifest.xml`.
2. Upgrade `file_picker` from `^8.1.7` to `^13.4.1` (using its static `FilePicker.pickFile` API) because `8.x` depended on `flutter_plugin_android_lifecycle` compiled against `android-34`, failing AGP `checkReleaseAarMetadata`.
3. Add `material_ui: ^1.11.1` directly and replace deprecated `package:flutter/material.dart` imports (deprecated after Flutter `3.47.0`) so `flutter analyze --fatal-infos` stays clean without suppressing lints.
4. Upgrade `riverpod_lint` to `^3.2.0` (native `analysis_server_plugin`, removing `custom_lint`), `freezed` to `^4.0.3`, and `riverpod_generator` to `^4.0.10` to resolve `analyzer` version constraints cleanly.

**Rationale:** Keeps strict analyzer settings (`strict-casts`, `strict-inference`, `strict-raw-types`, `--fatal-infos`) intact while targeting Flutter 3.50.1 + Android compileSdk 36.

---

## D-013 | 2026-12-09 | Voice per-participant volume & Android background microphone FGS (M4)

**Decision:** Use `flutter_webrtc`'s `Helper.setVolume(volume, remoteAudioTrack.mediaStreamTrack)` for per-participant gain (`0.0–1.0`) and `flutter_foreground_task` (`ForegroundServiceTypes.microphone`) for Android background/screen-off voice capture, paired with `LiveKit` NS/EC/AGC.

**Rationale:** `livekit_client` 2.15.0 delegates track-level native volume directly to `flutter_webrtc`'s `Helper.setVolume`; pairing this with Android 14+ typed foreground service (`microphone`) prevents OS background audio kills.

---

## D-014 | 2026-12-09 | Mode A 12-byte binary DataChannel chunk framing (M6)

**Decision:** Encode WebRTC DataChannel chunk frames with a fixed 12-byte big-endian binary header (`uint32 chunkIndex`, `uint32 totalChunkLength`, `uint32 byteOffset`) and reassemble via `ChunkAssembler` per peer, plus serialized outbound frames with SCTP `bufferedAmount` backpressure checks.

**Rationale:** `libmpv` frequently opens concurrent HTTP Byte-Range requests (initial container header + MKV Cues index at EOF + background prefetch). Out-of-order/multiplexed binary frames cannot interleave or corrupt adjacent chunks when every frame is self-describing.

---

## D-015 | 2026-12-09 | Windows Inno Setup 6 installer with bundled WebView2 Bootstrapper (M8)

**Decision:** Ship `infra/windows/syncwatch.iss` + `build_installer.ps1` (Inno Setup 6) bundling the Release executable + DLLs, `docs/LICENSES.md`, `syncwatch://join/` URL protocol registration, and Microsoft's official `MicrosoftEdgeWebview2Setup.exe` bootstrapper.

**Rationale:** Ensures WebView2 is present on clean Windows 10 systems for M7 YouTube IFrame playback while honoring LGPL notice requirements without committing binary installers into git.

---

## D-016 | 2026-12-09 | `flutter_inappwebview: ^6.2.0-beta.3` for Android AGP 9.3.1 compatibility

**Decision:** Upgrade `flutter_inappwebview` from `^6.1.5` to `^6.2.0-beta.3` (`flutter_inappwebview_android 1.2.0-beta.3`).

**Rationale:** Flutter `3.50.1` enforces Gradle `>= 9.3.1` / AGP `9.3.1`, which removed `getDefaultProguardFile('proguard-android.txt')`. `flutter_inappwebview_android 1.1.3` (from `6.1.5`) fails evaluation on AGP 9, whereas `1.2.0-beta.3` switches to `proguard-android-optimize.txt` and builds cleanly alongside all other dependencies.
