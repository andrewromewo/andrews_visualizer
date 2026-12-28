import AppKit

/// The music apps the visualizer can follow.
enum Player: String, CaseIterable {
    case music = "com.apple.Music"
    case spotify = "com.spotify.client"

    var name: String { self == .music ? "Music" : "Spotify" }
    var isRunning: Bool { !NSRunningApplication.runningApplications(withBundleIdentifier: rawValue).isEmpty }
    /// Posted by the app whenever its song or play state changes.
    var changeNotification: Notification.Name {
        .init(self == .music ? "com.apple.Music.playerInfo" : "com.spotify.client.PlaybackStateChanged")
    }
    var previousCommand: String { self == .music ? "back track" : "previous track" }

    /// True for the app itself and its helper processes, any of which may make the sound.
    func owns(process bundleID: String) -> Bool { bundleID == rawValue || bundleID.hasPrefix(rawValue + ".") }
}
