import MetalKit
import simd

private struct Uniforms {
    var view = SIMD4<Float>.zero
    var levels = SIMD4<Float>.zero
    var motion = SIMD4<Float>.zero
    var scenes = SIMD4<Float>.zero
    var ground = SIMD4<Float>.zero
    var drops = SIMD4<Float>.zero
    var currents = SIMD4<Float>.zero
    var accents = (SIMD4<Float>.zero, SIMD4<Float>.zero, SIMD4<Float>.zero)
}

/// Keep the visible mix when a second selection interrupts a crossfade.
private struct SceneFade {
    private static let duration = 0.7
    private(set) var destination = VisualScene.grooves
    private(set) var weights = VisualScene.allCases.map { $0 == .grooves ? Float(1) : 0 }
    private var start: [Float] = []
    private var elapsed = 0.0

    mutating func show(_ next: VisualScene, animated: Bool) {
        if animated && next == destination { return }
        destination = next
        start = weights
        elapsed = 0
        if !animated { advance(by: Self.duration) }
    }

    mutating func advance(by dt: Double) {
        guard !start.isEmpty else { return }
        elapsed += dt
        let t = Float(min(1, elapsed / Self.duration))
        let mix = t * t * (3 - 2 * t)
        for i in weights.indices {
            weights[i] = start[i] * (1 - mix) + (i == destination.rawValue ? mix : 0)
        }
        if t == 1 { start = [] }
    }
}

final class Renderer: NSObject, MTKViewDelegate {
    static let pixelFormat = MTLPixelFormat.bgra8Unorm
    private static let rows = 512
    private static let rowsPerSecond = 60.0

    let device: MTLDevice
    let analyzer = Analyzer()
    var isPlaying = false
    var onFrame: (() -> Void)?
    private var fade = SceneFade()
    var scene: VisualScene { fade.destination }
    /// A separate mode that covers the scenes. They keep their place underneath.
    let garden: Garden

    private let samples: SampleBuffer
    private let queue: MTLCommandQueue
    private let pipeline: MTLRenderPipelineState
    private let history: MTLTexture
    var directing = false {
        didSet { director = Director() }
    }
    var ripples = false {
        didSet { waves.removeAll() }
    }
    // Many small, short waves dropped along the pointer's path read as one smooth trail.
    // The gap and life keep the count under the limit, so none is cut off early.
    private static let waveLimit = 14, waveLife = 0.55, waveGap = 0.042
    private var waves: [(point: CGPoint, start: Double)] = []
    private var aspect = 1.6

    /// `point` runs from 0 to 1 across the window, with y pointing up.
    func ripple(at point: CGPoint) {
        guard ripples else { return }
        let now = CACurrentMediaTime()
        func distance(_ other: CGPoint) -> Double { hypot((point.x - other.x) * aspect, point.y - other.y) }

        waves.removeAll { now - $0.start > Self.waveLife }
        let last = waves.last
        if last == nil || (now - last!.start >= Self.waveGap && distance(last!.point) > 0.012),
           waves.count < Self.waveLimit {
            waves.append((point, now))
        }
    }

    private var director = Director()
    private var energy: Float = 0.5
    private var oldArt: MTLTexture?
    private var artMix: Float = 1
    private var art: MTLTexture
    private var hasArt = false
    private var palette = Palette.standard
    private var paletteGoal = Palette.standard
    var coverMean: SIMD3<Float>? { paletteGoal.coverMean }
    private let composite: MTLRenderPipelineState
    private var targets: [VisualScene: MTLTexture] = [:]
    private var row = 0.0
    private var spin = 0.0
    private var time = 0.0
    private var drops = SIMD4<Float>(repeating: -10)
    private var currents = SIMD4<Float>.zero
    private var lastTick = CACurrentMediaTime()

