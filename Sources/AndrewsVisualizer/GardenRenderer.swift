import Metal
import os
import QuartzCore
import simd

/// Layout matches `Uniforms` in GardenShaders.swift.
private struct GardenUniforms {
    var camera = matrix_identity_float4x4
    var light = matrix_identity_float4x4
    var sun = SIMD4<Float>.zero
    var sunColor = SIMD4<Float>.zero
    var skyTop = SIMD4<Float>.zero
    var skyLow = SIMD4<Float>.zero
    var ambient = SIMD4<Float>.zero
    var wind = SIMD4<Float>.zero
    var air = SIMD4<Float>.zero
    var right = SIMD4<Float>.zero
    var up = SIMD4<Float>.zero
    var style = SIMD4<Float>.zero
    var moss = SIMD4<Float>.zero
    var accents = (SIMD4<Float>.zero, SIMD4<Float>.zero, SIMD4<Float>.zero)
    var bursts = (SIMD4<Float>.zero, SIMD4<Float>.zero, SIMD4<Float>.zero, SIMD4<Float>.zero)
}

/// Sky, sun and accents for one moment: the neighbourhood's mood, the album's colours and the time of day.
struct GardenLight: Equatable {
    var accents: [Vec3]
    var skyTop: Vec3
    var skyLow: Vec3
    var sun: Vec3          // direction toward it
    var sunColor: Vec3
    var ambient: Vec3
    var dusk: Float

    /// The song runs from early morning to golden hour.
    init(mood: Mood, palette: Palette, progress: Float) {
        func smooth(_ a: Float, _ b: Float, _ x: Float) -> Float { let t = min(max((x - a) / (b - a), 0), 1); return t * t * (3 - 2 * t) }
        func mix(_ a: Vec3, _ b: Vec3, _ t: Float) -> Vec3 { a + (b - a) * t }
        accents = zip(palette.accents, Palette.standard.accents).map { Self.legible($0, or: $1) }
        let dawn = 1 - smooth(0, 0.32, progress), dusk = smooth(0.7, 1, progress), day = 1 - 0.28 * dawn - 0.2 * dusk
        self.dusk = dusk
        let tint = 0.3 - 0.08 * mood.night
        func bright(_ c: Vec3, _ top: Float) -> Vec3 { c * (top / max(c.max(), 0.05)) }
        var top = mix(mood.skyTop, bright(accents[2], mood.skyTop.max()), tint)
        var low = mix(mood.skyLow, bright(mix(accents[0], .one, 0.35), mood.skyLow.max()), tint)
        low = mix(low, low * Vec3(1.0, 0.86, 0.88), dawn * 0.7)
        low = mix(low, low * Vec3(1.02, 0.78, 0.6), dusk * 0.75)
        top = mix(top, top * Vec3(0.78, 0.7, 0.84), max(dawn * 0.4, dusk * 0.75))
        skyTop = top
        skyLow = low
        let around = -0.75 + 1.25 * progress, height = 0.58 + 0.42 * sin(min(progress * 1.1, 1) * .pi) - 0.08 * dusk
        sun = simd_normalize([sin(around) * cos(height), sin(height), cos(around) * cos(height)])
        let warm = mix(mood.sun, mood.sun * Vec3(1.05, 0.76, 0.5), max(dusk, dawn * 0.5))
        sunColor = warm * day * (1.12 - 0.5 * mood.night)
        ambient = mix(mix(top, low, 0.4), .one, 0.35) * (0.68 + 0.12 * mood.night) * (1 - 0.1 * dusk)
    }

    /// Black, white and grey covers borrow some of the standard colours, so walls and flowers still read.
    static func legible(_ c: Vec3, or fallback: Vec3) -> Vec3 {
        let chroma = c.max() - c.min()
        var out = c + (fallback - c) * (0.6 * max(0, 1 - chroma / 0.2))
        let top = max(out.max(), 0.02)
        out *= min(max(top, 0.45), 0.94) / top
        // Pure screen colours would look pasted on.
        let gray = Vec3(repeating: out.sum() / 3)
        out = gray + (out - gray) * min(1, 0.66 / max(out.max() - out.min(), 0.01))
        return simd_clamp(out, .zero, .one)
    }
}

