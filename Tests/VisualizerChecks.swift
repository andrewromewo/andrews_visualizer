import AppKit

/// Stops with a message and an error code. A crash would make macOS show a report window.
func fail(_ message: String, file: String = #fileID, line: Int = #line) -> Never {
    print("FAILED \(file):\(line) \(message)")
    exit(1)
}
func require(_ condition: Bool, _ message: String = "", file: String = #fileID, line: Int = #line) {
    if !condition { fail(message, file: file, line: line) }
}

@main
struct VisualizerChecks {
    // Compare the last frame before a rapid second selection with the first
    // frame afterwards, at the same clock time. Allow rounding and dithering.
    static func checkFades() throws {
        let renderer = try Renderer(samples: SampleBuffer())
        func frame(_ size: CGSize) -> Data {
            guard let (image, _) = renderer.snapshot(size: size),
                  let data = image.dataProvider?.data else { fail("Fade render failed") }
            return data as Data
        }
        let small = CGSize(width: 160, height: 100)
        let scenes = VisualScene.allCases
        for from in scenes {
            for to in scenes where to != from {
                renderer.show(from, animated: false)
                renderer.show(to)
                renderer.advance(by: 0.27)
                let before = frame(small)
                renderer.show(scenes[(to.rawValue + 1) % scenes.count])
                let after = frame(small)
                require(zip(before, after).allSatisfy { abs(Int($0) - Int($1)) <= 4 })
            }
        }
        // Exercise the mixed-resolution path and the return to direct drawing.
        let retina = VisualScene.presentationSize(for: CGSize(width: 2240, height: 1400))
        renderer.show(.melt, animated: false)
        renderer.show(.grooves)
        renderer.advance(by: 0.35)
        let middle = frame(retina)
        // Render each endpoint at the exact same time as the midpoint.
        renderer.show(.grooves, animated: false)
        let grooves = frame(retina)
        renderer.show(.melt, animated: false)
        let melt = frame(retina)
        for i in stride(from: 0, to: middle.count, by: 137) {
            let expected = (Int(grooves[i]) + Int(melt[i])) / 2
            require(abs(Int(middle[i]) - expected) <= 4)
        }
        print("Scene transitions passed")
    }

    // Compare two renders at the same time so ambient motion and dithering
    // alone cannot satisfy the audio response check.
    static func checkAudioResponse() throws {
        let input = SampleBuffer()
        let active = try Renderer(samples: input)
        let silent = try Renderer(samples: SampleBuffer())
        input.write((0..<4096).map { Float(sin(Double($0) * 0.009)) })
        for _ in 0..<9 {
            active.advance(by: 1.0 / 60)
            silent.advance(by: 1.0 / 60)
        }
        let size = CGSize(width: 320, height: 200)
        for scene in [VisualScene.orbit, .ink, .cathedral, .constellation] {
            active.show(scene, animated: false)
            silent.show(scene, animated: false)
            guard let a = active.snapshot(size: size)?.0.dataProvider?.data,
                  let b = silent.snapshot(size: size)?.0.dataProvider?.data else {
                fail("Could not render audio comparison")
            }
            let changes = zip(a as Data, b as Data).filter { abs(Int($0) - Int($1)) > 5 }
            require(changes.count > 500, "Missing audio response in \(scene.title)")
        }
        print("Orbit, Ink, Cathedral and Constellation audio response passed")
    }

