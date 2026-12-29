import AppKit

struct Track: Equatable {
    var player = Player.music
    var title = ""
    var artist = ""
    var album = ""
    var albumArtist = ""
    var genre = ""
    /// The player's own identifier, if it has one.
    var id = ""
    var bpm: Int?
    /// Where Spotify says the cover is.
    var artworkLink = ""

    /// True when only details differ, such as a genre or an artist that arrived late.
    func isSameSong(as other: Track) -> Bool {
        guard player == other.player else { return false }
        let sameNames = title == other.title && artist == other.artist && album == other.album
        guard !id.isEmpty, !other.id.isEmpty else { return sameNames }
        // Some streams keep one identifier while the songs change, often with no artist or album.
        // So the title must match, and the other names may be missing but must not disagree.
        func agree(_ a: String, _ b: String) -> Bool { a == b || a.isEmpty || b.isEmpty }
        return id == other.id && title == other.title && agree(artist, other.artist) && agree(album, other.album)
    }

    /// True when there is no song, such as just after switching to an app that has not named one.
    var isBlank: Bool { title.isEmpty && id.isEmpty }

    /// Keeps details that a later, less complete reading of the same song left out.
    func filled(from earlier: Track) -> Track {
        guard isSameSong(as: earlier) else { return self }
        var t = self
        if t.artist.isEmpty { t.artist = earlier.artist }
        if t.album.isEmpty { t.album = earlier.album }
        if t.albumArtist.isEmpty { t.albumArtist = earlier.albumArtist }
        if t.genre.isEmpty { t.genre = earlier.genre }
        if t.id.isEmpty { t.id = earlier.id }
        if t.bpm == nil { t.bpm = earlier.bpm }
        if t.artworkLink.isEmpty { t.artworkLink = earlier.artworkLink }
        return t
    }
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

    private(set) var state = State.stopped
    private(set) var player = Player.music
    private(set) var track = Track()
    /// A new song or a correction, sent without waiting for its cover. True if a cover is being looked for.
    var onTrack: ((Track, Bool) -> Void)?
    /// The result of each look for the current song's cover. Nil if there was none, though a later look may find it.
    var onArtwork: ((Track, CGImage?) -> Void)?
    /// Sent with every reading, including the ones that find the same song. Can arrive before `onTrack`.
    var onTiming: ((Track, PlaybackTiming) -> Void)?
    /// The app whose sound to follow, or nil for either. Sent with every reading.
    var onSource: ((Player?) -> Void)?
    /// Garden Mode reads more often, to notice seeks.
    var interval = 5.0 {
        didSet { if timer != nil, interval != oldValue { schedule(); refresh() } }
    }

    private let queue = DispatchQueue(label: "visualizer.nowplaying")
    private var active: Player?    // only used on `queue`
    private var timer: Timer?
    /// Looks for a cover without holding up anything else, and replies on the main thread.
    private let findArtwork: (Track, @escaping (CGImage?) -> Void) -> Void
    private var looks = 0          // left for this song
    private var request = 0        // the latest look; replies to older ones are dropped
    private var isLooking = false

    init(findArtwork: @escaping (Track, @escaping (CGImage?) -> Void) -> Void = NowPlaying.readArtwork) {
        self.findArtwork = findArtwork
    }

    func start() {
        for player in Player.allCases {
            DistributedNotificationCenter.default().addObserver(
                forName: player.changeNotification, object: nil, queue: .main
            ) { [weak self] _ in self?.refresh() }
        }
        schedule()
        refresh()
    }

