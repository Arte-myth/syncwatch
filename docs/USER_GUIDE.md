# SyncWatch User Guide

## 1. Getting Started (No Account Required)
1. Launch SyncWatch and accept the one-time responsibility notice.
2. Enter your **Display Name** and **Server URL** (default local server `http://127.0.0.1:3000`, or your self-hosted HTTPS URL).
3. Tap **Create Room** to get a 6-character code (or enter a code / open `syncwatch://join/CODE`) to join.

## 2. Three Video Modes

### Mode A — Stream Local File from Host (P2P)
1. Host opens **Video Source -> Mode A: Stream my local file (P2P)** and picks a file.
2. Review the bandwidth dialog (video bitrate, required peer-assisted upload Mbps, optional host upload cap).
3. Click **Start Streaming**. Viewers receive bytes directly over WebRTC DataChannels (with TURN fallback and peer-assisted relay) into a temporary 2 GiB LRU disk cache deleted when leaving the room.
4. Host can **Pause** or **Stop** sharing at any time; link status shows `Direct` or `Relayed (TURN)`.

### Mode B — Everyone Has the File
1. Host opens **Video Source -> Mode B: Everyone has the file** and selects their local copy.
2. SyncWatch computes a non-blocking fingerprint (`size` + SHA-256 of first/mid/last 1 MiB + duration).
3. Viewers select their local copy; the member list shows `File matched` or `Version mismatch`. Recent matched files auto-match on future rooms.

### Mode C — Stream from URL or YouTube
1. Open **Video Source -> Mode C: Direct media URL / YouTube**.
2. Paste a direct media link (`.mp4`, `.mkv`, `.webm`, `.m3u8`, `.mpd`, audio) OR a YouTube link (`youtube.com/watch`, `youtu.be/`, `shorts/`).
3. **YouTube**: Plays via YouTube's official IFrame Player inside WebView (one-time opt-in). Local ads pause drift correction and auto re-sync once finished.
4. **Experimental `yt-dlp` (Windows only, off by default)**: Enable in **Settings -> Advanced** after acknowledging the notice.

## 3. Player Controls & Shortcuts

### Windows Keyboard & Mouse
- `Space`: Synced Play / Pause
- `Left` / `Right`: Synced ±10 s skip
- `Up` / `Down` or Mouse Wheel: Local volume (up to 200%)
- `M`: Mute local audio
- `F` or Double-click: Fullscreen (`Esc` exits)
- `S` / `A`: Cycle Subtitle / Audio track (local)
- `C`: Toggle Chat/Members sidebar or fullscreen floating overlay
- `T` (configurable): Hold for Push-to-Talk in voice chat
- Drag & Drop: Load external `.srt` / `.ass` / `.vtt` subtitle or local video files

### Android Gestures & Features
- Double-tap Left / Right: Synced ∓10 s skip
- Vertical swipe Left / Right: Local Brightness / Volume
- Pinch-to-zoom, Picture-in-Picture (PiP), immersive landscape fullscreen, Bluetooth audio & background voice foreground service

## 4. Text Chat & Voice Chat
- **Text Chat Layouts:** Docked side panel on desktop/tablet, stacked panel below video in phone portrait, and fading corner overlay (`C` to toggle) in fullscreen — **chat never covers the video**.
- **Voice Chat:** Tap **Join Voice** to connect via LiveKit with Noise Suppression, Echo Cancellation, and AGC. Use Open Mic or Push-to-Talk, per-user volume sliders, and **Auto-duck** to lower movie audio while teammates talk.

## 5. Calibration & Room Permissions
- Open the **Settings** icon (`⚙️`) to calibrate **Manual Sync Offset (±1000 ms)** for Bluetooth speaker latency, adjust floating chat corner/opacity, or (for hosts) switch control between **Everyone Controls** and **Host Only**, or toggle **Wait for everyone on buffering**.