    @MainActor static func main() throws {
        KeyboardChecks.run()
        try GardenChecks.run()

        var director = Director()
        var scene = VisualScene.grooves
        func play(_ frames: Int, _ db: Float, _ activity: Float, beat: Float = 0) {
            for _ in 0..<frames {
                if let next = director.update(scene: scene, dt: 1.0 / 60, loudnessDB: db,
                                              activity: activity, beat: beat) {
                    scene = next
                }
            }
        }
        play(3600, -120, 0)
        require(scene == .grooves)
        play(390, -40, 0.05)
        require(scene == .aurora)
        play(600, -20, 0.85)
        require(scene == .aurora)
        play(345, -20, 0.85)   // a new pick is ready, but waits for a kick
        require(scene == .aurora)
        play(1, -20, 0.85, beat: 1)
        require(scene == .melt)
        play(2700, -20, 0.85)
        require(scene != .melt)
        // Ordinary songs swing around a modest level. Whatever that level is,
        // every scene should get a turn and none should take over.
        for level: Float in [0.08, 0.18, 0.35, 0.6] {
            director = Director()
            scene = .grooves
            var seconds = [Double](repeating: 0, count: VisualScene.allCases.count)
            for i in 0..<(60 * 480) {
                let t = Double(i) / 60
                let swing = Float(0.6 * sin(t / 9) + 0.4 * sin(t / 3.7))
                play(1, -24 + 2 * swing, level * (1 + 0.5 * swing), beat: i % 30 == 0 ? 1 : 0)
                seconds[scene.rawValue] += 1.0 / 60
            }
            print("Level", level, "seconds per scene", seconds.map { Int($0) })
            require(seconds.allSatisfy { $0 > 30 && $0 < 200 })
        }
        print("Director timing passed")
        try checkFades()
        try checkAudioResponse()

        typealias Reading = NowPlaying.Reading
        func pick(_ music: NowPlaying.State?, _ spotify: NowPlaying.State?, current: Player?) -> Player? {
            let readings = [music.map { Reading(player: .music, state: $0) }, spotify.map { Reading(player: .spotify, state: $0) }]
            return NowPlaying.choose(from: readings.compactMap { $0 }, current: current)?.player
        }
        require(pick(nil, nil, current: .music) == nil)
        require(pick(.paused, .playing, current: .music) == .spotify)
        require(pick(.playing, .paused, current: .spotify) == .music)
        require(pick(.playing, .playing, current: .spotify) == .spotify)
        require(pick(.paused, .paused, current: .spotify) == .spotify)
        require(pick(.stopped, .paused, current: nil) == .spotify)
        require(pick(.noAccess, .playing, current: .music) == .spotify)
        require(pick(.paused, nil, current: .spotify) == .music)
        func spotify(_ parts: [String], error: String = "") -> Reading {
            Reading(output: parts.joined(separator: "\u{1F}"), error: error, at: 7, from: .spotify)
        }
        let song = spotify(["playing", "Song", "Artist", "Album", "Various", "spotify:track:1", "12,5", "200000", "https://example.com/a.jpg"])
        require(song.state == .playing && song.track == Track(player: .spotify, title: "Song", artist: "Artist", album: "Album", albumArtist: "Various",
                                                              id: "spotify:track:1", artworkLink: "https://example.com/a.jpg"))
        require(song.timing == PlaybackTiming(position: 12.5, duration: 200, observedAt: 7), "Spotify's length is in milliseconds")
        let bare = spotify(["paused", "Song", "", "", "missing value", "spotify:local:1", "0", "", "missing value"])
        require(bare.state == .paused && bare.track?.albumArtist == "" && bare.track?.artworkLink == "" && bare.timing?.duration == nil)
        require(spotify([""], error: "Not authorized (-1743)").state == .noAccess)

        // Switching apps mid-listen, with a slow cover from the first.
        var asked: [(track: Track, reply: (CGImage?) -> Void)] = [], covers: [Player] = []
        let following = NowPlaying { asked.append(($0, $1)) }
        following.onArtwork = { track, _ in covers.append(track.player) }
        following.handle(song)
        var other = Reading(player: .music, state: .playing)
        other.track = Track(title: "Song", artist: "Artist", album: "Album")   // the same names, but another app
        following.handle(other)
        require(following.player == .music && following.track.artworkLink.isEmpty && asked.count == 2)
        asked[0].reply(nil)
        require(covers.isEmpty, "A cover from the app left behind should be dropped")
        asked[1].reply(nil)
        require(covers == [.music])

        // Music takes over before it can name a song: nothing of Spotify's may linger or arrive late.
        var told: [Track] = []
        asked = []; covers = []
        let switching = NowPlaying { asked.append(($0, $1)) }
        switching.onTrack = { track, _ in told.append(track) }
        switching.onArtwork = { track, _ in covers.append(track.player) }
        switching.handle(song)
        switching.handle(Reading(player: .music, state: .playing))
        require(told.count == 2 && told[1] == Track(player: .music) && switching.track.isBlank, "The old song should be cleared at once")
        asked[0].reply(nil)
        switching.handle(Reading(player: .music, state: .playing))
        require(covers.isEmpty && asked.count == 1 && told.count == 2, "A late cover should be dropped, and nothing looked up without a song")
        switching.handle(other)
        require(told.last == other.track && asked.count == 2)
        switching.handle(Reading(player: .music, state: .notRunning))
        require(switching.track == other.track, "The last song should stay when its app quits")

        // Only the followed app is heard.
        func heard(_ music: NowPlaying.State?, _ spotify: NowPlaying.State?, current: Player?) -> Player? {
            let readings = [music.map { Reading(player: .music, state: $0) }, spotify.map { Reading(player: .spotify, state: $0) }].compactMap { $0 }
            return NowPlaying.source(from: readings, chosen: NowPlaying.choose(from: readings, current: current))
        }
        require(heard(.playing, .playing, current: .spotify) == .spotify && heard(.playing, .playing, current: .music) == .music)
        require(heard(.paused, .playing, current: .music) == .spotify && heard(.paused, .paused, current: .music) == .music)
        require(heard(.playing, .noAccess, current: nil) == .music)
        require(heard(.paused, .noAccess, current: .music) == nil && heard(.noAccess, .noAccess, current: nil) == nil && heard(nil, nil, current: nil) == nil)
        require(NowPlaying.download("http://example.com/a.jpg") == nil)
        require(Player.spotify.owns(process: "com.spotify.client.helper") && !Player.music.owns(process: "com.apple.MusicOther"))
        print("Player choice passed")

        let buffer = SampleBuffer()
        buffer.sampleRate = 22050
        buffer.write((0..<4096).map { Float(sin(Double($0) * 0.05)) })
        let renderer = try Renderer(samples: buffer)
        renderer.analyzer.update(from: buffer, dt: 1 / 60)
        require(renderer.analyzer.spectrum.allSatisfy { $0.isFinite })
        renderer.ripples = true
        func sweep() {
            for i in 0..<50 {
                renderer.ripple(at: CGPoint(x: 0.2 + Double(i) * 0.012, y: 0.35 + 0.15 * sin(Double(i) / 9)))
                usleep(8000)
            }
        }
        for s in VisualScene.allCases {
            renderer.show(s, animated: false)
            sweep()
            guard let (image, seconds) = renderer.snapshot(size: CGSize(width: 1152, height: 720)) else {
                fail("Snapshot failed")
            }
            if s == .skyline, let path = CommandLine.arguments.dropFirst().first {
                try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
            }
            if let folder = ProcessInfo.processInfo.environment["RIPPLE_SHOTS"] {
                try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?
                    .write(to: URL(fileURLWithPath: folder).appendingPathComponent("\(s.title).png"))
            }
            print(s.title, seconds)
        }
    }
}