    private func schedule() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in self?.refresh() }
    }

    /// The app being followed, or an open one if that has quit. Only used on `queue`.
    private var target: Player? { ([active].compactMap { $0 } + Player.allCases).first(where: \.isRunning) }

    /// Says exactly "play" or "pause" rather than toggling, and reports what happened.
    func playPause(then report: @escaping (String) -> Void) {
        queue.async { [self] in
            var message = "Open Music or Spotify to play something"
            if let player = target {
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
            guard let player = target else { return }
            _ = Self.osascript("tell application \"\(player.name)\" to \(command(player))")
        }
    }

    private func refresh() {
        queue.async { [self] in
            // Only ask apps that are open: asking would launch them.
            let readings = Player.allCases.filter(\.isRunning).map(Self.read)
            let chosen = Self.choose(from: readings, current: active)
            active = chosen?.player
            let source = Self.source(from: readings, chosen: chosen)
            DispatchQueue.main.async {
                // With nothing open, the last song stays on show.
                self.handle(chosen ?? Reading(player: self.player, state: .notRunning))
                self.onSource?(source)
            }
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

    /// Only the followed app should be heard. But if nothing is known to be playing and an app will
    /// not say what it is doing, that app may be the one making the sound, so listen to either.
    static func source(from readings: [Reading], chosen: Reading?) -> Player? {
        guard let chosen else { return nil }
        if chosen.state != .playing, readings.contains(where: { $0.state == .noAccess }) { return nil }
        return chosen.player
    }

    /// Each detail is read on its own, because some kinds of track lack some of them.
    private static func read(_ player: Player) -> Reading {
        let details = player.details.map { "try\nset end of found to (\($0)) as text\non error\nset end of found to \"\"\nend try" }
        let result = osascript("""
        if application "\(player.name)" is not running then return "notrunning"
        tell application "\(player.name)"
            set s to "playing"
            if player state is stopped then return "stopped"
            if player state is paused then set s to "paused"
            set t to current track
            set found to {s}
            \(details.joined(separator: "\n"))
        end tell
        set AppleScript's text item delimiters to character id 31
        return found as text
        """)
        return Reading(output: result.output, error: result.error, at: CACurrentMediaTime(), from: player)
    }

    /// Main thread only.
    func handle(_ reading: Reading) {
        state = reading.state
        if reading.player != player {
            // Nothing from the app left behind may arrive late or linger, even if the new one has no song yet.
            player = reading.player
            (looks, isLooking) = (0, false)
            request += 1
            let hadSong = !track.isBlank
            track = Track(player: player)
            if hadSong && reading.track == nil { onTrack?(track, false) }
        }
        guard let found = reading.track else { return }
        let next = found.filled(from: track)
        if let timing = reading.timing { onTiming?(next, timing) }
        if next != track {
            if !next.isSameSong(as: track) { isLooking = false }   // the old song's look no longer counts
            track = next
            looks = 4
            onTrack?(next, true)
        }
        guard looks > 0, !isLooking else { return }
        looks -= 1
        isLooking = true
        request += 1
        let number = request
        findArtwork(track) { [weak self] art in
            guard let self, number == self.request, self.isLooking else { return }
            self.isLooking = false
            if art != nil { self.looks = 0 }
            self.onArtwork?(self.track, art)
        }
    }

    private static func readArtwork(of track: Track, then reply: @escaping (CGImage?) -> Void) {
        DispatchQueue.global(qos: .utility).async {
            let art = track.player == .music ? musicArtwork(of: track) : download(track.artworkLink)
            DispatchQueue.main.async { reply(art) }
        }
    }

    /// One reply from a player, with every detail optional.
    struct Reading {
        var player = Player.music
        var state = State.stopped
        var track: Track?
        var timing: PlaybackTiming?

        init(player: Player, state: State) { (self.player, self.state) = (player, state) }

        /// `output` is the play state followed by the player's `details`, in order.
        init(output: String, error: String, at now: Double, from player: Player = .music) {
            self.player = player
            // AppleScript's way of saying that something is unknown.
            let parts = output.components(separatedBy: "\u{1F}").map { $0 == "missing value" ? "" : $0 }
            switch parts[0] {
            case "notrunning": state = .notRunning
            case "playing": state = .playing
            case "paused": state = .paused
            case "stopped": state = .stopped
            default: state = error.contains("-1743") ? .noAccess : .stopped
            }
            guard parts.count == 1 + player.details.count else { return }
            var found = Track(player: player, title: parts[1], artist: parts[2], album: parts[3], albumArtist: parts[4], id: parts[5])
            guard !found.title.isEmpty || !found.id.isEmpty else { return }   // between songs
            // Some regions write a decimal comma.
            func number(_ text: String) -> Double? { Double(text.replacingOccurrences(of: ",", with: ".")) }
            var length = number(parts[7])
            switch player {
            case .music:
                found.genre = parts[8]
                if let bpm = Int(parts[9]), bpm > 0 { found.bpm = bpm }
            case .spotify:
                length = length.map { $0 / 1000 }   // Spotify counts in milliseconds
                found.artworkLink = parts[8]
            }
            track = found
            timing = PlaybackTiming(position: number(parts[6]), duration: length, observedAt: now)
        }
    }

    /// Whether a reply of title and identifier still names this song. Different songs can share a title.
    static func confirms(_ reply: String, _ track: Track) -> Bool {
        let parts = reply.components(separatedBy: "\u{1F}")
        guard parts.count == 2, parts[0] == track.title else { return false }
        return parts[1].isEmpty || track.id.isEmpty || parts[1] == track.id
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

    /// Nil if there is no cover, or if the song changed while it was being read.
    private static func musicArtwork(of track: Track) -> CGImage? {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("visualizer-art-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: file) }
        let result = osascript("""
        tell application "Music" to set artData to raw data of artwork 1 of current track
        set f to open for access POSIX file "\(file.path)" with write permission
        write artData to f
        close access f
        set {n, i} to {"", ""}
        tell application "Music"
            try
                set n to name of current track
            end try
            try
                set i to persistent ID of current track
            end try
        end tell
        return n & character id 31 & i
        """)
        guard confirms(result.output, track) else { return nil }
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
