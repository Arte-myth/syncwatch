# SyncWatch Testing Guide

> Updated each milestone.  
> Current milestone: **M0 – Complete** · **M1 – Starting**  
> Status values: `PASS` · `FAIL` · `NOT TESTED`

---

## Verification environment

- **Windows:** Windows 11 (Version 10.0.26200.9711, 25H2), Developer Mode enabled, VS Build Tools 2022 `17.14.45`
- **Android physical device:** Model `2312FRAFDI` (`gold_a_in_global`), Android `17` (API `37`), `arm64-v8a` (MediaTek)
- **Flutter / Dart:** Flutter `3.50.1` (stable) · Dart `3.14.0`
- **Node.js:** `v26.12.1` (npm `11.20.0`)

---

## Automated checks & builds (M0)

| Check | Command | Status | Observed result |
|-------|---------|--------|-----------------|
| Flutter static analysis | `flutter analyze --fatal-infos` | **PASS** | `No issues found!` |
| Flutter unit & widget tests | `flutter test` | **PASS** | `5/5` passed (`player_config_test.dart` ×4, `widget_smoke_test.dart` ×1) |
| Server TypeScript check | `npx tsc --noEmit` | **PASS** | Exit code `0`, no errors |
| Server build | `npm run build` | **PASS** | Exit code `0` (`dist/` emitted) |
| Server integration tests | `npm test` | **PASS** | `2/2` passed (`test/health.test.ts`) |
| Server live `/health` check | `node dist/index.js` + `GET /health` | **PASS** | HTTP `200`, `{"status":"ok","version":"0.1.0"}` |
| Windows release build | `flutter build windows --release` | **PASS** | Built `build/windows/x64/runner/Release/syncwatch.exe` + `libmpv-2.dll` |
| Android release APK build | `flutter build apk --release` | **PASS** | Built `build/app/outputs/flutter-apk/app-release.apk` (`87.7 MB`) |
| Windows playback integration | `flutter test integration_test/m0_playback_test.dart -d windows` | **PASS** | All assertions passed (`00:06 +1`) |
| Android playback integration | `flutter drive --driver=test_driver/integration_test.dart --target=integration_test/m0_playback_test.dart -d amdagyzlln8dv8bi` | **PASS** | All assertions passed (`00:08 +2`) |
| GitHub Actions CI run | Remote workflow trigger | **NOT TESTED** | No GitHub remote configured; `.github/workflows/ci.yml` verified locally |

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

## Future milestone test notes

- **M3:** Camera + audio-beep sync measurement on two physical devices (Amendment 3).
- **M6 spike:** Data-channel throughput and backpressure measurement (Amendment 2).
- **M7:** YouTube IFrame error codes verified on both platforms.