    init(samples: SampleBuffer) throws {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else {
            throw NSError(domain: "Visualizer", code: 1, userInfo: [NSLocalizedDescriptionKey: "This Mac has no Metal graphics device."])
        }
        self.device = device
        self.queue = queue
        self.samples = samples
        garden = Garden(device: device, output: Self.pixelFormat)

        let library = try device.makeLibrary(source: shaderSource, options: nil)
        let d = MTLRenderPipelineDescriptor()
        d.vertexFunction = library.makeFunction(name: "fullscreen")
        d.fragmentFunction = library.makeFunction(name: "visualizer")
        d.colorAttachments[0].pixelFormat = Self.pixelFormat
        pipeline = try device.makeRenderPipelineState(descriptor: d)

        d.fragmentFunction = library.makeFunction(name: "compositeScene")
        let color = d.colorAttachments[0]!
        color.isBlendingEnabled = true
        color.sourceRGBBlendFactor = .one
        color.destinationRGBBlendFactor = .one
        composite = try device.makeRenderPipelineState(descriptor: d)

        let h = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rg16Float, width: Analyzer.bands, height: Self.rows, mipmapped: false)
        history = device.makeTexture(descriptor: h)!
        let blank = [Float16](repeating: 0, count: Analyzer.bands * Self.rows * 2)
        history.replace(region: MTLRegionMake2D(0, 0, Analyzer.bands, Self.rows), mipmapLevel: 0,
                        withBytes: blank, bytesPerRow: Analyzer.bands * 4)
        art = device.makeTexture(descriptor: .texture2DDescriptor(pixelFormat: .rgba8Unorm, width: 1, height: 1, mipmapped: false))!
        super.init()
    }

    func show(_ next: VisualScene, animated: Bool = true) {
        fade.show(next, animated: animated)
    }

    func trackChanged() { director = Director() }

    /// For pictures: skip the blend into a new cover's colours.
    func settlePalette() { palette = paletteGoal }

    func setArtwork(_ image: CGImage?) {
        oldArt = hasArt ? art : nil
        artMix = 0
        guard let image, let texture = makeArtTexture(image) else {
            hasArt = false
            paletteGoal = .standard
            return
        }
        art = texture
        hasArt = true
        paletteGoal = Palette(artwork: image)
    }

    private func makeArtTexture(_ image: CGImage) -> MTLTexture? {
        let n = 512
        var bytes = [UInt8](repeating: 0, count: n * n * 4)
        let drawn = bytes.withUnsafeMutableBytes { raw -> Bool in
            guard let ctx = CGContext(data: raw.baseAddress, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
            ctx.interpolationQuality = .high
            // Fill the square, cropping covers that are not square.
            let w = Double(image.width), h = Double(image.height), k = Double(n) / min(w, h)
            ctx.draw(image, in: CGRect(x: (Double(n) - w * k) / 2, y: (Double(n) - h * k) / 2, width: w * k, height: h * k))
            return true
        }
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: n, height: n, mipmapped: true)
        guard drawn, let texture = device.makeTexture(descriptor: d), let commands = queue.makeCommandBuffer(),
              let blit = commands.makeBlitCommandEncoder() else { return nil }
        texture.replace(region: MTLRegionMake2D(0, 0, n, n), mipmapLevel: 0, withBytes: bytes, bytesPerRow: n * 4)
        blit.generateMipmaps(for: texture)
        blit.endEncoding()
        commands.commit()
        return texture
    }

    func advance(by dt: Double) {
        time += dt
        analyzer.update(from: samples, dt: Float(dt))
        // A kick leaves a short-lived mark. Smooth the currents separately so
        // transient notes don't yank the whole sheet of ink around.
        if analyzer.beat == 1 { drops = [Float(time), drops.x, drops.y, drops.z] }
        let bands = SIMD4(analyzer.treble, analyzer.mid, analyzer.bass, analyzer.beat)
        currents += (bands - currents) * Float(1 - exp(-dt * 2.4))
        if directing && isPlaying && !garden.isOpen {
            let activity = analyzer.bass * 0.4 + analyzer.mid * 0.4 + analyzer.treble * 0.2
            if let next = director.update(scene: scene, dt: dt, loudnessDB: analyzer.loudnessDB,
                                          activity: activity, beat: analyzer.beat) {
                show(next)
            }
        }
        energy += ((directing ? director.intensity : 0.5) - energy) * Float(1 - exp(-dt * 3))
        artMix = min(1, artMix + Float(dt / 1.2))
        if artMix == 1 { oldArt = nil }
        if isPlaying { spin += dt * 2 * .pi * (100.0 / 3) / 60 }   // 33 1/3 rpm
        fade.advance(by: dt)
        palette.approach(paletteGoal, amount: 1 - exp(-Float(dt) * 2.5))
        garden.advance(by: dt, playing: isPlaying, analyzer: analyzer)

        let before = Int(row)
        row += dt * Self.rowsPerSecond
        let line = zip(analyzer.spectrum, analyzer.softSpectrum).flatMap { [Float16($0), Float16($1)] }
        for r in stride(from: before + 1, through: Int(row), by: 1) {
            history.replace(region: MTLRegionMake2D(0, r % Self.rows, Analyzer.bands, 1), mipmapLevel: 0,
                            withBytes: line, bytesPerRow: Analyzer.bands * 4)
        }
        // Wrap where every pattern repeats, so Float precision holds during long sessions.
        if row >= 196_608 { row -= 196_608 }
    }

    private func encodeScene(_ scene: VisualScene, pass: MTLRenderPassDescriptor, size: CGSize, into commands: MTLCommandBuffer) -> Bool {
        var u = Uniforms()
        u.view = [Float(size.width), Float(size.height), Float(time), hasArt ? 1 : 0]
        u.levels = [analyzer.bass, analyzer.mid, analyzer.treble, analyzer.beat]
        u.motion = [Float(row), Float(spin.truncatingRemainder(dividingBy: 2 * .pi)), 0, Float.random(in: 0..<100)]
        u.scenes = [Float(scene.rawValue), 0, artMix, oldArt == nil ? 0 : 1]
        u.ground = SIMD4(palette.ground, energy)
        u.drops = drops
        u.currents = currents
        let now = CACurrentMediaTime()
        waves.removeAll { now - $0.start > Self.waveLife }
        var wavePoints = [SIMD4<Float>](repeating: .zero, count: Self.waveLimit)
        for (i, w) in waves.enumerated() {
            wavePoints[i] = [Float(w.point.x), Float(w.point.y), Float((now - w.start) / Self.waveLife), 1]
        }
        u.accents = (SIMD4(palette.accents[0], 1), SIMD4(palette.accents[1], 1), SIMD4(palette.accents[2], 1))
        guard let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { return false }
        encoder.setRenderPipelineState(pipeline)
        encoder.setFragmentBytes(&u, length: MemoryLayout<Uniforms>.stride, index: 0)
        encoder.setFragmentBytes(wavePoints, length: MemoryLayout<SIMD4<Float>>.stride * wavePoints.count, index: 1)
        encoder.setFragmentTexture(history, index: 0)
        encoder.setFragmentTexture(art, index: 1)
        encoder.setFragmentTexture(oldArt ?? art, index: 2)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        return true
    }

    // Keep each scene at its own resolution through the entire fade. Only
    // the final composite is tied to the window's drawable.
    private func encode(_ pass: MTLRenderPassDescriptor, size: CGSize, into commands: MTLCommandBuffer) -> Bool {
        // Skip contributions that round to zero in the 8-bit output.
        // The garden goes first. If it cannot be drawn, this frame shows the scenes instead.
        let planted = garden.weight > 0 && garden.encode(into: commands, size: size, palette: palette)
        if garden.weight > 0 && !planted { garden.drawingFailed() }
        let covered = planted ? garden.weight : 0
        let active = VisualScene.allCases.filter { fade.weights[$0.rawValue] * (1 - covered) >= 0.5 / 255 }
        for layer in targets.keys where !active.contains(layer) { targets[layer] = nil }
        if covered == 0, let only = active.first, active.count == 1, only.drawableSize(for: size) == size {
            targets.removeAll()
            return encodeScene(only, pass: pass, size: size, into: commands)
        }
        for layer in active {
            let resolution = layer.drawableSize(for: size)
            let w = Int(resolution.width), h = Int(resolution.height)
            if targets[layer]?.width != w || targets[layer]?.height != h {
                let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: Self.pixelFormat,
                                                                 width: w, height: h, mipmapped: false)
                d.storageMode = .private
                d.usage = [.renderTarget, .shaderRead]
                targets[layer] = device.makeTexture(descriptor: d)
            }
            guard let target = targets[layer] else { return false }
            let offscreen = MTLRenderPassDescriptor()
            offscreen.colorAttachments[0].texture = target
            offscreen.colorAttachments[0].loadAction = .dontCare
            offscreen.colorAttachments[0].storeAction = .store
            guard encodeScene(layer, pass: offscreen, size: resolution, into: commands) else { return false }
        }
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColorMake(0, 0, 0, 1)
        guard let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { return false }
        encoder.setRenderPipelineState(composite)
        for layer in active {
            var params = SIMD4<Float>(Float(size.width), Float(size.height), fade.weights[layer.rawValue] * (1 - covered), 0)
            encoder.setFragmentBytes(&params, length: MemoryLayout.size(ofValue: params), index: 0)
            encoder.setFragmentTexture(targets[layer], index: 0)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        }
        if planted { garden.composite(with: encoder, size: size) }
        encoder.endEncoding()
        return true
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

    func draw(in view: MTKView) {
        let now = CACurrentMediaTime()
        advance(by: min(now - lastTick, 0.1))
        lastTick = now
        onFrame?()
        let bounds = view.convertToBacking(view.bounds).size
        if bounds.height > 0 { aspect = bounds.width / bounds.height }
        let size = VisualScene.presentationSize(for: bounds)
        if view.drawableSize != size { view.drawableSize = size }
        guard let pass = view.currentRenderPassDescriptor, let drawable = view.currentDrawable,
              let commands = queue.makeCommandBuffer() else { return }
        let actual = CGSize(width: drawable.texture.width, height: drawable.texture.height)
        guard encode(pass, size: actual, into: commands) else { return }
        if garden.weight > 0 {   // the graphics chip can also give up later, for example out of memory
            commands.addCompletedHandler { [garden] in if $0.status == .error { garden.drawingFailed() } }
        }
        commands.present(drawable)
        commands.commit()
    }

    /// Renders the current moment off screen. Returns the image and GPU time in seconds.
    func snapshot(size: CGSize) -> (CGImage, Double)? {
        let width = Int(size.width), height = Int(size.height)
        let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: Self.pixelFormat, width: width, height: height, mipmapped: false)
        d.usage = .renderTarget
        d.storageMode = .shared
        guard let target = device.makeTexture(descriptor: d), let commands = queue.makeCommandBuffer() else { return nil }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        guard encode(pass, size: CGSize(width: width, height: height), into: commands) else { return nil }
        commands.commit()
        commands.waitUntilCompleted()
        guard commands.status == .completed else { return nil }
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        target.getBytes(&bytes, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        guard let provider = CGDataProvider(data: Data(bytes) as CFData),
              let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue),
                                  provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent) else { return nil }
        return (image, commands.gpuEndTime - commands.gpuStartTime)
    }
}
