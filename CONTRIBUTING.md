# Contributing to Fader

Thanks for your interest in contributing to **Fader**!

## Development Setup

1. Clone the repository:
   ```bash
   git clone https://github.com/Vortexyyy/Fader.git
   cd Fader
   ```
2. Build in debug mode:
   ```bash
   swift build
   ```
3. Build a signed `.app` bundle for testing CoreAudio permissions:
   ```bash
   ./scripts/bundle.sh
   open dist/Fader.app
   ```

## Guidelines

- **Real-time safety:** Never allocate heap memory or call `@MainActor` inside the CoreAudio `AudioDeviceIOProc` block in `ProcessTapController.swift`.
- **Swift 6 concurrency:** Keep the codebase warning-free under Swift 6 strict concurrency.
- **Pull requests:** Keep PRs focused, include a brief description of what changed, and verify `swift build` passes cleanly.
