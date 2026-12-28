import AppKit

/// Everything here uses made-up songs and timing.
@MainActor
enum GardenChecks {
    static func run() throws {
        checkClock()
        checkIdentity()
        checkPlayerReplies()
        checkWorlds()
        checkLight()
        checkMotionAndCamera()
        try checkSongChanges()
        try checkPictures()
        if let folder = ProcessInfo.processInfo.environment["GARDEN_SHOTS"] {
            try GardenFixture.save(try Renderer(samples: SampleBuffer()), to: URL(fileURLWithPath: folder))
        }
    }

    private static func near(_ a: Double?, _ b: Double, _ tolerance: Double = 1e-6) -> Bool { a.map { abs($0 - b) <= tolerance } ?? false }

    private static func checkClock() {
        var clock = GrowthClock(at: 100)
        clock.setPlaying(true, at: 100)
        clock.observe(PlaybackTiming(position: 50, duration: 200, observedAt: 100))
        require(near(clock.progress(at: 100), 0.25), "Entering partway should show it at once")
        require(near(clock.progress(at: 120), 0.35), "Time should pass between readings")
        clock.setPlaying(false, at: 120)
        require(near(clock.progress(at: 500), 0.35), "A pause should freeze growth")
        clock.setPlaying(true, at: 500)
        require(near(clock.progress(at: 510), 0.4), "Paused time should not count")
        clock.observe(PlaybackTiming(position: 180, duration: 200, observedAt: 510))
        require(near(clock.progress(at: 510), 0.9), "Seeking forward")
        clock.observe(PlaybackTiming(position: 20, duration: 200, observedAt: 511))
        require(near(clock.progress(at: 511), 0.1), "Seeking back")
        clock.observe(PlaybackTiming(position: 190, duration: 200, observedAt: 400))
        require(near(clock.progress(at: 511), 0.1), "An older reading should be ignored")
        require(near(clock.progress(at: 9999), 1), "Growth should stop at the end of the song")
        clock.observe(PlaybackTiming(position: 0, duration: 200, observedAt: 9999))
        require(near(clock.progress(at: 9999), 0), "A repeat should start again")
        clock.observe(PlaybackTiming(position: nil, duration: nil, observedAt: 10000))
        require(near(clock.progress(at: 10009), 0.05), "A reading without details should keep the known timing")

        for (position, duration) in [(10, 0), (10, -5), (10, .nan), (10, .infinity), (-1, 200), (.nan, 200), (nil, 200), (10, nil), (nil, nil)] as [(Double?, Double?)] {
            var c = GrowthClock(at: 0)
            c.setPlaying(true, at: 0)
            c.observe(PlaybackTiming(position: position, duration: duration, observedAt: 0))
            require(c.songProgress(at: 5) == nil, "Unusable timing should not give a percentage")
            let start = c.progress(at: 0), later = c.progress(at: 100), end = c.progress(at: 1e6)
            require(start == GrowthClock.unknownStart && later > start && end >= later && end <= GrowthClock.unknownLimit + 1e-9, "The fallback should be slow and bounded")
            c.setPlaying(false, at: 100)
            require(near(c.progress(at: 900), later), "The fallback should only count playback")
            c.observe(PlaybackTiming(position: 150, duration: 200, observedAt: 900))
            require(near(c.progress(at: 900), 0.75), "Real timing should replace the fallback")
        }
        for i in 0...100 {
            let p = Float(i) / 100
            require(GardenGrowth.amount(p, birth: 0.3, span: 0.2) <= GardenGrowth.amount(p + 0.01, birth: 0.3, span: 0.2))
        }
        print("Garden growth clock passed")
    }

