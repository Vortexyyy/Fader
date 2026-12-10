<div align="center">

# Fader

**Native per-app volume mixer, real-time DSP, and audio routing for macOS.**

Zero virtual drivers. Zero kernel extensions. Pure Swift 6 & CoreAudio Process Taps.

[![macOS 15+](https://img.shields.io/badge/macOS-15.0%2B-111111?style=flat-square&logo=apple&logoColor=white)](https://github.com/Vortexyyy/Fader/releases)
[![Swift 6](https://img.shields.io/badge/Swift-6.0-F05138?style=flat-square&logo=swift&logoColor=white)](https://swift.org)
[![License: MIT](https://img.shields.io/badge/License-MIT-30D158?style=flat-square)](LICENSE)
[![Zero Drivers](https://img.shields.io/badge/Drivers-None-0A84FF?style=flat-square)](#architecture)

[Download](https://github.com/Vortexyyy/Fader/releases) · [Features](#features) · [Shortcuts](#shortcuts--automation) · [Architecture](#architecture) · [Build from Source](#build-from-source)

</div>

---

## Why Fader

macOS still ships without a per-app volume mixer. Existing alternatives either cost \$45+, install fragile virtual audio drivers, or lack real-time DSP. **Fader** uses Apple's native CoreAudio Process Tap API (`AudioHardwareCreateProcessTap`) to mix, equalize, route, and record individual apps directly in memory with zero system drivers.

| Capability | Fader | macOS Built-in | Paid Mixers (\$40+) |
| :--- | :---: | :---: | :---: |
| Per-app volume, mute & **200% soft-limited boost** | **Yes** | No | Yes |
| Zero virtual drivers / zero kernel extensions | **Yes** | Yes | No |
| One-click output switching & Bluetooth battery % | **Yes** | Partial | Yes |
| Per-app 3-band EQ, AutoEQ, Crossfeed & Night Mode | **Yes** | No | Yes |
| Live 12-band Spectrum Analyzer & per-app VU meters | **Yes** | No | Partial |
| 30-second rolling audio clip recorder (`.wav`) | **Yes** | No | No |
| Dual-output Mirror (two headphones at once) | **Yes** | No | Yes |
| iPhone Wi-Fi Remote (QR code) & CoreMIDI faders | **Yes** | No | No |
| Free & Open Source (MIT) | **Yes** | — | No |

---

## Features

### Mixing & Audio Control
- **Control-Center-style pill sliders** with dynamic app-icon color tinting, live RMS VU glow, and trackpad haptic snap at 100% unity.
- **200% transparent boost** backed by a `0.85` soft-knee limiter — genuinely louder without harsh digital clipping.
- **One-click output switching** in the header with Bluetooth / AirPods battery percentages and per-device volume memory.
- **System Sounds (`systemsoundserverd`)** isolated as its own controllable row.
- **Microphone management** with quick mute, input gain slider, and live indicator for apps actively using your mic.

### Real-Time DSP
- **3-band biquad EQ** (Bass / Mid / Treble) per app + built-in **AutoEQ headphone presets** (AirPods Pro, Sony XM5, Sennheiser HD600, Bass Boost, Vocal Clarity).
- **BS2B Headphone Crossfeed**, **Night Mode** dynamic range compressor, **Stereo Balance**, **Mono**, **0–500ms Lip-Sync Delay**, and **Per-App Volume Ceiling**.
- **30-second rolling audio clip buffer** — save the last 30 seconds of any app to `~/Desktop/Fader Clips/` as 16-bit PCM `.wav`.

### Workflow & Ecosystem
- **Now Playing mini-card** with live album artwork, spring animations, and play/pause/skip controls for Spotify & Apple Music.
- **DAW Solo mode** (`⌥`-click any mute button), **Custom Profiles**, **App-Triggered Profile Switching**, **Auto-Ducking** during calls, **Night Schedule (11pm–7am)**, and **Fade-out Sleep Timer**.
- **Notch Floating Pill**, **Global Hotkeys + Native HUD**, **Top-Bar Scroll-Wheel**, **iPhone Wi-Fi Remote**, **CoreMIDI (CC 0–6)**, **`fader://` URL scheme**, and **Raycast script**.

---

## Install

### Download Release
Grab the latest `.dmg` from [GitHub Releases](https://github.com/Vortexyyy/Fader/releases) and drag **Fader.app** to `/Applications`.

### Homebrew
```bash
brew install --cask Vortexyyy/fader/fader
```

### Build from Source
Requires **macOS 15.0+** and **Swift 6.0+**:
```bash
git clone https://github.com/Vortexyyy/Fader.git
cd Fader
chmod +x scripts/bundle.sh
./scripts/bundle.sh
cp -R dist/Fader.app /Applications/Fader.app
open /Applications/Fader.app
```

> **Permissions:** macOS prompts for **System Audio Recording** (`NSAudioCaptureUsageDescription`) to tap per-app audio locally in memory, and **Automation** (`NSAppleEventsUsageDescription`) for Spotify/Music playback controls. Fader collects zero telemetry and never sends audio off your Mac.

---

## Shortcuts & Automation

<details>
<summary><strong>Keyboard Shortcuts, MIDI &amp; URL Scheme</strong></summary>

| Trigger | Action |
| :--- | :--- |
| `⌘ ⇧ M` | Mute / unmute focused app (with floating HUD) |
| `⌘ ⇧ ↑` / `⌘ ⇧ ↓` | Focused app volume ±10% |
| `⌘ ⇧ K` | Toggle global Microphone Mute |
| `⌥ + Click Mute` | Solo app (DAW mode) |
| `Scroll Top Menu Bar` | Master volume (`⌥ + Scroll` for focused app) |
| `MIDI CC 0–6` | Map physical MIDI faders to Master & active apps |

**URL Scheme** (works with Raycast via [`raycast/fader-volume.sh`](raycast/fader-volume.sh), Apple Shortcuts, and Stream Deck):
```bash
open "fader://set?app=Spotify&vol=40"
open "fader://mute?app=Chrome"
open "fader://solo?app=Discord"
open "fader://profile?name=Gaming"
```

</details>

---

## Architecture

```mermaid
flowchart LR
    A[Running Apps + Helpers] -->|CoreAudio Process List| B[AudioEngine]
    B -->|CATapDescription .mutedWhenTapped| C[ProcessTapController]
    C -->|Real-Time HAL IOProc| D[RealTimeDSP: EQ / Crossfeed / Delay / Soft-Knee Limiter]
    D -->|Primary + Optional Mirror| E[Output Devices]
    D -->|RMS + 12-Band Energy| F[SwiftUI MenuBarExtra + Spectrum + VU]
    D -->|30s Ring Buffer| G[WAV Clip Export]
```

---

## Contributing & License

Contributions are welcome — see [CONTRIBUTING.md](CONTRIBUTING.md).
Released under the [MIT License](LICENSE).
