import Foundation

/// Out-of-process osascript bridge for reading and controlling Spotify / Apple Music playback.
/// Uses /usr/bin/osascript instead of in-process NSAppleScript so it never touches HIToolbox/AppKit event queues.
enum NowPlayingBridge {
    static func fetch() -> NowPlayingInfo? {
        if let spotify = runOsascript(
            """
            if application "Spotify" is running then
                tell application "Spotify"
                    if player state is playing then
                        return (name of current track) & "|||" & (artist of current track) & "|||playing|||" & (artwork url of current track) & "|||" & (player position) & "|||" & ((duration of current track) / 1000)
                    else if player state is paused then
                        return (name of current track) & "|||" & (artist of current track) & "|||paused|||" & (artwork url of current track) & "|||" & (player position) & "|||" & ((duration of current track) / 1000)
                    end if
                end tell
            end if
            """
        ), let info = parse(spotify, appName: "Spotify") {
            return info
        }

        if let music = runOsascript(
            """
            if application "Music" is running then
                tell application "Music"
                    if player state is playing then
                        return (name of current track) & "|||" & (artist of current track) & "|||playing"
                    end if
                end tell
            end if
            """
        ), let info = parse(music, appName: "Music") {
            return info
        }

        return nil
    }

    static func togglePlayPause(appName: String) {
        runOsascriptAsync("tell application \"\(appName)\" to playpause")
    }

    static func nextTrack(appName: String) {
        runOsascriptAsync("tell application \"\(appName)\" to next track")
    }

    static func previousTrack(appName: String) {
        runOsascriptAsync("tell application \"\(appName)\" to previous track")
    }

    static func seek(appName: String, seconds: Double) {
        runOsascriptAsync("tell application \"\(appName)\" to set player position to \(max(0, seconds))")
    }

    static func pause() {
        runOsascriptAsync("""
        if application "Spotify" is running then tell application "Spotify" to pause
        if application "Music" is running then tell application "Music" to pause
        """)
    }

    private static func parse(_ output: String, appName: String) -> NowPlayingInfo? {
        let parts = output.trimmingCharacters(in: .whitespacesAndNewlines).components(separatedBy: "|||")
        guard parts.count >= 3, !parts[0].isEmpty else { return nil }
        let artwork = parts.count >= 4 && !parts[3].isEmpty ? parts[3] : nil
        let pos = parts.count >= 5 ? (Double(parts[4]) ?? 0) : 0
        let dur = parts.count >= 6 ? (Double(parts[5]) ?? 0) : 0
        return NowPlayingInfo(
            title: parts[0],
            artist: parts[1],
            appName: appName,
            isPlaying: parts[2] == "playing",
            artworkURL: artwork,
            position: pos,
            duration: dur
        )
    }

    private static func runOsascript(_ script: String) -> String? {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        task.arguments = ["-e", script]
        let pipe = Pipe()
        task.standardOutput = pipe
        task.standardError = FileHandle.nullDevice
        do {
            try task.run()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            task.waitUntilExit()
            return String(data: data, encoding: .utf8)
        } catch {
            return nil
        }
    }

    private static func runOsascriptAsync(_ script: String) {
        DispatchQueue.global(qos: .userInitiated).async {
            _ = runOsascript(script)
        }
    }
}