    private static func checkIdentity() {
        // Fixed numbers: these must never change between launches or machines.
        var random = GardenRandom(1, stream: "architecture")
        let first = random.next()
        require(first == 0x397c_ea3f_f9b4_a607, "The generator changed: \(String(first, radix: 16)). Every song would get a new world")

        let song = Track(title: "Naïve Song", artist: "The Band", album: "Record", genre: "Jazz", id: "A1")
        let retyped = Track(title: "naive  song", artist: "THE BAND", album: "record ", genre: "jazz", id: "A1")
        require(GardenIdentity(song) == GardenIdentity(retyped), "Case, accents and spacing should not matter")
        var other = song
        other.id = "A2"
        require(GardenIdentity(other).track != GardenIdentity(song).track, "Identifiers should separate songs with the same name")
        require(GardenIdentity(other).album == GardenIdentity(song).album, "Songs on an album should share its look")
        let plain = Track(title: "X", artist: "Y", album: "Z"), sibling = Track(title: "W", artist: "Y", album: "Z")
        require(GardenIdentity(plain) == GardenIdentity(plain) && GardenIdentity(plain).genre == GardenIdentity(sibling).genre)

        let labels: [(String, GardenGenre?)] = [
            ("Jazz", .jazz), ("HIP-HOP/RAP", .hiphop), ("Hip Hop", .hiphop), ("R&B/Soul", .hiphop), ("Electronica", .electronic), ("Drum & Bass", .electronic),
            ("Dubstep", .electronic), ("Dub", .reggae), ("Indie Rock", .indie), ("Alternative", .indie), ("Singer/Songwriter", .indie), ("Hard Rock", .rock),
            ("Rock & Roll", .rock), ("Heavy Metal", .metal), ("Classical Crossover", .classical), ("New Age", .ambient), ("Ska", .reggae), ("Bluegrass", .country),
            ("Jazz/Rock", .jazz), ("Rock/Jazz", .rock), ("Pop, Country", .country), ("Pop", nil), ("", nil), ("Wrap", nil), ("🎷", nil),
        ]
        for (label, genre) in labels { require(GardenGenre(label: label) == genre, "\(label) gave \(String(describing: GardenGenre(label: label)))") }
        print("Garden identity and genres passed")
    }

    private static func checkPlayerReplies() {
        func read(_ parts: [String], error: String = "") -> NowPlaying.Reading { .init(output: parts.joined(separator: "\u{1F}"), error: error, at: 7) }
        let full = read(["playing", "T", "A", "B", "AA", "Jazz", "ID", "12,5", "200.0"])
        require(full.state == .playing && full.track == Track(title: "T", artist: "A", album: "B", albumArtist: "AA", genre: "Jazz", id: "ID"))
        require(full.timing == PlaybackTiming(position: 12.5, duration: 200, observedAt: 7), "A decimal comma should be understood")
        let sparse = read(["paused", "T", "", "", "", "", "", "", "missing value"])
        require(sparse.state == .paused && sparse.track == Track(title: "T") && sparse.timing?.duration == nil && sparse.timing?.position == nil)
        require(read(["playing", "", "", "", "", "", "", "1", "2"]).track == nil, "A reply without a song should not invent one")
        require(read(["stopped"]).state == .stopped && read(["notrunning"]).state == .notRunning)
        require(read([""], error: "error -1743").state == .noAccess && read([""], error: "other").state == .stopped)

        let known = Track(title: "T", artist: "A", album: "B", genre: "Jazz", id: "1")
        require(Track(title: "T", artist: "A", album: "B").filled(from: known) == known, "A thinner reading should keep known details")
        require(Track(title: "U", artist: "A", album: "B").filled(from: known).genre.isEmpty, "Details must not leak into the next song")
        require(!Track(title: "T", artist: "A", album: "B", id: "2").isSameSong(as: known))
        require(!Track(title: "U", artist: "C", album: "D", id: "1").isSameSong(as: known), "A stream can keep its identifier between songs")
        print("Player replies passed")
    }

    private static func bytes<T>(_ values: [T]) -> Data { values.withUnsafeBytes { Data($0) } }

    private static func checkWorlds() {
        for genre in GardenGenre.allCases {
            for title in ["One", "Two", "Three", "Four"] {
                let world = GardenWorld(GardenIdentity(GardenFixture.song(genre.rawValue, title: title)))
                require(world.identity.genre == genre, "\(genre) should be its own neighbourhood")
                require(world.indices.allSatisfy { Int($0) < world.vertices.count })
                require(world.vertices.allSatisfy { v in (0..<4).allSatisfy { v.place[$0].isFinite && v.facing[$0].isFinite } && abs(v.place.x) < 9 && abs(v.place.z) < 9 },
                        "Bad geometry in \(genre) \(title)")
                require(world.plants.count > 2000 && world.plants.count < 40000, "\(genre) \(title) has \(world.plants.count) plant parts")
                for p in world.plants {
                    require((0..<4).allSatisfy { p.start[$0].isFinite && p.end[$0].isFinite && p.root[$0].isFinite && p.form[$0].isFinite })
                    require(p.start.w + p.end.w <= 1.001 && p.root.w + p.form.w <= 1.001, "Every plant should be fully grown by the end")
                }
                for g in world.groups {
                    let births = world.plants[g.range].map(\.firstSeen)
                    require(zip(births, births.dropFirst()).allSatisfy { $0 <= $1 }, "Plants should be in order of birth")
                }
                let early = world.plants.filter { $0.firstSeen <= 0 }.count
                require(early > 0 && early < world.plants.count / 5, "\(genre) should start nearly bare, with a few seedlings")
            }
        }
        let identity = GardenIdentity(GardenFixture.song("Jazz")), a = GardenWorld(identity), b = GardenWorld(identity)
        require(bytes(a.vertices) == bytes(b.vertices) && bytes(a.plants) == bytes(b.plants) && a.shade == b.shade, "A replay should recreate the same world")
        let c = GardenWorld(GardenIdentity(GardenFixture.song("Jazz", title: "Another")))
        require(bytes(a.vertices) != bytes(c.vertices) && bytes(a.plants) != bytes(c.plants), "Another song should get another layout")
        print("Garden worlds passed")
    }

