import AppKit

struct Track: Equatable {
    var player = Player.music
    var title = ""
    var artist = ""
    var album = ""
}

protocol PlaybackControls {
    func playPause(then report: @escaping (String) -> Void)
    func next()
    func previous()
}

/// Follows whichever of Music and Spotify is playing, and sends it simple commands.
/// Uses `osascript` in the background so a slow reply never stalls the visuals.
final class NowPlaying: PlaybackControls {
    enum State { case notRunning, stopped, paused, playing, noAccess }

    struct Reading {
        var player: Player
        var state: State
        var track: Track?
        var artworkLink = ""   // Spotify only
    }

    private(set) var state = State.stopped
    private(set) var player = Player.music
    var onTrack: ((Track, CGImage?) -> Void)?

    private let queue = DispatchQueue(label: "visualizer.nowplaying")
    private var timer: Timer?
    // The rest is only touched on `queue`.
    private var active: Player?
    private var retries = 0
    private var lastRead = Track()

    func start() {
        for player in Player.allCases {
            DistributedNotificationCenter.default().addObserver(
                forName: player.changeNotification, object: nil, queue: .main
            ) { [weak self] _ in self?.refresh() }
        }
        timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in self?.refresh() }
        refresh()
    }

    /// Says exactly "play" or "pause" rather than toggling, and reports what happened.
    func playPause(then report: @escaping (String) -> Void) {
        queue.async { [self] in
            var message = "Open Music or Spotify to play something"
            if let player = active, player.isRunning {
                let result = Self.osascript("""
                tell application "\(player.name)"
                    if player state is playing then
                        pause
                        return "Paused"
                    end if
                    play
                    return "Playing"
                end tell
                """)
                if result.output.isEmpty { NSLog("Play or pause failed: %@", result.error) }
                message = result.output.isEmpty ? "\(player.name) did not respond" : result.output
            }
            DispatchQueue.main.async { report(message) }
        }
    }
    func next() { send { _ in "next track" } }
    func previous() { send { $0.previousCommand } }

    private func send(_ command: @escaping (Player) -> String) {
        queue.async { [self] in
            guard let player = active, player.isRunning else { return }
            _ = Self.osascript("tell application \"\(player.name)\" to \(command(player))")
        }
    }

    private func refresh() {
        queue.async { [self] in
            // Only ask apps that are open: asking would launch them.
            let readings = Player.allCases.filter(\.isRunning).map(Self.read)
            guard let reading = Self.choose(from: readings, current: active) else {
                active = nil
                DispatchQueue.main.async { self.state = .notRunning }
                return
            }
            active = reading.player
            DispatchQueue.main.async {
                self.state = reading.state
                self.player = reading.player
            }

            guard let track = reading.track else { return }
            let changed = track != lastRead
            if changed { retries = 3 }
            else if retries > 0 { retries -= 1 }
            else { return }
            lastRead = track
            let art = reading.player == .music ? Self.musicArtwork() : Self.download(reading.artworkLink)
            if art != nil { retries = 0 }
            guard changed || art != nil else { return }
            DispatchQueue.main.async { self.onTrack?(track, art) }
        }
    }

    /// The app that is playing wins. If both or neither are, stay with the current one.
    static func choose(from readings: [Reading], current: Player?) -> Reading? {
        let playing = readings.filter { $0.state == .playing }
        let candidates = playing.isEmpty ? readings : playing
        return candidates.first { $0.player == current }
            ?? candidates.first { $0.state == .paused }
            ?? candidates.first
    }

    private static func read(_ player: Player) -> Reading {
        // Spotify gives a web link to the cover. Local files may not have one.
        let link = player == .spotify ? "try\nset link to artwork url of current track\nend try" : ""
        let result = osascript("""
        tell application "\(player.name)"
            set s to "playing"
            if player state is stopped then return "stopped"
            if player state is paused then set s to "paused"
            set link to ""
            \(link)
            set d to character id 31
            return s & d & (name of current track) & d & (artist of current track) & d & (album of current track) & d & link
        end tell
        """)
        return parse(result.output, error: result.error, from: player)
    }

    static func parse(_ output: String, error: String, from player: Player) -> Reading {
        let parts = output.components(separatedBy: "\u{1F}")
        guard parts.count == 5 else {
            return Reading(player: player, state: error.contains("-1743") ? .noAccess : .stopped)
        }
        return Reading(player: player, state: parts[0] == "playing" ? .playing : .paused,
                       track: Track(player: player, title: parts[1], artist: parts[2], album: parts[3]),
                       artworkLink: parts[4] == "missing value" ? "" : parts[4])
    }

    /// Fetches a cover over HTTPS, keeping no cookies or cache.
    static func download(_ link: String) -> CGImage? {
        guard let url = URL(string: link), url.scheme == "https" else { return nil }
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        let done = DispatchSemaphore(value: 0)
        var image: CGImage?
        session.dataTask(with: URLRequest(url: url, timeoutInterval: 6)) { data, response, _ in
            if (response as? HTTPURLResponse)?.statusCode == 200, let data,
               let source = CGImageSourceCreateWithData(data as CFData, nil) {
                image = CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
            }
            done.signal()
        }.resume()
        return done.wait(timeout: .now() + 8) == .success ? image : nil
    }

    private static func musicArtwork() -> CGImage? {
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
