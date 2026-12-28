import AppKit

@main
struct VisualizerChecks {
    static func main() throws {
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
        precondition(scene == .grooves)
        play(390, -40, 0.05)
        precondition(scene == .aurora)
        play(600, -20, 0.85)
        precondition(scene == .aurora)
        play(480, -20, 0.85)
        precondition(scene == .aurora)
        play(1, -20, 0.85, beat: 1)
        precondition(scene == .melt)
        play(2700, -20, 0.85)
        precondition(scene != .melt)
        director = Director()
        scene = .grooves
        play(420, -25, 0.60)
        precondition(scene == .skyline)
        print("Director timing passed")

        let buffer = SampleBuffer()
        buffer.sampleRate = 22050
        buffer.write((0..<4096).map { Float(sin(Double($0) * 0.05)) })
        let renderer = try Renderer(samples: buffer)
        renderer.analyzer.update(from: buffer, dt: 1 / 60)
        precondition(renderer.analyzer.spectrum.allSatisfy { $0.isFinite })
        for s in VisualScene.allCases {
            renderer.show(s, animated: false)
            guard let (image, seconds) = renderer.snapshot(size: CGSize(width: 1152, height: 720)) else {
                fatalError("Snapshot failed")
            }
            if s == .skyline, let path = CommandLine.arguments.dropFirst().first {
                try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
            }
            print(s.title, seconds)
        }
    }
}