    private static func checkLight() {
        for color: SIMD3<Float> in [.zero, .one, [0.5, 0.5, 0.5], [0, 1, 0], [0.02, 0, 0]] {
            let palette = Palette(ground: .zero, accents: [color, color, color])
            for genre in GardenGenre.allCases {
                for step in 0...10 {
                    let light = GardenLight(mood: GardenKits.mood(genre), palette: palette, progress: Float(step) / 10)
                    for c in light.accents + [light.skyTop, light.skyLow, light.ambient, light.sunColor] {
                        require(c.min() >= 0 && c.max() <= 1.4 && c.max() > 0.1, "Unreadable colour \(c) for \(color)")
                    }
                    require(light.sun.y > 0.25, "The sun should stay up")
                }
            }
        }
        print("Garden light passed")
    }

    private static func checkMotionAndCamera() {
        var motion = GardenMotion()
        for _ in 0..<600 { motion.advance(by: 1 / 60, bass: .infinity, mid: 5, treble: .nan, beat: 1) }
        for v in [motion.bass, motion.mid, motion.treble, motion.energy, motion.beat] { require(v >= 0 && v <= 1, "Movement should be bounded") }
        for _ in 0..<1800 { motion.advance(by: 1 / 60, bass: 0, mid: 0, treble: 0, beat: 0) }
        require(motion.energy < 0.01 && motion.bass < 0.01, "Quiet should settle")
        motion.gust()
        let start = motion.gustFront
        motion.advance(by: 1, bass: 0, mid: 0, treble: 0, beat: 0)
        require(motion.gustFront > start && motion.gustStrength > 0)
        motion.advance(by: 10, bass: 0, mid: 0, treble: 0, beat: 0)
        require(motion.gustStrength == 0, "A gust should pass")

        var camera = GardenCamera()
        camera.drag(dx: 100, dy: 9000)
        camera.scroll(50)
        for _ in 0..<60 { camera.advance(by: 1 / 60) }
        require(camera.pitch == GardenCamera.pitches.upperBound && camera.zoom <= GardenCamera.zooms.upperBound, "The camera should stay in bounds")
        let held = camera.yaw
        camera.advance(by: 1)
        require(camera.yaw == held, "The view should rest after a drag")
        for _ in 0..<1200 { camera.advance(by: 1 / 60) }
        require(camera.yaw != held && abs(camera.pitch - GardenCamera.restPitch) < 0.05, "It should ease back to turning slowly")
        print("Garden movement and camera passed")
    }

