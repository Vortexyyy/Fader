<div align="center">

# 🎚️ Fader

**The native macOS volume mixer Apple never built.**

Per-app volume (up to **150% soft-limited boost**), live VU meters, 3-band EQ, 30-second audio clip recorder, dual-headphone mirroring, iPhone Wi-Fi remote, and Notch Pill mode — powered by macOS's native CoreAudio Process Tap API with **zero virtual audio drivers or kernel extensions**.

[![macOS 15+](https://img.shields.io/badge/macOS-15.0%2B-000000?style=for-the-badge&logo=apple&logoColor=white)](https://github.com/Vortexyyy/Fader)
[![Swift 6](https://img.shields.io/badge/Swift-6.0-F05138?style=for-the-badge&logo=swift&logoColor=white)](https://swift.org)
[![License: MIT](https://img.shields.io/badge/License-MIT-34C759?style=for-the-badge)](LICENSE)
[![Zero Drivers](https://img.shields.io/badge/Virtual_Drivers-None-0A84FF?style=for-the-badge)](#how-it-works)

</div>

---

## ✨ Features

| Category | What's Included |
| :--- | :--- |
| **Per-App Mixing** | Tactile Control-Center-style pill sliders, dynamic app-icon accent tinting, magnetic haptic snap at 100%, and **transparent 0.85 soft-knee boost up to 150%** |
| **Real-Time DSP** | Per-app **3-band EQ** (Bass / Mid / Treble), **AutoEQ headphone presets** (AirPods Pro, Sony XM5, HD600), **BS2B Headphone Crossfeed**, **Night Mode** dynamic compressor, **Stereo Balance**, **Mono**, **0–500ms Lip-Sync Delay**, and **Volume Ceiling** |
| **Visualizers** | Live **RMS VU meter glow** inside every slider, **12-band Master Spectrum Analyzer**, animated playing indicators, and optional **Notch Floating Pill** |
| **DAW & Clipping** | **Solo Mode** (`⌥`-click mute), **30-second rolling audio clip recorder** ("ShadowPlay for audio" → `~/Desktop/Fader Clips/*.wav`), and **Dual-Output Mirror** (play to two headphones at once) |
| **Smart Automation** | **Auto-Ducking** during Discord/Zoom/FaceTime/Slack calls, **Per-Device Volume Memory**, **Custom Profiles**, **App-Triggered Profiles**, **Night Schedule (11pm–7am)**, **Fade-out Sleep Timer**, and **`coreaudiod` Watchdog** |
| **Control Anywhere** | **Global Hotkeys + Native HUD**, **Top-Bar Scroll-Wheel**, **iPhone Wi-Fi Remote** (built-in local server + QR code), **CoreMIDI Controller** (CC 0–6), **Now Playing** mini-card, **URL Scheme (`fader://`)**, and **Raycast Script** |

---

## 🚀 Install & Run

### Build from Source (Recommended)
```bash
git clone https://github.com/Vortexyyy/Fader.git
cd Fader
chmod +x scripts/bundle.sh
./scripts/bundle.sh
open dist/Fader.app
```

> **First-Run Permission:** When you adjust an app's slider for the first time, macOS will prompt for **System Audio Recording** permission (`NSAudioCaptureUsageDescription`). Fader never records or sends audio anywhere — it only scales samples locally in memory.

### Homebrew Cask (after tagging a release)
```bash
brew install --cask Vortexyyy/fader/fader
```

---

## ⌨️ Shortcuts & Automation

| Shortcut / Trigger | Action |
| :--- | :--- |
| `⌘ ⇧ M` | Mute / unmute the currently focused app (with floating HUD) |
| `⌘ ⇧ ↑` / `⌘ ⇧ ↓` | Nudge focused app volume ±10% |
| `⌘ ⇧ K` | Toggle global Microphone Mute |
| `⌥ + Click Mute` | **Solo** an app (DAW-style) |
| `Scroll Top Menu Bar` | Adjust Master volume (`⌥ + Scroll` for focused app) |
| `MIDI CC 0–6` | Map physical MIDI faders to Master & active apps |

### URL Scheme & Raycast
Control Fader from Raycast (see [`raycast/fader-volume.sh`](raycast/fader-volume.sh)), Apple Shortcuts, or Stream Deck:
```bash
open "fader://set?app=Spotify&vol=40"
open "fader://mute?app=Chrome"
open "fader://solo?app=Discord"
open "fader://profile?name=Gaming"
```

---

## 🧠 How It Works

1. **Zero-driver process tapping** — Uses Apple's native `AudioHardwareCreateProcessTap` (`CATapDescription` with `.mutedWhenTapped`) and binds it into a private CoreAudio Aggregate Device.
2. **Helper grouping** — Automatically groups multi-process renderers (Chrome tabs, Discord/Spotify Electron helpers) under their parent app's icon and fader.
3. **Real-time HAL IOProc** — Runs synchronously on CoreAudio's real-time IO thread (zero allocations) for click-free gain ramping, biquad EQ, crossfeed, soft-knee limiting, VU/spectrum metering, and 30s ring-buffer clipping.

---

## 📄 License

MIT © [Vortexyyy](https://github.com/Vortexyyy)
