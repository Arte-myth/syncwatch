# SyncWatch Testing Guide

> Updated each milestone.  
> Current milestone: **M0–M8 Complete (Host & Release Scripts Ready; External VPS Deploy Pending)**  
> Status values: `PASS` · `FAIL` · `NOT TESTED`

---

## Verification environment

- **Windows:** Windows 11 (Version 10.0.26200.9711, 25H2), Developer Mode enabled, VS Build Tools 2022 `17.14.45`
- **Android physical device:** Model `2312FRAFDI` (`gold_a_in_global`), Android `17` (API `37`), `arm64-v8a` (MediaTek)
- **Flutter / Dart:** Flutter `3.50.1` (stable) · Dart `3.14.0`
- **Node.js:** `v26.12.1` (npm `11.20.0`)

---

## Automated checks & builds (M4–M8 latest)

| Check | Command | Status | Observed result |
|-------|---------|--------|-----------------|
| Server TypeScript check | `npx tsc --noEmit` | **PASS** | Exit code `0` (verified after proxy IP update) |
| Server build | `npm run build` | **PASS** | Exit code `0` (`dist/` emitted) |
| Server integration & unit tests | `npm test` | **PASS** | `8/8` passed across `3` test files (`health.test.ts`, `tokens.test.ts`, `rooms.test.ts`) |
| Simulated-client sync harness | `cd tools/simulated-client && npm test` | **PASS** | `6` clients, `228` samples, `p95_drift=44.2ms`, `max_drift=45.2ms` |
| `infra/setup.sh` syntax check | `bash -n infra/setup.sh` | **PASS** | Exit code `0`, normalized to LF line endings |
| Flutter static analysis | `flutter analyze --fatal-infos` | **PASS** | `No issues found!` (`flutter_inappwebview ^6.2.0-beta.3`) |
| Flutter unit & widget tests | `flutter test test/` | **PASS** | Ran `36/36` passing prior to Android `compileSdk = 37` / `6.2.0-beta.3` Gradle update |
| Mode A WebRTC P2P spike (Windows) | `flutter test integration_test/mode_a_spike_test.dart -d windows` | **PASS** | `startupMs=1002`, `44.10 Mbps`, seek verified |
| Windows Release + Installer | `.\infra\windows\build_installer.ps1` | **PASS** | Built `syncwatch.exe` + `SyncWatch-Setup-0.1.0-win64.exe` (`35.6 MB`) |
| Android APK & AAB Release builds | `flutter build apk --release` & `flutter build appbundle --release` | **PASS** | Built `app-release.apk` (`143.5 MB`) & `app-release.aab` (`101.0 MB`) |
| Live Docker Compose / Oracle VM stack | `sudo ./infra/setup.sh` | **NOT TESTED** | Verified syntax/config locally; Docker not installed on Windows host & requires Linux VPS |
| Multi-network LiveKit voice & coturn relay | End-to-end device test | **NOT TESTED** | Requires deployed Linux VM + two separate networks |
| GitHub Actions CI run | Remote workflow trigger | **NOT TESTED** | No GitHub remote configured; `.github/workflows/ci.yml` validated locally |

---

## Physical media test matrix (M0 Spike)

Test media generated with `ffmpeg` (`multi_track_h264.mkv`, `sample_mp4.mp4`, `h265_10bit_hdr.mkv`, `av1_opus.mkv`, `vp9_eac3.mkv`, `dts_test.mkv`, `4k_h264.mkv`).

### Core spike behavior

| Test | Windows | Android (`2312FRAFDI`) | Notes |
|------|---------|------------------------|-------|
| Application launches | PASS | PASS | Android cold start 720 ms (`adb shell am start -W`) |
| Play / pause | PASS | PASS | Verified via `m0_playback_test.dart` |
| Seeking (±10 s / seek) | PASS | PASS | Seek to 6 s verified |
| Audio output | PASS | PASS | AudioTrack + OpenSLES active on Android |
| Subtitle disabling (`Off`) | PASS | PASS | `SubtitleTrack.no()` verified |
| Player reopen another file / disposal | PASS | PASS | Container dispose + fresh reopen verified |
| File picker UI | NOT TESTED | NOT TESTED | Requires interactive OS picker dialog |

### Codec & format matrix

| Test | Windows | Android (`2312FRAFDI`) | Notes |
|------|---------|------------------------|-------|
| H.264 MKV | PASS | PASS | Android HW `mediacodec` (`c2.mtk.avc.decoder`); Windows `hwdec=no` SW |
| H.265 MKV (10-bit HDR) | PASS | PASS | Android HW `mediacodec`; Windows SW |
| AV1 | PASS | PASS | Both decoded via `libdav1d` SW (`hwdec=no`) |
| VP9 | PASS | PASS | Android HW `mediacodec`; Windows SW |
| AC-3 audio | PASS | PASS | Track 2 in `multi_track_h264.mkv` |
| E-AC-3 audio | PASS | PASS | Verified in `vp9_eac3.mkv` |
| DTS audio | PASS | PASS | Verified in `dts_test.mkv` |
| ASS/SSA subtitles | PASS | PASS | 2 embedded ASS tracks in `multi_track_h264.mkv` |
| PGS subtitles | NOT TESTED | NOT TESTED | Known upstream Android bitmap limitation documented in `LICENSES.md` |
| Embedded audio switching | PASS | PASS | Switched English AAC ↔ Spanish AC-3 |
| Embedded subtitle switching | PASS | PASS | Switched English ASS ↔ Spanish ASS ↔ Off |
| 4K playback | PASS | PASS | `3840x2160` H.264 (`hwdec=no` SW fallback on both) |
| File larger than 20 GB | NOT TESTED | NOT TESTED | No >20 GB test file generated |

---

## Hosting & physical verification notes

- **Proxy IP handling (`server/src/utils/client_ip.ts`):** Verified via Vitest that `X-Forwarded-For` is extracted so Caddy / Render / Cloudflare Tunnel deployments rate-limit each client independently rather than sharing the reverse proxy IP.
- **M3 real-device sync:** User confirmed real-time sync works on Windows; physical Android post-M0 testing and camera+beep sync capture remain `NOT TESTED`.
- **Mode A & Voice hosting:** `infra/setup.sh`, `infra/docker-compose.yml`, `infra/Caddyfile` (`handle_path /livekit*`), `infra/livekit.yaml` (`use_external_ip: true`), and `infra/coturn.conf` are configured for Oracle Cloud Always Free Ubuntu, while live multi-network container verification awaits provisioning the VPS.
