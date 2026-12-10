# Fader

A lightweight, native macOS menu-bar volume mixer with per-app volume control (up to 150% boost), mute toggles, and per-app audio output routing — with **no virtual audio drivers or kernel extensions**.

Built in Swift + SwiftUI using Apple's native CoreAudio Process Tap API (`AudioHardwareCreateProcessTap`).

## Requirements

- macOS 15.0+ (Apple Silicon or Intel)
- Swift 6.0+ / Xcode Command Line Tools

## Build & Run

```bash
chmod +x scripts/bundle.sh
./scripts/bundle.sh
open dist/Fader.app
```

On first use (when you adjust an app's slider), macOS will prompt for **System Audio Recording** permission so Fader can tap and scale that app's audio stream.

## How It Works

1. Discovers running audio processes via `kAudioHardwarePropertyProcessObjectList`.
2. When an app's volume, mute state, or output device is changed from default, Fader creates a private `CATapDescription` with `.mutedWhenTapped` and binds it with the target output device into a private CoreAudio Aggregate Device.
3. A real-time IOProc scales incoming Float32 samples with linear gain ramping (to prevent clicks/pops) and outputs directly to the chosen device.

## License

MIT
