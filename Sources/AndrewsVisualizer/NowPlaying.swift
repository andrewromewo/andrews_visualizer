import AppKit

struct Track: Equatable {
    var title = ""
    var artist = ""
    var album = ""
}

protocol PlaybackControls {
    func playPause(then report: @escaping (String) -> Void)
    func next()
    func previous()
}

/// Reads the current song from Music and sends it simple commands.
/// Uses `osascript` in the background so a slow reply never stalls the visuals.
final class NowPlaying: PlaybackControls {
    enum State { case notRunning, stopped, paused, playing, noAccess }

    private(set) var state = State.stopped
    private(set) var track = Track()
    var onTrack: ((Track, CGImage?) -> Void)?

    private let queue = DispatchQueue(label: "visualizer.nowplaying")
    private var timer: Timer?
    private var retries = 0
    private var lastRead = Track()   // only touched on `queue`

    func start() {
        DistributedNotificationCenter.default().addObserver(
            forName: .init("com.apple.Music.playerInfo"), object: nil, queue: .main
        ) { [weak self] _ in self?.refresh() }
        timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in self?.refresh() }
        refresh()
    }

    /// Says exactly "play" or "pause" rather than toggling, and reports what happened.
    func playPause(then report: @escaping (String) -> Void) {
        queue.async {
            let result = Self.osascript("""
            if application "Music" is not running then return "Open Music to play something"
            tell application "Music"
                if player state is playing then
                    pause
                    return "Paused"
                end if
                play
                return "Playing"
            end tell
            """)
            if result.output.isEmpty { NSLog("Play or pause failed: %@", result.error) }
            DispatchQueue.main.async { report(result.output.isEmpty ? "Music did not respond" : result.output) }
        }
    }
    func next() { send("next track") }
    func previous() { send("back track") }

    private func send(_ command: String) {
        queue.async {
            _ = Self.osascript("if application \"Music\" is running then tell application \"Music\" to \(command)")
        }
    }

    private func refresh() {
        queue.async { [self] in
            // The running check keeps this from launching Music.
            let result = Self.osascript("""
            if application "Music" is not running then return "notrunning"
            tell application "Music"
                set s to player state as text
                if s is "stopped" then return s
                set d to character id 31
                return s & d & (name of current track) & d & (artist of current track) & d & (album of current track)
            end tell
            """)
            let parts = result.output.components(separatedBy: "\u{1F}")
            let state: State
            switch parts[0] {
            case "notrunning": state = .notRunning
            case "playing", "fast forwarding", "rewinding": state = .playing
            case "paused": state = .paused
            case "stopped": state = .stopped
            default: state = result.error.contains("-1743") ? .noAccess : .stopped
            }
            DispatchQueue.main.async { self.state = state }

            guard parts.count == 4 else { return }
            let track = Track(title: parts[1], artist: parts[2], album: parts[3])
            let changed = track != lastRead
            if changed { retries = 3 }
            else if retries > 0 { retries -= 1 }
            else { return }
            lastRead = track
            let art = Self.artwork()
            if art != nil { retries = 0 }
            guard changed || art != nil else { return }
            DispatchQueue.main.async {
                self.track = track
                self.onTrack?(track, art)
            }
        }
    }

    private static func artwork() -> CGImage? {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("visualizer-art-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: file) }
        _ = osascript("""
        tell application "Music" to set artData to raw data of artwork 1 of current track
        set f to open for access POSIX file "\(file.path)" with write permission
        write artData to f
        close access f
        """)
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
    }

    private static func osascript(_ script: String) -> (output: String, error: String) {
        let process = Process(), out = Pipe(), err = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", script]
        process.standardOutput = out
        process.standardError = err
        do { try process.run() } catch { return ("", error.localizedDescription) }
        let output = out.fileHandleForReading.readDataToEndOfFile()
        let error = err.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (String(decoding: output, as: UTF8.self).trimmingCharacters(in: .newlines),
                String(decoding: error, as: UTF8.self))
    }
}
