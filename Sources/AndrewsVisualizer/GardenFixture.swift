import AppKit

/// Made-up songs and timing, for looking at the garden without a player.
enum GardenFixture {
    static let duration = 200.0

    static func song(_ genre: String, title: String = "Fixture", album: String = "Garden Tests") -> Track {
        Track(title: title, artist: "Nobody", album: album, genre: genre, id: "fixture-\(genre)-\(title)")
    }

    /// One world as it grows, a song from every genre, and a song with no details. `save` adds every place.
    static let pictures: [(name: String, song: Track, progress: Double?)] =
        [0, 0.25, 0.5, 0.75, 1].map { ("Growth \(Int($0 * 100))", song("Jazz"), $0) }
            + GardenGenre.allCases.map { ("Genre \($0.rawValue)", song($0.rawValue == "hiphop" ? "Hip-Hop/Rap" : $0.rawValue), 0.8) }
            + [("Same album", song("Jazz", title: "Another"), 0.8), ("No details", Track(title: "Untitled"), nil)]

    /// Puts the garden into an exact, still state. `progress` nil means the player gave no timing.
    static func pose(_ renderer: Renderer, _ track: Track, progress: Double?, yaw: Double = 0.62, selection: GardenSetting? = nil) {
        let now = CACurrentMediaTime()
        renderer.garden.setSong(track, at: now, selection: selection)
        if let progress {
            renderer.garden.observe(PlaybackTiming(position: progress * duration, duration: duration, observedAt: now), of: track)
        }
        renderer.garden.open()
        renderer.garden.settle(at: now, yaw: yaw)
    }

    /// Writes every picture and a log of GPU times, at a normal and a Retina size.
    static func save(_ renderer: Renderer, to folder: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var log = ""
        let settings = GardenSetting.allCases.map { ($0.rawValue, song("R&B"), Optional(0.8)) }
        for (name, song, progress) in pictures + settings {
            pose(renderer, song, progress: progress, selection: GardenSetting(rawValue: name))
            for (label, size) in [("", CGSize(width: 1120, height: 700)), (" @2x", CGSize(width: 2880, height: 1800))] {
                guard let (image, seconds) = renderer.snapshot(size: size) else { continue }
                let line = String(format: "%@%@ gpu %.2f ms", name, label, seconds * 1000)
                print(line)
                log += line + "\n"
                if label.isEmpty {
                    try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent("\(name).png"))
                }
            }
        }
        try log.write(to: folder.appendingPathComponent("log.txt"), atomically: true, encoding: .utf8)
    }

    /// `--garden-snapshots <folder>` saves the pictures and quits. `--garden-demo [genre or place]`
    /// opens the garden with a song that loops every minute. Neither one listens to Music or reads from it, though the playback keys still work in the demo.
    static func startIfAsked(_ app: AppDelegate) -> Bool {
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--garden-snapshots"), i + 1 < args.count {
            do { try save(app.renderer, to: URL(fileURLWithPath: args[i + 1])) } catch { NSLog("Garden pictures failed: %@", "\(error)") }
            DispatchQueue.main.async { NSApp.terminate(nil) }
            return true
        }
        guard let i = args.firstIndex(of: "--garden-demo") else { return false }
        let track = song(i + 1 < args.count ? args[i + 1] : "Jazz", title: "Demo")
        app.receive(track, artwork: nil)
        app.renderer.garden.setSong(track, selection: GardenSetting(rawValue: track.genre))   // no cover is coming
        app.enterGarden()
        app.demoPlaying = true
        func restart() { app.renderer.garden.observe(PlaybackTiming(position: 0, duration: 60, observedAt: CACurrentMediaTime()), of: track) }
        restart()
        Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { _ in restart() }
        return true
    }
}