    private static func checkSongChanges() throws {
        let renderer = try Renderer(samples: SampleBuffer()), garden = renderer.garden
        let songs = ["Jazz", "Rock", "Country", "Ambient"].map { GardenFixture.song($0) }
        func time(_ position: Double, _ song: Track) { garden.observe(PlaybackTiming(position: position, duration: 100, observedAt: CACurrentMediaTime()), of: song) }
        func run(_ seconds: Double) { for _ in 0..<Int(seconds * 60) { renderer.advance(by: 1.0 / 60) } }
        func shows(_ song: Track, _ progress: Float) -> Bool { garden.shown.map { $0.identity == GardenIdentity(song) && abs($0.progress - progress) < 0.02 } ?? false }

        garden.setSong(songs[0])
        time(50, songs[0])
        require(garden.shown == nil && garden.worldCount == 0, "Nothing should be built while the garden is closed")
        garden.open()
        run(0.1)
        garden.finishWork()
        renderer.advance(by: 1.0 / 60)
        require(shows(songs[0], 0.5), "Entering halfway should show a half-grown garden at once")
        run(1)

        for _ in 0..<5 { garden.setSong(songs[0]) }
        run(0.2)
        require(shows(songs[0], 0.5) && garden.mistiness == 0, "Repeated details should change nothing")
        time(10, songs[0])
        run(2)
        require(shows(songs[0], 0.1) && garden.mistiness == 0, "A backward seek should stay in the same world")

        // The next song's timing can arrive before its name.
        time(80, songs[1])
        run(1)
        require(shows(songs[0], 0.1), "Another song's timing should not touch this one")
        garden.setSong(songs[1])
        require(shows(songs[0], 0.1), "The old world should keep its look until the mist closes")

        // Skip quickly, with every world finishing in the background before the next request.
        garden.finishWork()
        garden.setSong(songs[2])
        garden.finishWork()
        garden.setSong(songs[3])
        time(30, songs[3])
        time(90, songs[1])   // a late reading for a song already skipped
        for _ in 0..<240 {
            renderer.advance(by: 1.0 / 60)
            garden.finishWork()
            require(garden.worldCount <= 2, "Only the outgoing and incoming worlds should be kept")
            require(shows(songs[0], 0.1) || shows(songs[3], 0.3), "A skipped song's world should never appear")
        }
        require(shows(songs[3], 0.3) && garden.mistiness == 0, "The last song should win")

        // Back to the previous song before its world is gone.
        garden.setSong(songs[0])
        run(0.4)
        garden.setSong(songs[3])
        time(30, songs[3])
        run(3)
        require(shows(songs[3], 0.3) && garden.mistiness == 0)

        // Details that arrive late.
        let bare = Track(title: "Late", artist: "Someone", album: "Album")
        garden.setSong(bare)
        time(40, bare)
        garden.finishWork()
        run(4)
        var known = bare
        known.id = "77"
        garden.setSong(known)
        run(0.2)
        require(shows(bare, 0.4) && garden.mistiness == 0, "A late identifier should keep the world")
        known.genre = "Metal"
        garden.setSong(known)
        garden.finishWork()
        run(4)
        require(garden.shown?.identity.genre == .metal && abs(garden.shown!.progress - 0.4) < 0.02, "A late genre should change the world and keep the growth")

        renderer.directing = true
        renderer.isPlaying = true
        let scene = renderer.scene
        run(5)
        require(renderer.scene == scene, "Director should wait while the garden is open")
        garden.close()
        run(1.5)
        require(garden.weight == 0 && garden.worldCount == 0, "Leaving should release the worlds")
        print("Garden song changes passed")
    }

    private static func checkPictures() throws {
        let input = SampleBuffer(), size = CGSize(width: 320, height: 200)
        let active = try Renderer(samples: input), silent = try Renderer(samples: SampleBuffer())
        func frame(_ r: Renderer) -> Data {
            guard let data = r.snapshot(size: size)?.0.dataProvider?.data else { fail("Garden render failed") }
            return data as Data
        }
        func changed(_ a: Data, _ b: Data) -> Int { zip(a, b).filter { abs(Int($0) - Int($1)) > 5 }.count }
        let song = GardenFixture.song("Jazz")

        let scene = frame(silent)
        var stages: [Data] = []
        for p in [0, 0.25, 0.5, 0.75, 1] {
            GardenFixture.pose(silent, song, progress: p)
            stages.append(frame(silent))
        }
        require(changed(scene, stages[0]) > 20000, "The garden should cover the scene")
        for (a, b) in zip(stages, stages.dropFirst()) { require(changed(a, b) > 2000, "Each part of the song should look different") }
        GardenFixture.pose(silent, song, progress: 0)
        require(changed(frame(silent), stages[0]) < 50, "Going back to the start should look like the start")

        // The same moment with and without sound, then with a gust.
        for r in [active, silent] { GardenFixture.pose(r, song, progress: 0.9) }
        for i in 0..<90 {
            input.write((0..<800).map { Float(sin(Double(i * 800 + $0) * 0.009)) })
            for r in [active, silent] { r.advance(by: 1.0 / 60) }
        }
        require(changed(frame(active), frame(silent)) > 500, "Missing audio response in the garden")
        let still = try Renderer(samples: SampleBuffer())
        GardenFixture.pose(still, song, progress: 0.9)
        GardenFixture.pose(silent, song, progress: 0.9)
        silent.garden.gust()
        for _ in 0..<90 { for r in [still, silent] { r.advance(by: 1.0 / 60) } }
        require(changed(frame(still), frame(silent)) > 500, "A gust should move the plants")

        silent.garden.close()
        for _ in 0..<120 { silent.advance(by: 1.0 / 60) }
        require(changed(frame(silent), scene) < 6000, "Leaving should show the scene again")
        print("Garden pictures passed")
    }
}