/// Garden Mode: which world is shown, how grown it is, and drawing it.
/// Everything except world generation and shader compilation happens on the main thread.
final class Garden {
    private static let maxPixels = 2.6e6, shadowSize = 2048, samples = 4, motes = 180 + 4 * 14
    private static let fadeTime = 0.8

    /// A world in GPU memory. Never changes, apart from how much of it has grown.
    private final class Stage {
        let world: GardenWorld
        let vertices, indices, plants: MTLBuffer
        let glows: MTLBuffer?
        let shade: MTLTexture
        let births: [[Float]]
        var progress: Float = 0

        init?(_ world: GardenWorld, device: MTLDevice) {
            guard let v = device.makeBuffer(bytes: world.vertices, length: world.vertices.count * MemoryLayout<GardenVertex>.stride),
                  let i = device.makeBuffer(bytes: world.indices, length: world.indices.count * 4),
                  let p = device.makeBuffer(bytes: world.plants, length: world.plants.count * MemoryLayout<PlantPart>.stride) else { return nil }
            let n = GardenWorld.shadeSize
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r16Float, width: n, height: n, mipmapped: false)
            guard let texture = device.makeTexture(descriptor: d) else { return nil }
            texture.replace(region: MTLRegionMake2D(0, 0, n, n), mipmapLevel: 0, withBytes: world.shade, bytesPerRow: n * 2)
            let lights = world.glows.flatMap { [SIMD4($0.place, $0.size), $0.paint.packed] }
            glows = lights.isEmpty ? nil : device.makeBuffer(bytes: lights, length: lights.count * 16)
            births = world.groups.map { world.plants[$0.range].map(\.firstSeen) }
            (self.world, vertices, indices, plants, shade) = (world, v, i, p, texture)
        }
    }

    /// Compiled once, the first time the mode opens.
    private struct Tools {
        let built, plant, sky, mote, glow, finish, builtShadow, plantShadow: MTLRenderPipelineState
        let write, read: MTLDepthStencilState
        let shapes: [(buffer: MTLBuffer, count: Int)]
        let shadow: MTLTexture

        init(device: MTLDevice, output: MTLPixelFormat) throws {
            let library = try device.makeLibrary(source: gardenShaderSource, options: nil)
            func pipeline(_ vertex: String, _ fragment: String?, blend: MTLBlendFactor? = nil, final: Bool = false) throws -> MTLRenderPipelineState {
                let d = MTLRenderPipelineDescriptor()
                d.vertexFunction = library.makeFunction(name: vertex)
                if let fragment {
                    d.fragmentFunction = library.makeFunction(name: fragment)
                    d.colorAttachments[0].pixelFormat = output
                    if !final { d.rasterSampleCount = Garden.samples }
                }
                if !final { d.depthAttachmentPixelFormat = .depth32Float }
                if let blend {
                    let c = d.colorAttachments[0]!
                    c.isBlendingEnabled = true
                    c.sourceRGBBlendFactor = .one
                    c.destinationRGBBlendFactor = blend
                }
                return try device.makeRenderPipelineState(descriptor: d)
            }
            built = try pipeline("builtVertex", "builtFragment")
            plant = try pipeline("plantVertex", "plantFragment")
            sky = try pipeline("skyVertex", "skyFragment")
            mote = try pipeline("moteVertex", "moteFragment", blend: .oneMinusSourceAlpha)
            glow = try pipeline("glowVertex", "moteFragment", blend: .oneMinusSourceAlpha)
            finish = try pipeline("skyVertex", "gardenComposite", blend: .one, final: true)
            builtShadow = try pipeline("builtShadow", nil)
            plantShadow = try pipeline("plantShadow", nil)

            let depth = MTLDepthStencilDescriptor()
            depth.depthCompareFunction = .lessEqual
            depth.isDepthWriteEnabled = true
            let write = device.makeDepthStencilState(descriptor: depth)
            depth.isDepthWriteEnabled = false
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .depth32Float, width: Garden.shadowSize, height: Garden.shadowSize, mipmapped: false)
            d.storageMode = .private
            d.usage = [.renderTarget, .shaderRead]
            shapes = PlantShape.allCases.compactMap { shape in
                let v = PlantShapes.make(shape)
                return device.makeBuffer(bytes: v, length: v.count * MemoryLayout<PlantVertex>.stride).map { ($0, v.count) }
            }
            guard let write, let read = device.makeDepthStencilState(descriptor: depth), let shadow = device.makeTexture(descriptor: d),
                  shapes.count == PlantShape.allCases.count else {
                throw NSError(domain: "Visualizer", code: 2, userInfo: [NSLocalizedDescriptionKey: "Not enough graphics memory for the garden."])
            }
            (self.write, self.read, self.shadow) = (write, read, shadow)
        }
    }

    /// Shared with the background queue. A result only counts if its number is still the latest.
    private struct Mailbox {
        var latest = 0
        var stage: Stage?
        var tools: Tools?
        var failure: Failure?
    }

    enum Failure: Error { case setup(Error), world, drawing }
    /// For checks: pretend that one step fails.
    var fault: Failure?

    private let device: MTLDevice
    private let output: MTLPixelFormat
    private let workshop = DispatchQueue(label: "visualizer.garden", qos: .userInitiated)
    private let mailbox = OSAllocatedUnfairLock(uncheckedState: Mailbox())
    private var tools: Tools?
    private var current: Stage?
    private var incoming: Stage?
    private var targets: (color: MTLTexture, samples: MTLTexture, depth: MTLTexture)?

    private(set) var isOpen = false
    /// Called after the garden has closed itself because something could not be made or drawn.
    var onFailure: ((Error) -> Void)?
    private var opacity = 0.0
    private var mist = 0.0
    /// Close the mist and reopen on the same world, when a song starts over.
    private var renewing = false
    private var mistColors = (top: Vec3(0.5, 0.6, 0.7), low: Vec3(0.9, 0.85, 0.8))
    private var time = 0.0

    private var song = Track()
    private(set) var identity = GardenIdentity(Track())
    // The cover helps choose the place, so a new song waits briefly for it. Once the garden has
    // shown a place, a later cover only changes the colours.
    static let coverPatience = 3.0
    /// Places from earlier listens. Nil in the checks and the demo.
    var memory: GardenMemory?
    private var cover: SIMD3<Float>?
    private var selection: GardenSetting?
    private var coverWait = 0.0      // seconds left
    private var coverFixed = false
    private var undecided = false    // the current song has no place yet
    private var waiting: (song: Track, timing: PlaybackTiming)?   // arrived before its song did
    private(set) var clock = GrowthClock()
    private(set) var motion = GardenMotion()
    private var sway = GardenSway()
    private(set) var camera = GardenCamera()
    private var bursts = [SIMD4<Float>](repeating: [0, 0, 0, -1], count: 4)

    init(device: MTLDevice, output: MTLPixelFormat) {
        (self.device, self.output) = (device, output)
    }

    // MARK: State

    /// How much of the picture the garden covers, 0...1.
    var weight: Float { let t = Float(opacity); return t * t * (3 - 2 * t) }
    /// The identity and growth of the world on screen, if there is one.
    var shown: (identity: GardenIdentity, progress: Float)? { current.map { ($0.world.identity, $0.progress) } }
    /// Worlds held in memory. At most the outgoing and the incoming one.
    var worldCount: Int { (current == nil ? 0 : 1) + (incoming == nil ? 0 : 1) }
    var mistiness: Double { mist }

    func open() {
        guard !isOpen else { return }
        isOpen = true
        guard coverWait <= 0 else { return }
        coverFixed = true
        if !song.isBlank { memory?.remember(identity.setting, for: Self.memoryKey(song)) }
        prepare()
    }
    func close() {
        isOpen = false
        if opacity == 0 { release() }
    }

    /// Called for a new song and for corrections to the current one. `coverPending` means
    /// that a cover may still arrive, and `genrePending` that a genre is being looked up.
    func setSong(_ next: Track, at now: Double = CACurrentMediaTime(),
                 cover: SIMD3<Float>? = nil, coverPending: Bool = false, genrePending: Bool = false, selection: GardenSetting? = nil) {
        let same = next.isSameSong(as: song), before = Self.memoryKey(song)
        song = next.filled(from: song)
        if !same {
            clock.reset(at: now)
            sway.forgetTempo()
            renewing = true
            (self.cover, self.selection, coverFixed) = (nil, nil, false)
            coverWait = coverPending || genrePending ? Self.coverPatience : 0
        } else if genrePending && !coverFixed && coverWait <= 0 {
            coverWait = Self.coverPatience   // the garden is about to open on this song
        }
        if let cover, !coverFixed { self.cover = cover }
        // A remembered place needs no cover. Look again only if a late detail changed which track this is.
        let track = Self.memoryKey(song)
        if let selection {
            self.selection = selection
        } else if !same || track != before {
            // A cache miss for a newly identified recording must clear the earlier choice too.
            self.selection = memory?.place(for: track)
        }
        if !genrePending, cover != nil || self.selection != nil || !coverPending { coverWait = 0 }
        if let w = waiting, w.song.isSameSong(as: next) {
            clock.observe(w.timing)
            waiting = nil
        }
        if coverWait > 0 {   // drop any request for the song before
            undecided = true
            incoming = nil
            mailbox.withLockUnchecked { $0.latest += 1; $0.stage = nil }
            return
        }
        choosePlace()
    }

    /// Where a song's place is remembered. A Spotify song gets a new one once its genre is known,
    /// so a place picked without the genre does not stick.
    private static func memoryKey(_ song: Track) -> UInt64 {
        let track = GardenIdentity(song).track
        return song.player == .spotify && !song.genre.isEmpty ? stableHash(GardenIdentity.normalize(song.genre), from: track) : track
    }

    private func choosePlace() {
        // The world always follows from the fullest details known. If some arrive late it is
        // rebuilt with the same growth, so a replay that has them from the start looks the same.
        // `filled` only ever adds details, so a thinner reading cannot undo this.
        let complete = GardenIdentity(song, cover: cover, selection: selection)
        if isOpen {
            coverFixed = true
            if !song.isBlank { memory?.remember(complete.setting, for: Self.memoryKey(song)) }
        }
        guard complete != identity || undecided else { return }
        (identity, undecided) = (complete, false)
        if isOpen { prepare() }
    }

    /// A reading for a song that has not been announced yet waits for it.
    func observe(_ timing: PlaybackTiming, of track: Track) {
        guard track.isSameSong(as: song) else { return waiting = (track, timing) }
        if clock.observe(timing) { renewing = true }
    }

    func drag(dx: Double, dy: Double) { camera.drag(dx: dx, dy: dy) }
    func scroll(_ amount: Double) { camera.scroll(amount) }

    /// Builds the wanted world in the background, replacing any request still under way.
    private func prepare() {
        let wanted = identity
        if incoming?.world.identity != wanted { incoming = nil }
        let number = mailbox.withLockUnchecked { box -> Int in
            box.latest += 1
            box.stage = nil
            box.failure = nil
            return box.latest
        }
        guard current?.world.identity != wanted, incoming == nil else { return }
        let needsTools = tools == nil
        workshop.async { [device, output, mailbox, fault] in
            func superseded() -> Bool { mailbox.withLockUnchecked { $0.latest != number } }
            if needsTools, mailbox.withLockUnchecked({ $0.tools == nil }) {
                do {
                    if case .setup(let error)? = fault { throw error }
                    let made = try Tools(device: device, output: output)
                    mailbox.withLockUnchecked { $0.tools = made }
                } catch {
                    mailbox.withLockUnchecked { $0.failure = .setup(error) }
                    return
                }
            }
            guard !superseded() else { return }
            var stage = Stage(GardenWorld(wanted), device: device)
            if case .world? = fault { stage = nil }
            mailbox.withLockUnchecked {
                guard $0.latest == number else { return }
                $0.stage = stage
                if stage == nil { $0.failure = .world }
            }
        }
    }

    private func collect() {
        let (stage, made, failure) = mailbox.withLockUnchecked { box -> (Stage?, Tools?, Failure?) in
            defer { box.stage = nil; box.failure = nil }
            return (box.stage, box.tools, box.failure)
        }
        if let made { tools = made }
        if let stage, stage.world.identity == identity { incoming = stage }
        if let failure {
            // The world on screen can still fade out, unless drawing is what failed.
            if case .drawing = failure { opacity = 0 }
            close()
            onFailure?(failure)
        }
    }

    /// The scenes take over at once, and the garden closes on the next frame. Safe from any thread.
    func drawingFailed() { mailbox.withLockUnchecked { $0.failure = .drawing } }

    func advance(by dt: Double, at now: Double = CACurrentMediaTime(), playing: Bool, analyzer: Analyzer) {
        clock.setPlaying(playing, at: now)
        if coverWait > 0 {
            coverWait -= dt
            if coverWait <= 0 { choosePlace() }
        }
        guard isOpen || opacity > 0 else { return }
        time += dt
        collect()
        guard isOpen || opacity > 0 else { return }
        motion.advance(by: dt, bass: analyzer.bass, mid: analyzer.mid, treble: analyzer.treble, beat: analyzer.beat)
        sway.advance(by: dt, bpm: song.bpm, position: clock.position(at: now), playing: playing, kick: analyzer.beat == 1, snare: analyzer.snare)
        camera.advance(by: dt)

        let goal = Float(clock.progress(at: now))
        if let stage = current, renewing || stage.world.identity != identity {
            // The old world keeps its last look while the mist closes over it.
            mist = min(1, mist + dt / 1.1)
            if mist == 1, !undecided, let next = stage.world.identity == identity ? stage : incoming {
                next.progress = goal
                (current, incoming) = (next, nil)
                renewing = false
                bursts = bursts.map { _ in [0, 0, 0, -1] }
            }
        } else if let stage = current {
            incoming = nil
            mist = max(0, mist - dt / 1.6)
            stage.progress += (goal - stage.progress) * Float(1 - exp(-dt * 4))
        } else if let next = incoming, tools != nil {
            next.progress = goal
            (current, incoming, mist, renewing) = (next, nil, 0, false)
        }

        // Nothing appears until the world is ready, so the previous scene stays up until then.
        if isOpen, current != nil { opacity = min(1, opacity + dt / Self.fadeTime) }
        if !isOpen { opacity = max(0, opacity - dt / Self.fadeTime) }
        if !isOpen, opacity == 0 { release() }

        for i in bursts.indices where bursts[i].w >= 0 {
            bursts[i].w += Float(dt)
            if bursts[i].w > 1.7 { bursts[i].w = -1 }
        }
        if analyzer.beat == 1, playing, mist == 0, let stage = current { burst(in: stage) }
    }

    private func burst(in stage: Stage) {
        let blooms = stage.world.blooms
        let open = Self.count(blooms.count) { blooms[$0].w <= stage.progress }
        guard open > 0, let slot = bursts.firstIndex(where: { $0.w < 0 }) else { return }
        let b = blooms[Int.random(in: 0..<open)]
        bursts[slot] = [b.x, b.y, b.z, 0]
    }

    /// Keeps the compiled shaders, which are small, and lets the worlds go.
    private func release() {
        (current, incoming, targets) = (nil, nil, nil)
        (mist, renewing) = (0, false)
        mailbox.withLockUnchecked { $0.latest += 1; $0.stage = nil; $0.failure = nil }
    }

    /// For checks and pictures: finish any pending work and skip fades and easing.
    func settle(at now: Double = CACurrentMediaTime(), yaw: Double? = nil) {
        workshop.sync {}
        collect()
        if let next = incoming { (current, incoming) = (next, nil) }
        renewing = false
        (mist, opacity) = (0, isOpen && current != nil ? 1 : 0)
        current?.progress = Float(clock.progress(at: now))
        if let yaw { camera = GardenCamera(yaw: yaw) }
    }
    /// For checks: wait for the background work without collecting it.
    func finishWork() { workshop.sync {} }

    // MARK: Drawing

    /// How many leading items satisfy `condition`, given that they come first.
    private static func count(_ n: Int, _ condition: (Int) -> Bool) -> Int {
        var low = 0, high = n
        while low < high {
            let mid = (low + high) / 2
            if condition(mid) { low = mid + 1 } else { high = mid }
        }
        return low
    }

    /// An orthographic view along `toward`, covering `extent` either side of `center`.
    private static func view(toward e: Vec3, right r: Vec3, up u: Vec3, center: Vec3, extent: SIMD2<Float>, depth: Float) -> simd_float4x4 {
        let x = r / extent.x, y = u / extent.y, z = -e / (2 * depth)
        return simd_float4x4(rows: [SIMD4(x, -simd_dot(x, center)), SIMD4(y, -simd_dot(y, center)),
                                    SIMD4(z, 0.5 - simd_dot(z, center)), [0, 0, 0, 1]])
    }

    private func uniforms(_ stage: Stage, light: GardenLight, width: Float, height: Float) -> GardenUniforms {
        var u = GardenUniforms()
        let yaw = Float(camera.yaw), pitch = Float(camera.pitch)
        let toward = Vec3(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch)), right = Vec3(cos(yaw), 0, -sin(yaw)), up = simd_cross(toward, right)
        // Narrow windows see the same width of island as wide ones.
        let easedMist = Float(mist * mist * (3 - 2 * mist))
        let tall = 8.9 / Float(camera.zoom) * max(1, 1.28 * height / width) * (1 + 0.22 * easedMist)
        u.camera = Self.view(toward: toward, right: right, up: up, center: [0, 1.75, 0], extent: [tall * width / height, tall], depth: 30)
        let side = simd_normalize(simd_cross([0, 1, 0], light.sun))
        u.light = Self.view(toward: light.sun, right: side, up: simd_cross(light.sun, side), center: [0, 1.5, 0], extent: [11, 11], depth: 20)
        let mood = stage.world.mood
        u.sun = SIMD4(light.sun, stage.progress)
        u.sunColor = SIMD4(light.sunColor, mood.night)
        u.skyTop = SIMD4(light.skyTop, light.dusk)
        u.skyLow = SIMD4(light.skyLow, Float(motion.cloudPhase))
        u.ambient = SIMD4(light.ambient, motion.beat)
        u.wind = [Float(motion.windPhase), motion.energy, motion.bass, motion.mid]
        u.air = [motion.treble, Float(time.truncatingRemainder(dividingBy: 3600)), sway.phase, 0]
        u.right = SIMD4(right, width)
        u.up = SIMD4(up, height)
        let identity = stage.world.identity
        u.style.x = identity.growth == .reclaimed ? 1 : 0
        u.style.y = [.penthouse, .lounge].contains(identity.setting) ? 1 : 0
        u.moss = SIMD4(stage.world.flora.moss, stage.world.flora.glow)
        u.accents = (SIMD4(light.accents[0], 1), SIMD4(light.accents[1], 1), SIMD4(light.accents[2], 1))
        u.bursts = (bursts[0], bursts[1], bursts[2], bursts[3])
        return u
    }

    private func makeTargets(_ width: Int, _ height: Int) -> Bool {
        if let t = targets, t.color.width == width, t.color.height == height { return true }
        func texture(_ format: MTLPixelFormat, samples: Int, usage: MTLTextureUsage) -> MTLTexture? {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: width, height: height, mipmapped: false)
            d.usage = usage
            d.storageMode = .private
            if samples > 1 {
                d.textureType = .type2DMultisample
                d.sampleCount = samples
                if device.supportsFamily(.apple1) { d.storageMode = .memoryless }
            }
            return device.makeTexture(descriptor: d)
        }
        guard let color = texture(output, samples: 1, usage: [.renderTarget, .shaderRead]),
              let samples = texture(output, samples: Self.samples, usage: .renderTarget),
              let depth = texture(.depth32Float, samples: Self.samples, usage: .renderTarget) else { return false }
        targets = (color, samples, depth)
        return true
    }

    /// Draws the world off screen. `composite` then puts it in the final picture.
    func encode(into commands: MTLCommandBuffer, size: CGSize, palette: Palette) -> Bool {
        if case .drawing? = fault { return false }
        let k = min(1, (Self.maxPixels / max(size.width * size.height, 1)).squareRoot())
        let width = max(1, Int(size.width * k)), height = max(1, Int(size.height * k))
        guard let stage = current, let tools, makeTargets(width, height), let targets else { return false }
        let light = GardenLight(mood: stage.world.mood, palette: palette, progress: stage.progress)
        // The mist keeps its colour as the world behind it changes.
        let ease: Float = mist > 0 ? 0.035 : 1
        mistColors.top += (light.skyTop - mistColors.top) * ease
        mistColors.low += (light.skyLow - mistColors.low) * ease
        var u = uniforms(stage, light: light, width: Float(width), height: Float(height))

        func draw(_ encoder: MTLRenderCommandEncoder, built: MTLRenderPipelineState, plant: MTLRenderPipelineState) {
            encoder.setDepthStencilState(tools.write)
            encoder.setVertexBytes(&u, length: MemoryLayout<GardenUniforms>.stride, index: 1)
            encoder.setRenderPipelineState(built)
            encoder.setVertexBuffer(stage.vertices, offset: 0, index: 0)
            encoder.drawIndexedPrimitives(type: .triangle, indexCount: stage.world.indices.count, indexType: .uint32, indexBuffer: stage.indices, indexBufferOffset: 0)
            encoder.setRenderPipelineState(plant)
            encoder.setVertexBuffer(stage.plants, offset: 0, index: 2)
            for (i, group) in stage.world.groups.enumerated() {
                // Sorted by birth, so only what has sprouted is drawn.
                let births = stage.births[i], sprouted = Self.count(births.count) { births[$0] < stage.progress }
                guard sprouted > 0 else { continue }
                var kind = Int32(group.shape == .stem ? 1 : group.shape == .clump ? 2 : 0)
                encoder.setVertexBytes(&kind, length: 4, index: 3)
                encoder.setVertexBuffer(tools.shapes[i].buffer, offset: 0, index: 0)
                encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: tools.shapes[i].count, instanceCount: sprouted, baseInstance: group.range.lowerBound)
            }
        }

        let shadowPass = MTLRenderPassDescriptor()
        shadowPass.depthAttachment.texture = tools.shadow
        shadowPass.depthAttachment.loadAction = .clear
        shadowPass.depthAttachment.storeAction = .store
        shadowPass.depthAttachment.clearDepth = 1
        guard let shadows = commands.makeRenderCommandEncoder(descriptor: shadowPass) else { return false }
        shadows.setDepthBias(2, slopeScale: 2, clamp: 0.01)
        draw(shadows, built: tools.builtShadow, plant: tools.plantShadow)
        shadows.endEncoding()

        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = targets.samples
        pass.colorAttachments[0].resolveTexture = targets.color
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .multisampleResolve
        pass.depthAttachment.texture = targets.depth
        pass.depthAttachment.loadAction = .clear
        pass.depthAttachment.storeAction = .dontCare
        pass.depthAttachment.clearDepth = 1
        guard let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { return false }
        encoder.setFragmentBytes(&u, length: MemoryLayout<GardenUniforms>.stride, index: 1)
        encoder.setFragmentTexture(tools.shadow, index: 0)
        encoder.setFragmentTexture(stage.shade, index: 1)
        draw(encoder, built: tools.built, plant: tools.plant)
        // The sky goes last, only where nothing covers it.
        encoder.setDepthStencilState(tools.read)
        encoder.setRenderPipelineState(tools.sky)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        if let glows = stage.glows {
            encoder.setRenderPipelineState(tools.glow)
            encoder.setVertexBuffer(glows, offset: 0, index: 0)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: stage.world.glows.count)
        }
        encoder.setRenderPipelineState(tools.mote)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: Self.motes)
        encoder.endEncoding()
        return true
    }

    func composite(with encoder: MTLRenderCommandEncoder, size: CGSize) {
        guard let tools, let targets else { return }
        var f = [SIMD4<Float>(Float(size.width), Float(size.height), weight, Float.random(in: 0..<100)),
                 [Float(mist), Float(time.truncatingRemainder(dividingBy: 3600)), 0, 0],
                 SIMD4(mistColors.top, 0), SIMD4(mistColors.low, 0)]
        encoder.setRenderPipelineState(tools.finish)
        encoder.setFragmentBytes(&f, length: 64, index: 0)
        encoder.setFragmentTexture(targets.color, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
    }
}
