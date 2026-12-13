# SyncWatch Licenses

> This document records the third-party licenses that apply to SyncWatch and
> the LGPL compliance obligations for bundled native libraries.
> Last updated: 2026-11-28

---

## 1. SyncWatch application code

MIT License. Copyright (c) 2026 SyncWatch Contributors.

---

## 2. Native media libraries (bundled via media_kit_libs_video)

### libmpv

- **License:** LGPL-2.1-or-later
- **Source:** https://github.com/mpv-player/mpv
- **Build used:** LGPL build (no GPL-only components enabled)
- **Android artifacts verified during APK build:** `media_kit_libs_android_video` `1.3.8` fetches `libmpv-android-video-build` `v1.1.7` (`default-{arm64-v8a,armeabi-v7a,x86_64,x86}.jar`)
- **Linking:** Dynamically linked on Windows (DLL); native `.so` libraries packaged in the APK on Android (compiled against libmpv/FFmpeg LGPL builds — retain this document in app documentation/assets and honor LGPL source/relink obligations).

### FFmpeg (bundled inside libmpv)

- **License:** LGPL-2.1-or-later (LGPL build; `--enable-gpl` is NOT set)
- **Source:** https://ffmpeg.org
- **Components included (all LGPL):**
  - libavcodec, libavformat, libavutil, libswscale, libswresample, libavfilter
- **GPL components explicitly excluded:** libx264, libx265 (encoder), libfdk-aac

#### Codec coverage (LGPL build)

| Codec | Type | LGPL? | Notes |
|-------|------|-------|-------|
| H.264 / AVC | Video decode | ✅ | HW: D3D11VA (Win), MediaCodec (Android) |
| H.265 / HEVC 10-bit | Video decode | ✅ | HW: D3D11VA / MediaCodec |
| AV1 | Video decode | ✅ | HW where SoC supports it; SW: dav1d |
| VP9 | Video decode | ✅ | |
| VP8 | Video decode | ✅ | |
| MPEG-2 | Video decode | ✅ | |
| AAC | Audio decode | ✅ | |
| AC-3 / E-AC-3 | Audio decode | ✅ | Dolby Digital / Plus |
| DTS / DTS-HD MA | Audio decode | ✅ | SW decode to LPCM |
| TrueHD / MLP | Audio decode | ✅ | SW decode to LPCM |
| Opus / Vorbis | Audio decode | ✅ | |
| FLAC | Audio decode | ✅ | |
| MP3 | Audio decode | ✅ | |
| WMA / WMV | Audio/Video decode | ✅ | |
| ProRes | Video decode | ✅ | |

### libass

- **License:** LGPL-2.1-or-later
- **Purpose:** ASS/SSA subtitle rendering

### dav1d

- **License:** BSD-2-Clause
- **Purpose:** AV1 software decoder fallback

---

## 3. Known codec limitations

### PGS (Blu-ray bitmap subtitles) on Android
PGS subtitles are detected and selectable but **do not render on Android** due to a libmpv mobile rendering limitation (bitmap overlay compositing fails on the Android texture pipeline). This is a known upstream issue. Workaround: none in v1; documented in UI as a warning.

### AC-3 / DTS / TrueHD audio passthrough on Android
Android's AudioTrack API does not expose HDMI bitstream passthrough on most consumer devices. libmpv decodes these tracks to multi-channel LPCM. True passthrough is available on Android TV devices that expose raw passthrough APIs – not tested in v1.

---

## 4. LGPL compliance obligations

Because SyncWatch bundles **dynamically linked** LGPL libraries on Windows (libmpv.dll, etc.) and **statically linked** on Android:

**Windows (dynamic linking):**
- Include `docs/LICENSES.md` in the installed application.
- Provide a pointer to the LGPL library source code (mpv project, FFmpeg project).
- Do not restrict the user's ability to replace the DLLs.

**Android (static linking within .so):**
- Must offer to provide the object files for the LGPL components upon written request (LGPL §6), so users can re-link with modified library versions.
- Retain this document within the APK's assets.

---

## 5. Other open-source components

| Component | License | Link |
|-----------|---------|------|
| LiveKit Server | Apache-2.0 | https://github.com/livekit/livekit |
| livekit_client (Flutter) | Apache-2.0 | https://github.com/livekit/client-sdk-flutter |
| coturn | BSD-3-Clause | https://github.com/coturn/coturn |
| Caddy | Apache-2.0 | https://github.com/caddyserver/caddy |
| flutter_webrtc | MIT | https://github.com/flutter-webrtc/flutter-webrtc |
| flutter_inappwebview | Apache-2.0 | https://github.com/pichillilorenzo/flutter_inappwebview |
| flutter_foreground_task | MIT | https://github.com/Dev-hwang/flutter_foreground_task |
| permission_handler | MIT | https://github.com/Baseflow/flutter-permission-handler |
| Microsoft Edge WebView2 Bootstrapper | Microsoft Redistributable | https://developer.microsoft.com/en-us/microsoft-edge/webview2/ |
| yt-dlp | Unlicense | https://github.com/yt-dlp/yt-dlp |
| All Flutter/Dart packages | MIT or BSD | See DEPENDENCIES.md |
| Node.js runtime | MIT | https://nodejs.org |
| ws (Node) | MIT | https://github.com/websockets/ws |
| zod | MIT | https://github.com/colinhacks/zod |

---

## 6. YouTube IFrame Player API notice

The YouTube IFrame Player API is used for Mode C (YouTube source). Usage is
subject to the YouTube Terms of Service and the YouTube API Terms of Service.
Users of SyncWatch are responsible for ensuring their use of YouTube content
complies with applicable terms. SyncWatch does not host, proxy, or store
YouTube content.

---

## 7. yt-dlp notice (experimental, Windows only)

yt-dlp is released under the Unlicense (public domain). Using yt-dlp to
download content from some websites may violate those websites' Terms of Service.
SyncWatch displays a one-time notice to users before they enable this feature.
The SyncWatch project does not endorse or encourage ToS violations.
