import simd
import AppKit

/// Everything here uses made-up songs and timing.
@MainActor
enum GardenChecks {
    static func run() throws {
        checkClock()
        checkIdentity()
        checkPlayerReplies()
        checkWorlds()
        checkCoast()
        checkFlatTops()
        checkLight()
        checkMotionAndCamera()
        checkSway()
        try checkSongChanges()
        try checkCovers()
        try checkMemory()
        checkArtworkRequests()
        try checkGenres()
        try checkFailures()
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
        require(!clock.observe(PlaybackTiming(position: 180, duration: 200, observedAt: 510)))
        require(near(clock.progress(at: 510), 0.9), "Seeking forward")
        require(!clock.observe(PlaybackTiming(position: 100, duration: 200, observedAt: 510)), "An ordinary seek is not a repeat")
        require(!clock.observe(PlaybackTiming(position: 20, duration: 200, observedAt: 511)), "Nor is a seek from the middle")
        require(near(clock.progress(at: 511), 0.1), "Seeking back")
        clock.observe(PlaybackTiming(position: 190, duration: 200, observedAt: 400))
        require(near(clock.progress(at: 511), 0.1), "An older reading should be ignored")
        require(near(clock.progress(at: 9999), 1), "Growth should stop at the end of the song")
        require(clock.observe(PlaybackTiming(position: 0, duration: 200, observedAt: 9999)), "Going from the end to the start is a repeat")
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
            ("Jazz", .jazz), ("HIP-HOP/RAP", .hiphop), ("Hip Hop", .hiphop), ("R&B/Soul", .rnb), ("Neo Soul", .soul), ("Funk", .funk), ("Electronica", .electronic), ("Drum & Bass", .electronic),
            ("Dubstep", .electronic), ("Dub", .reggae), ("Indie Rock", .indie), ("Alternative", .indie), ("Singer/Songwriter", .indie), ("Hard Rock", .rock),
            ("Rock & Roll", .rock), ("Heavy Metal", .metal), ("Classical Crossover", .classical), ("New Age", .ambient), ("Ska", .reggae), ("Bluegrass", .country),
            ("Jazz/Rock", .jazz), ("Rock/Jazz", .rock), ("Pop, Country", .country), ("Pop", nil), ("", nil), ("Wrap", nil), ("🎷", nil),
        ]
        for (label, genre) in labels { require(GardenGenre(label: label) == genre, "\(label) gave \(String(describing: GardenGenre(label: label)))") }
        let courts = (0..<4096).filter { GardenSetting.pick(for: .jazz, seed: UInt64($0), bpm: nil, cover: nil) == .court }
        require((80...170).contains(courts.count), "Expected about 3% courts, got \(courts.count) of 4096")
        for genre in GardenGenre.allCases {
            require(courts.allSatisfy { GardenSetting.pick(for: genre, seed: UInt64($0), bpm: 140, cover: .zero) == .court })
            let places = (0..<128).map { GardenSetting.pick(for: genre, seed: UInt64($0), bpm: nil, cover: nil) }
            require(Set(places).subtracting([.court]).count >= 3)
        }
        let anywhere = (0..<1000).map { GardenSetting.pick(for: .other, seed: UInt64($0), bpm: nil, cover: nil) }
        for place in GardenSetting.allCases where place != .court {
            require((40...130).contains(anywhere.filter { $0 == place }.count), "Songs without a genre should visit \(place) as often as anywhere")
        }
        for label in ["R&B/Soul", "Hip-Hop/Rap", "Jazz", "Funk", "Neo Soul"] {
            let choices = (1...100).map { i -> GardenSetting in
                let track = GardenFixture.song(label, title: "Song \(i)")
                let id = GardenIdentity(track)
                require(id == GardenIdentity(track))
                return id.setting
            }
            require(Set(choices).count >= 4 && choices.contains(.penthouse))
        }
        func count(_ place: GardenSetting, _ brightness: Float, _ bpm: Int) -> Int {
            (0..<512).filter { GardenSetting.pick(for: .rnb, seed: UInt64($0), bpm: bpm,
                                                 cover: .init(repeating: brightness)) == place }.count
        }
        require(count(.penthouse, 0.1, 95) > count(.penthouse, 0.9, 95))
        require(count(.lounge, 0.5, 135) > count(.lounge, 0.5, 70))
        print("Garden identity and genres passed")
    }

    private static func checkPlayerReplies() {
        func read(_ parts: [String], error: String = "") -> NowPlaying.Reading { .init(output: parts.joined(separator: "\u{1F}"), error: error, at: 7) }
        require(read(["playing","T","A","B","AA","ID","12","200","Jazz","82"]).track?.bpm == 82)
        let full = read(["playing", "T", "A", "B", "AA", "ID", "12,5", "200.0", "Jazz", "0"])
        require(full.state == .playing && full.track == Track(title: "T", artist: "A", album: "B", albumArtist: "AA", genre: "Jazz", id: "ID"))
        require(full.timing == PlaybackTiming(position: 12.5, duration: 200, observedAt: 7), "A decimal comma should be understood")
        let sparse = read(["paused", "T", "", "", "", "", "", "missing value", "", ""])
        require(sparse.state == .paused && sparse.track == Track(title: "T") && sparse.timing?.duration == nil && sparse.timing?.position == nil)
        require(read(["playing", "", "", "", "", "", "1", "2", "", ""]).track == nil, "A reply without a song should not invent one")
        require(read(["stopped"]).state == .stopped && read(["notrunning"]).state == .notRunning)
        require(read([""], error: "error -1743").state == .noAccess && read([""], error: "other").state == .stopped)

        let known = Track(title: "T", artist: "A", album: "B", genre: "Jazz", id: "1")
        require(Track(title: "T", artist: "A", album: "B").filled(from: known) == known, "A thinner reading should keep known details")
        require(Track(title: "U", artist: "A", album: "B").filled(from: known).genre.isEmpty, "Details must not leak into the next song")
        require(!Track(title: "T", artist: "A", album: "B", id: "2").isSameSong(as: known))
        require(!Track(title: "U", artist: "C", album: "D", id: "1").isSameSong(as: known), "A stream can keep its identifier between songs")
        require(Track(title: "T", id: "1").filled(from: known) == known, "Artist and album should be kept too")
        // Two songs from one stream share an identifier, and may both lack an artist and album.
        for (artist, album) in [("", ""), ("Station", ""), ("Station", "Live")] {
            let first = Track(title: "First", artist: artist, album: album, genre: "Jazz", id: "S", bpm: 90)
            let second = Track(title: "Second", artist: artist, album: album, id: "S")
            require(!second.isSameSong(as: first) && second.filled(from: first) == second, "A stream's next song should not inherit details")
        }
        require(!Track(title: "T", artist: "C", album: "B", id: "1").isSameSong(as: known), "Same title by someone else is another song")
        require(!Track(id: "1").isSameSong(as: known), "A blank title should not carry details across")
        let named = Track(title: "Intro", artist: "A", id: "1")
        require(NowPlaying.confirms("Intro\u{1F}1", named) && NowPlaying.confirms("Intro\u{1F}", named), "The right cover should be accepted")
        require(!NowPlaying.confirms("Intro\u{1F}2", named), "Another song with the same title should not lend its cover")
        require(!NowPlaying.confirms("Outro\u{1F}1", named) && !NowPlaying.confirms("", named), "An unconfirmed cover should be dropped")
        print("Player replies passed")
    }

    private static func bytes<T>(_ values: [T]) -> Data { values.withUnsafeBytes { Data($0) } }

    /// Two flat tops at the same height flicker where they overlap, as on a chimney and its collar.
    private static func checkFlatTops() {
        typealias Top = (corners: [SIMD2<Float>], y: Float, face: SIMD4<Float>, material: Float)
        func inside(_ p: SIMD2<Float>, _ t: [SIMD2<Float>]) -> Bool {
            let s = (0..<3).map { i -> Float in let a = t[i], b = t[(i + 1) % 3]; return (b.x - a.x) * (p.y - a.y) - (b.y - a.y) * (p.x - a.x) }
            return s.allSatisfy { $0 > 1e-4 } || s.allSatisfy { $0 < -1e-4 }
        }
        for place in GardenSetting.allCases {
            for title in ["One", "Two", "Three"] {
                let world = GardenWorld(GardenIdentity(GardenFixture.song("Jazz", title: title), selection: place))
                var tops: [Top] = []
                for i in stride(from: 0, to: world.indices.count, by: 3) {
                    let v = (0..<3).map { world.vertices[Int(world.indices[i + $0])] }
                    let (p, q, r) = (v[0].place, v[1].place, v[2].place)
                    let area = abs((q.x - p.x) * (r.z - p.z) - (q.z - p.z) * (r.x - p.x)) / 2
                    guard v[0].facing.y > 0.99999, p.y > 0.4, area > 0.004 else { continue }   // too small to notice
                    tops.append((v.map { [$0.place.x, $0.place.z] }, v[0].place.y, v[0].paint, v[0].place.w))
                }
                tops.sort { $0.y < $1.y }
                for (i, a) in tops.enumerated() {
                    let p = (a.corners[0] + a.corners[1] + a.corners[2]) / 3
                    for b in tops[(i + 1)...].prefix(while: { $0.y - a.y < 0.002 }) + tops[..<i].reversed().prefix(while: { a.y - $0.y < 0.002 })
                    where a.material != b.material || simd_distance(a.face, b.face) > 0.01 {
                        guard inside(p, b.corners), !tops.contains(where: { $0.y > a.y + 0.002 && inside(p, $0.corners) }) else { continue }
                        require(false, "Two tops flicker in \(place) \(title) at \(p), \(a.y)")
                    }
                }
            }
        }
        print("Garden flat tops passed")
    }

    private static func checkCoast() {
        for seed in 0..<12 {
            var plan = GardenRandom(UInt64(seed))
            var site = Site(faces: plan)
            site.ground(.coast, walk: (.paving, Site.pale), road: (.asphalt, Site.dark), soil: Site.pale, random: &plan)
            let surface = Site.level(.water)
            let edges = site.mesh.vertices.filter {
                $0.facing.y == 0 && $0.place.y == surface && $0.place.w == GardenMaterial.water.rawValue
            }
            require(!edges.isEmpty && edges.allSatisfy { $0.surface.w > 0 }, "Open water needs visible sides")
            for v in site.mesh.vertices where v.place.z > 4 && v.place.y <= surface {
                require(v.place.w != GardenMaterial.concrete.rawValue, "No concrete along the exposed sea")
                require(v.place.w != GardenMaterial.metal.rawValue, "Keep pipe outlets on land")
            }
        }
    }

    private static func checkWorlds() {
        for place in GardenSetting.allCases {
            for title in ["One", "Two", "Three", "Four"] {
                let world = GardenWorld(GardenIdentity(GardenFixture.song("Jazz", title: title), selection: place))
                require(world.identity.setting == place, "\(place) should be its own neighbourhood")
                require(world.indices.allSatisfy { Int($0) < world.vertices.count })
                require(world.vertices.allSatisfy { v in (0..<4).allSatisfy { v.place[$0].isFinite && v.facing[$0].isFinite } && abs(v.place.x) < 9 && abs(v.place.z) < 9 },
                        "Bad geometry in \(place) \(title)")
                require(world.plants.count > 2000 && world.plants.count < 40000, "\(place) \(title) has \(world.plants.count) plant parts")
                for p in world.plants {
                    require((0..<4).allSatisfy { p.start[$0].isFinite && p.end[$0].isFinite && p.root[$0].isFinite && p.form[$0].isFinite })
                    require(p.start.w + p.end.w <= 1.001 && p.root.w + p.form.w <= 1.001, "Every plant should be fully grown by the end")
                }
                for g in world.groups {
                    let births = world.plants[g.range].map(\.firstSeen)
                    require(zip(births, births.dropFirst()).allSatisfy { $0 <= $1 }, "Plants should be in order of birth")
                }
                let early = world.plants.filter { $0.firstSeen <= 0 }.count
                require(early > 0 && early < world.plants.count / 5, "\(place) should start nearly bare, with a few seedlings")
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
            for place in GardenSetting.allCases {
                for step in 0...10 {
                    let light = GardenLight(mood: GardenKits.mood(place), palette: palette, progress: Float(step) / 10)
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

    private static func checkSway() {
        for fps in [30, 60, 120] {
            let dt = 1.0 / Double(fps)
            var sway = GardenSway()
            // Count the distance travelled across a wrap, including a seek and tempo change.
            func travel(_ seconds: Int, _ bpm: Int?, start: Double = 0, kicks: Bool = false, playing: Bool = true) -> Double {
                var total = 0.0
                for frame in 1...(fps * seconds) {
                    let before = sway.beats
                    sway.advance(by: dt, bpm: bpm, position: start + Double(frame) * dt,
                                 playing: playing, kick: kicks && frame % (fps / 2) == 0)
                    let step = (sway.beats - before).remainder(dividingBy: 8)
                    require(step > 0 && step < 5 * dt, "Sway should never reverse or jump")
                    total += step
                }
                return total
            }
            _ = travel(30, 120)
            require(near(travel(4, 120, start: 30), 8, 0.01), "120 BPM should take four seconds per cycle")
            require(abs((sway.beats - 68).remainder(dividingBy: 8)) < 0.01)
            require(travel(1, 60, start: 101) > 1.5, "A slower tempo should ease in")
            _ = travel(30, 60, start: 102)
            require(near(travel(8, 60, start: 132), 8, 0.01))
            sway.forgetTempo()
            _ = travel(30, nil, kicks: true)
            require(near(travel(4, nil, kicks: true), 8, 0.02), "Steady kicks should supply missing tempo")
            _ = travel(25, nil, playing: false)
            require(near(travel(4, nil, playing: false), 5, 0.01), "A pause should settle into a quiet breeze")
        }

        // Hits in beats within a four-beat bar, and the tempo the sway should settle on.
        func settled(_ bpm: Double, kicks: [Double], snares: [Double]) -> Double? {
            var sway = GardenSway()
            for frame in 1...3600 {
                func hit(_ drum: [Double]) -> Bool {
                    let now = Double(frame) / 60 * bpm / 60, last = Double(frame - 1) / 60 * bpm / 60
                    return drum.contains { floor((now - $0) / 4) > floor((last - $0) / 4) }
                }
                sway.advance(by: 1.0 / 60, bpm: nil, position: nil, playing: true, kick: hit(kicks), snare: hit(snares))
            }
            return sway.estimate.map { $0 * 60 }
        }
        for bpm in [70.0, 85, 95, 120] {
            for kicks in [[0, 1.5, 2], [0, 0.75, 2.5]] {
                require(near(settled(bpm, kicks: kicks, snares: [1, 3]) ?? 0, bpm, 1), "The snare should set the pace at \(bpm)")
                require(settled(bpm, kicks: kicks, snares: []) == nil, "Uneven kicks should not set a pace at \(bpm)")
            }
            require(near(settled(bpm, kicks: [0, 2], snares: []) ?? 0, bpm, 1), "Kicks on 1 and 3 should give the full tempo at \(bpm)")
        }
        require(near(settled(174, kicks: [0, 2.5], snares: [1, 3]) ?? 0, 87, 1), "Very fast songs should sway at half speed")

        // The same through real sound: kicks on 1, 2.5 and 3, noise bursts on 2 and 4, at 90 BPM.
        let buffer = SampleBuffer(), analyzer = Analyzer()
        var noise = GardenRandom(3), sway = GardenSway(), snares = 0
        for frame in 0..<1800 {
            buffer.write((0..<735).map { i in
                let beat = (Double(frame * 735 + i) / 44100 * 1.5).truncatingRemainder(dividingBy: 4)
                func since(_ hits: [Double]) -> Double { hits.map { (beat - $0 + 4).truncatingRemainder(dividingBy: 4) }.min()! / 1.5 }
                let k = since([0, 1.5, 2]), s = since([1, 3])
                return Float(0.8 * exp(-k * 14) * sin(k * 320)) + Float(0.35 * exp(-s * 16)) * noise.range(-1, 1)
            })
            analyzer.update(from: buffer, dt: 1.0 / 60)
            if analyzer.snare { snares += 1 }
            sway.advance(by: 1.0 / 60, bpm: nil, position: nil, playing: true, kick: analyzer.beat == 1, snare: analyzer.snare)
        }
        require((20...25).contains(snares), "Expected about 22 snares, heard \(snares)")
        require(near((sway.estimate ?? 0) * 60, 90, 1.5), "The heard snare should set the pace, got \((sway.estimate ?? 0) * 60)")
        print("Garden sway passed")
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
        // They lead to the world a replay with all the details gives, and keep the growth.
        var known = bare
        for detail in [{ $0.id = "77" }, { $0.albumArtist = "Various" }, { $0.genre = "Metal" }] as [(inout Track) -> Void] {
            detail(&known)
            garden.setSong(known)
            garden.finishWork()
            run(4)
            require(shows(known, 0.4) && garden.mistiness == 0, "A late detail should complete the world and keep the growth")
            garden.setSong(bare)
            run(0.5)
            require(shows(known, 0.4) && garden.mistiness == 0, "A thinner reading should change nothing")
        }
        garden.setSong(songs[0])
        garden.finishWork()
        run(4)
        garden.setSong(known)
        garden.finishWork()
        time(40, known)
        run(4)
        require(shows(known, 0.4), "A replay should bring back the completed world")

        // Repeat: the mature garden stays put until the mist hides it.
        time(97, known)
        run(3)
        require(shows(known, 0.97) && garden.mistiness == 0, "A seek should not raise the mist")
        time(1, known)
        run(0.5)
        require(shows(known, 0.97) && garden.mistiness > 0, "A repeat should close the mist first")
        run(3)
        require(shows(known, 0.01) && garden.mistiness == 0, "Then the song should start over")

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

    private static func checkCovers() throws {
        let dark = SIMD3<Float>(repeating: 0.1)
        func place(_ song: Track, _ cover: SIMD3<Float>?) -> GardenIdentity { GardenIdentity(song, cover: cover) }
        // Songs whose place depends on the cover, so a wrong choice shows.
        let songs = Array((1...200).map { GardenFixture.song("R&B", title: "Cover \($0)") }.filter { place($0, nil) != place($0, dark) }.prefix(4))
        let renderer = try Renderer(samples: SampleBuffer()), garden = renderer.garden
        func run(_ seconds: Double) {
            for _ in 0..<Int(seconds * 60) { garden.finishWork(); renderer.advance(by: 1.0 / 60) }
        }

        garden.setSong(songs[0], coverPending: true)
        garden.open()
        run(1)
        require(garden.shown == nil && garden.weight == 0, "Nothing should show before the place is chosen")
        garden.setSong(songs[0], cover: dark)
        run(1)
        require(garden.shown?.identity == place(songs[0], dark), "A cover that comes in time should help choose")

        garden.setSong(songs[1], coverPending: true)
        run(2)
        require(garden.shown?.identity == place(songs[0], dark) && garden.mistiness == 1, "The mist should hold while the next song waits")
        garden.setSong(songs[1], cover: dark)
        run(3)
        require(garden.shown?.identity == place(songs[1], dark) && garden.mistiness == 0)

        garden.setSong(songs[2], coverPending: true)
        run(6)
        require(garden.shown?.identity == place(songs[2], nil) && garden.mistiness == 0, "Without a cover the wait should end")
        garden.setSong(songs[2], cover: dark)
        run(2)
        garden.close()
        run(2)
        garden.open()
        run(2)
        require(garden.shown?.identity == place(songs[2], nil) && garden.mistiness == 0, "A late cover should not move the song")

        // Skip to a waiting song and back while the first is still being built.
        garden.setSong(songs[3])
        garden.setSong(songs[1], coverPending: true)
        garden.setSong(songs[3])
        run(4)
        require(garden.shown?.identity == place(songs[3], nil) && garden.mistiness == 0, "Skipping back should not get stuck in the mist")

        // With the garden closed nothing has been shown, so any cover still counts.
        garden.close()
        run(2)
        garden.setSong(songs[0], coverPending: true)
        run(10)
        garden.setSong(songs[0], cover: dark)
        garden.open()
        run(2)
        require(garden.shown?.identity == place(songs[0], dark), "A cover from before the garden opened should count")
        print("Garden covers passed")
    }

    private static func checkMemory() throws {
        let suite = "GardenChecks-\(UUID().uuidString)", defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let dark = SIMD3<Float>(repeating: 0.1)
        let song = (1...200).map { GardenFixture.song("R&B", title: "Memory \($0)") }
            .first { GardenIdentity($0).setting != GardenIdentity($0, cover: dark).setting }!
        func visit(_ steps: (Garden) -> Void) throws -> GardenSetting? {
            let renderer = try Renderer(samples: SampleBuffer()), garden = renderer.garden
            garden.memory = GardenMemory(defaults: defaults)
            garden.open()
            steps(garden)
            for _ in 0..<120 { garden.finishWork(); renderer.advance(by: 1.0 / 60) }
            return garden.shown?.identity.setting
        }
        let first = try visit { $0.setSong(song, cover: dark) }
        require(first == GardenIdentity(song, cover: dark).setting)
        // Two seconds is less than the wait for a cover, so this also shows that nothing waited.
        let again = try visit { $0.setSong(song, coverPending: true) }
        require(again == first, "A later listen should keep the place, even without its cover")

        // On a first listen, a late genre still counts, and the final place is the one kept.
        var bare = GardenFixture.song("", title: "Late genre")
        let start = try visit { $0.setSong(bare) }
        require(start == GardenIdentity(bare).setting)
        defaults.removePersistentDomain(forName: suite)
        let plain = bare
        bare.genre = "Metal"
        let settled = try visit { $0.setSong(plain); $0.setSong(bare) }
        require(settled == GardenIdentity(bare).setting && GardenMemory(defaults: defaults).place(for: GardenIdentity(bare).track) == settled)

        // A provisional match must not overwrite the choice for a newly identified recording.
        let unidentified = Track(title: "One", artist: "A", album: "B", genre: "Jazz")
        let remembered = GardenMemory(defaults: defaults)
        remembered.remember(.farm, for: GardenIdentity(unidentified).track)
        var recording = unidentified
        recording.id = "SecondRecording"
        let identified = GardenIdentity(recording)
        let actual = try visit { $0.setSong(unidentified); $0.setSong(recording) }
        require(actual == identified.setting && GardenMemory(defaults: defaults).place(for: identified.track) == identified.setting,
                "A late identifier must not inherit the provisional place on a cache miss")

        let small = GardenMemory(defaults: defaults, limit: 2)
        for i in 1...3 { small.remember(.farm, for: UInt64(i)) }
        let read = GardenMemory(defaults: defaults)
        require(read.place(for: 1) == nil && read.place(for: 2) == .farm && read.place(for: 3) == .farm, "The oldest should be dropped")
        print("Garden memory passed")
    }

    static func cover(_ gray: CGFloat) -> CGImage {
        let c = CGContext(data: nil, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 32, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        c.setFillColor(red: gray, green: gray, blue: gray, alpha: 1)
        c.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        return c.makeImage()!
    }

    /// Covers that are slow, missing or too late, without Music.
    private static func checkArtworkRequests() {
        var asked: [(track: Track, reply: (CGImage?) -> Void)] = [], log: [String] = []
        let music = NowPlaying { asked.append(($0, $1)) }
        music.onTrack = { log.append("track \($0.title) \($1)") }
        music.onArtwork = { log.append("cover \($0.title) \($1 != nil)") }
        func read(_ title: String, genre: String = "") {
            music.handle(.init(output: ["playing", title, "", "", "", "S", "1", "200", genre, ""].joined(separator: "\u{1F}"), error: "", at: 1))
        }
        read("One", genre: "Jazz")
        require(log == ["track One true"] && asked.count == 1, "A song should not wait for its cover")
        read("One")
        require(asked.count == 1, "Only one look at a time")
        read("Two")
        require(log.last == "track Two true" && asked.count == 2 && music.track.genre.isEmpty, "A slow cover should not hold up the next song")
        asked[0].reply(cover(0.5))
        require(log.count == 2, "A cover for the song before should be dropped")
        asked[1].reply(nil)
        read("Two")
        require(log.last == "cover Two false" && asked.count == 3, "A missing cover should be looked for again")
        asked[2].reply(cover(0.5))
        read("Two")
        require(log.last == "cover Two true" && asked.count == 3, "A found cover should end the looking")
        read("Three")
        for i in 3..<7 { asked[i].reply(nil); read("Three") }
        require(asked.count == 7, "The looking should stop after four tries, got \(asked.count - 3)")
        print("Artwork requests passed")
    }

    static func genreReply(_ songs: [(artist: String, title: String, genre: String)]) -> Data {
        try! JSONSerialization.data(withJSONObject: ["results": songs.map { ["artistName": $0.artist, "trackName": $0.title, "primaryGenreName": $0.genre] }])
    }

    private static func checkGenres() throws {
        let suite = "GenreChecks-\(UUID().uuidString)", defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        func song(_ title: String, id: String = "spotify:track:1", player: Player = .spotify) -> Track { Track(player: player, title: title, artist: "Beyoncé", id: id) }

        require(GenreLookup.plain("Song (feat. Someone) - 2011 Remaster") == "Song" && GenreLookup.plain("(Untitled)") == "(Untitled)")
        let url = GenreLookup.search(for: song("Rock & Roll - Live"))!.absoluteString
        require(url.hasPrefix("https://itunes.apple.com/search?") && url.contains("%26") && !url.contains("Live"), "Got \(url)")
        let mixed = genreReply([("Tribute Band", "Halo", "Karaoke"), ("Beyonce", "Other", "Pop"), ("Beyoncé", "Halo (Live)", "R&B/Soul")])
        require(GenreLookup.genre(in: mixed, for: song("Halo")) == "R&B/Soul", "The same song by the same artist should win")
        require(GenreLookup.genre(in: genreReply([("Tribute Band", "Halo", "Karaoke")]), for: song("Halo")) == "", "Another artist's genre should not count")
        require(GenreLookup.genre(in: Data("oops".utf8), for: song("Halo")) == nil)
        func genre(_ artist: String, _ title: String, _ reply: (String, String, String)) -> String? {
            GenreLookup.genre(in: genreReply([reply]), for: Track(player: .spotify, title: title, artist: artist, id: "spotify:track:1"))
        }
        require(genre("Art", "Song", ("The Carters", "Song", "Hip-Hop/Rap")) == "", "Part of a name is another artist")
        require(genre("The Carters", "Song", ("Art", "Song", "Jazz")) == "")
        require(genre("Art", "Song", ("Art", "Other", "Jazz")) == "Jazz", "Another song by the same artist will do")
        require(genre("Art", "Song", ("Someone & Art", "Song", "Jazz")) == "Jazz" && genre("Art", "Song", ("Bob feat. Art", "Song", "Jazz")) == "Jazz")
        require(genre("Art", "Song", ("Someone & Art", "Other", "Jazz")) == "", "A shared credit counts only for the same song")

        var asked = 0, answer: Data? = nil
        func lookup() -> GenreLookup { GenreLookup(defaults: defaults) { _, reply in asked += 1; reply(answer) } }
        func find(_ track: Track) -> String? {
            var result: String??
            let genres = lookup()
            genres.find(track) { result = .some($0) }
            withExtendedLifetime(genres) { while result == nil { RunLoop.main.run(until: Date().addingTimeInterval(0.005)) } }
            return result!
        }
        require(lookup().isOn, "The lookup should be on by default")
        for other in [song("Halo", player: .music), song("Ad", id: "spotify:ad:1"), song("Mine", id: "spotify:local:1"), song("")] {
            require(!lookup().wants(other), "\(other.id) should not be sent")
        }
        require(find(song("Halo")) == nil && asked == 1 && lookup().wants(song("Halo")), "A failed search should be tried again")
        answer = mixed
        require(find(song("Halo")) == "R&B/Soul" && asked == 2)
        require(lookup().known(song("Halo")) == "R&B/Soul" && find(song("Halo")) == nil && asked == 2, "An answer should be remembered, not asked for again")
        answer = genreReply([])
        require(find(song("Unknown", id: "spotify:track:2")) == nil && lookup().known(song("Unknown", id: "spotify:track:2")) == "" && asked == 3)
        lookup().isOn = false
        require(!lookup().wants(song("New", id: "spotify:track:3")) && find(song("New", id: "spotify:track:3")) == nil && asked == 3, "Nothing should be sent when switched off")
        require(lookup().known(song("Halo")) == "R&B/Soul")

        // In the garden: wait briefly for the genre, and replace a place remembered from before it was known.
        let renderer = try Renderer(samples: SampleBuffer()), garden = renderer.garden
        garden.memory = GardenMemory(defaults: defaults)
        func run(_ seconds: Double) { for _ in 0..<Int(seconds * 60) { garden.finishWork(); renderer.advance(by: 1.0 / 60) } }
        let plain = song("Garden", id: "spotify:track:4")
        var known = plain
        known.genre = "Country"
        garden.memory!.remember(.neon, for: GardenIdentity(plain).track)
        garden.setSong(plain)
        garden.setSong(plain, genrePending: true)
        garden.open()
        run(1)
        require(garden.shown == nil, "The garden should wait for the genre")
        garden.setSong(known)
        run(2)
        require(garden.shown?.identity == GardenIdentity(known) && garden.mistiness == 0, "The genre should choose the place")
        garden.setSong(song("Slow", id: "spotify:track:5"), genrePending: true)
        run(6)
        require(garden.shown?.identity == GardenIdentity(song("Slow", id: "spotify:track:5")) && garden.mistiness == 0, "A slow lookup should not hold up the garden")
        print("Genre lookup passed")
    }

    private static func checkFailures() throws {
        let size = CGSize(width: 160, height: 100), song = GardenFixture.song("Jazz"), next = GardenFixture.song("Rock")
        let broken = NSError(domain: "Test", code: 1)
        func lit(_ r: Renderer) -> Bool {   // the scene shows, not a black frame
            guard let data = r.snapshot(size: size)?.0.dataProvider?.data else { fail("Nothing was drawn") }
            return (data as Data).filter { $0 > 40 && $0 < 255 }.count > 500
        }
        for (fault, open) in [(.setup(broken), false), (.world, false), (.world, true), (.drawing, true)] as [(Garden.Failure, Bool)] {
            let renderer = try Renderer(samples: SampleBuffer()), garden = renderer.garden
            renderer.show(.aurora, animated: false)
            var reports = 0
            garden.onFailure = { _ in reports += 1 }
            if open { GardenFixture.pose(renderer, song, progress: 0.5) } else { garden.setSong(song) }
            garden.fault = fault
            if open { garden.setSong(next) } else { garden.open() }
            for _ in 0..<90 {
                garden.finishWork()
                require(lit(renderer), "\(fault) should never leave the picture black")
                renderer.advance(by: 1.0 / 60)
            }
            require(reports == 1 && !garden.isOpen && garden.weight == 0 && garden.worldCount == 0, "\(fault) should close the garden once, got \(reports)")
            garden.fault = nil
            garden.open()
            garden.finishWork()
            for _ in 0..<60 { renderer.advance(by: 1.0 / 60) }
            require(garden.weight == 1 && reports == 1, "The garden should open again once the fault is gone")
        }
        let renderer = try Renderer(samples: SampleBuffer())
        renderer.garden.open()
        renderer.garden.finishWork()
        renderer.garden.close()
        renderer.advance(by: 1.0 / 60)
        require(renderer.garden.worldCount == 0 && renderer.garden.weight == 0, "Leaving before it opens should show nothing")
        print("Garden failures passed")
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

        // The same moment with and without sound.
        for r in [active, silent] { GardenFixture.pose(r, song, progress: 0.9) }
        for i in 0..<90 {
            input.write((0..<800).map { Float(sin(Double(i * 800 + $0) * 0.009)) })
            for r in [active, silent] { r.advance(by: 1.0 / 60) }
        }
        require(changed(frame(active), frame(silent)) > 500, "Missing audio response in the garden")

        silent.garden.close()
        for _ in 0..<120 { silent.advance(by: 1.0 / 60) }
        require(changed(frame(silent), scene) < 6000, "Leaving should show the scene again")
        print("Garden pictures passed")
    }
}
