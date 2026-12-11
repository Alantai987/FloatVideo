# FloatVideo

<p align="center">
  <img src="assets/icon.png" width="96" height="96" alt="FloatVideo Icon" />
</p>

<p align="center">
  <strong>Ultra-lightweight native macOS floating video mini-player (~1 MB Universal binary · zero dependencies)</strong><br/>
  Keep Bilibili, YouTube, Douyin, or any custom video/live-stream site floating effortlessly above full-screen AI clients and IDEs.
</p>

<p align="center">
  <a href="./README.md">中文文档</a> | English
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-13.0%2B-000000?logo=apple" alt="macOS 13+" />
  <img src="https://img.shields.io/badge/Swift-Native%20AppKit%20%2B%20WKWebView-F05138?logo=swift" alt="Swift Native" />
  <img src="https://img.shields.io/badge/Arch-Universal%20(arm64%20%2B%20x86__64)-4F46E5" alt="Universal Binary" />
  <img src="https://img.shields.io/badge/License-MIT-22C55E" alt="MIT License" />
</p>

<p align="center">
  <img src="assets/demo.gif" width="820" alt="FloatVideo Demo: Full-Screen Floating, Edge Hide, Optical Scaling, Immersion, Corner Snap & Click-Through" />
</p>

---

## Why FloatVideo?

Electron-based floating video wrappers typically ship at **250+ MB** and fall back to high-CPU JavaScript/WASM decoding on H.264/HEVC streams without proprietary codecs.

**FloatVideo** is written in pure **Swift + AppKit + `WKWebView`** with zero third-party dependencies, leveraging Apple's native **VideoToolbox hardware decoding**:

| Metric | Typical Electron Wrapper | **FloatVideo (Native Swift)** |
| :--- | :--- | :--- |
| App Bundle Size | ~250 MB | **~1 MB (Universal arm64 + x86_64)** |
| Hardware Video Decode | Often falls back to software decode | **Native Apple VideoToolbox (H.264/HEVC/HLS)** |
| Hidden State Footprint | Keeps background web pages awake | **Suspends media playback automatically (~0% CPU)** |
| Full-Screen Floating | Can jump Spaces or block macOS HUDs | **Precise `Layer 10`: stays above full-screen apps, below Volume HUD & IME** |

---

## Key Features

- **Space-Free Full-Screen Floating (`LSUIElement = true`)**: Lives in the macOS menu bar with no Dock icon; floats cleanly over full-screen apps at **`Layer 10`** — strictly above full-screen windows (`0–3`), yet strictly below macOS Volume/Brightness HUDs, Notification Center, Menu Bar menus, and IME candidate bars.
- **4-Tier Optical Display Scaling & Compact Layout**: Scales via AppKit view bounds (`52% / 65% / 78% / 92%`) without WebKit's minimum-font distortion, remembers each site's preferred tier independently, removes horizontal scrollbars, and keeps search bars & subtitle/speed/quality menus crisp and clickable.
- **Instant Hide + Edge Restore Pill**: Hiding pauses all media and suspends WebKit decoding immediately while docking a subtle draggable pill to the screen edge for one-click restore.
- **Free Drag + 5 Snap Positions**: Drag via the top-left `⋮⋮` grip, empty toolbar space, or **`Option + Drag`** anywhere on the video. Right-click `⋮⋮` to snap to Top-Left / Top-Right / Bottom-Left / Bottom-Right / Center or reset default window size; double-click `⋮⋮` to cycle corners clockwise.
- **Built-in Platforms + Custom Quick Sites**: Ships with **Bilibili**, **YouTube**, and **Douyin**, plus one-click bookmarking from the Tray menu to pin any custom video/live-stream site (Twitch, etc.) with optional fallback URLs and iPadOS native HLS mode.
- **Immersion & Fullscreen**: One-click web-fullscreen (`⤢`) preserves Bilibili danmaku and YouTube subtitles; HTML5 native fullscreen is also supported.

---

## Keyboard Shortcuts

| Shortcut | Scope | Action |
| :--- | :--- | :--- |
| **`⌥ + →`** | Global | Hide floating window (pause/mute + dock edge pill) |
| **`⌥ + ←`** | Global | Restore floating window |
| **`⌘ + ⇧ + H`** | Global | Toggle show / hide (backup hotkey) |
| **`⌘ + ⇧ + X`** | Global | Toggle mouse click-through (drops opacity to 60%; always toggleable from Tray) |
| **`⌥ + Drag`** | Window | Drag window from anywhere over the video |
| **`⌘ + 1 … 5`** | Focused | Snap to Top-Left (`1`), Top-Right (`2`), Bottom-Left (`3`), Bottom-Right (`4`), Center (`5`) |
| **`⌘ + +` / `⌘ + -` / `⌘ + 0`** | Focused | Adjust display scale / reset to `65%` |
| **`⌘ + ⇧ + 0`** | Focused | Reset default window dimensions (`480×300` / `360×640`) |
| **`⌘ + W` / `⌘ + H`** | Focused | Hide to edge pill (does not quit) |

> Tip: You can toggle `⌥→ / ⌥←` off anytime from the menu bar Tray if you prefer using `Option + Arrow` for word-by-word cursor jumps.

---

## Installation

### Option 1: Download Prebuilt Universal App
1. Download `FloatVideo-v*-macOS-universal.zip` from [Releases](https://github.com/Alantai987/FloatVideo/releases).
2. Unzip and move `FloatVideo.app` to `/Applications`.
3. Because this personal open-source build is ad-hoc signed (not notarized), clear the macOS quarantine attribute on first launch:
   ```bash
   xattr -cr /Applications/FloatVideo.app && open /Applications/FloatVideo.app
   ```

### Option 2: Build from Source (No Xcode Required)
Requires macOS 13+ and Xcode Command Line Tools (`xcode-select --install`):
```bash
git clone https://github.com/Alantai987/FloatVideo.git
cd FloatVideo
bash scripts/build.sh
cp -R dist/FloatVideo.app /Applications/FloatVideo.app
open /Applications/FloatVideo.app
```

---

## Known Limitations

- **Google / YouTube Sign-In**: Google's `accounts.google.com` blocks sign-in inside third-party embedded WebViews (RFC 8252). YouTube works cleanly without signing in (search, captions, speed, quality), or you can paste any video URL copied from Chrome into FloatVideo's collapsible mini address bar.
- **System Proxy**: Native `WKWebView` follows macOS system proxy settings.

---

## License

[MIT License](./LICENSE) © 2026 Alantai987
