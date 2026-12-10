import Foundation

/// Lightweight bridge for reading and controlling Spotify / Apple Music playback.
enum NowPlayingBridge {
    static func fetch() -> NowPlayingInfo? {
        if let spotify = queryApp(
            bundleCheck: "Spotify",
            script: """
            if application "Spotify" is running then
                tell application "Spotify"
                    if player state is playing then
                        return (name of current track) & "|||" & (artist of current track) & "|||playing"
                    else if player state is paused then
                        return (name of current track) & "|||" & (artist of current track) & "|||paused"
                    end if
                end tell
            end if
            """
        ) {
            return spotify
        }

        if let music = queryApp(
            bundleCheck: "Music",
            script: """
            if application "Music" is running then
                tell application "Music"
                    if player state is playing then
                        return (name of current track) & "|||" & (artist of current track) & "|||playing"
                    end if
                end tell
            end if
            """
        ) {
            return music
        }
        return nil
    }

    static func togglePlayPause(appName: String) {
        runScript("tell application \"\(appName)\" to playpause")
    }

    static func nextTrack(appName: String) {
        runScript("tell application \"\(appName)\" to next track")
    }

    static func previousTrack(appName: String) {
        runScript("tell application \"\(appName)\" to previous track")
    }

    static func pause() {
        runScript("""
        if application "Spotify" is running then tell application "Spotify" to pause
        if application "Music" is running then tell application "Music" to pause
        """)
    }

    private static func queryApp(bundleCheck: String, script: String) -> NowPlayingInfo? {
        var err: NSDictionary?
        guard let appleScript = NSAppleScript(source: script),
              let output = appleScript.executeAndReturnError(&err).stringValue,
              !output.isEmpty else {
            return nil
        }
        let parts = output.components(separatedBy: "|||")
        guard parts.count >= 3 else { return nil }
        return NowPlayingInfo(
            title: parts[0],
            artist: parts[1],
            appName: bundleCheck,
            isPlaying: parts[2] == "playing"
        )
    }

    private static func runScript(_ source: String) {
        DispatchQueue.global(qos: .userInitiated).async {
            var err: NSDictionary?
            NSAppleScript(source: source)?.executeAndReturnError(&err)
        }
    }
}
