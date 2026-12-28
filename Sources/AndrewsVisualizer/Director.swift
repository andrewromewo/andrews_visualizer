import Foundation

enum VisualScene: Int, CaseIterable {
    case grooves, ridges, melt, aurora, skyline
    var title: String { ["Grooves", "Ridges", "Melt", "Aurora", "Skyline"][rawValue] }

    /// The heavier scenes draw fewer pixels on large Retina screens to hold 60 fps.
    private var maxPixels: Double { [6.0e6, 2.3e6, 1.8e6, 2.3e6, 3.2e6][rawValue] }
    func drawableSize(for size: CGSize) -> CGSize {
        let k = min(1, (maxPixels / max(size.width * size.height, 1)).squareRoot())
        return CGSize(width: max(1, (size.width * k).rounded()), height: max(1, (size.height * k).rounded()))
    }
}

/// All timers use audible playback time. A sustained change queues a cut,
/// then the next kick (or a short timeout for music without drums) starts it.
struct Director {
    private var elapsed = 0.0
    private var average: Float?
    private var recent: Float = 0
    private var candidate: VisualScene?
    private var held = 0.0
    private var opening = true
    private var previousBeat: Float = 0
    private(set) var intensity: Float = 0.5

    mutating func update(scene: VisualScene, dt: Double, loudnessDB: Float,
                         activity: Float, beat: Float) -> VisualScene? {
        guard loudnessDB > -85 else { return nil }
        let kick = beat > 0.9 && previousBeat < 0.9
        previousBeat = beat
        elapsed += dt
        let baseline = average ?? loudnessDB
        if average == nil { recent = loudnessDB }
        recent += (loudnessDB - recent) * Float(1 - exp(-dt / 0.65))
        average = baseline + (recent - baseline) * Float(1 - exp(-dt / 14))
        // Relative loudness keeps the response independent of Music's volume.
        let change = recent - baseline
        let target = min(1, max(0, 0.25 + activity * 0.7 + change * 0.045))
        intensity += (target - intensity) * Float(1 - exp(-dt / 1.2))

        let preferred: VisualScene
        if change < -4 || intensity < 0.34 { preferred = .aurora }
        else if change > 4 || intensity > 0.72 { preferred = .melt }
        else if intensity > 0.61 { preferred = .skyline }
        else if intensity > 0.51 { preferred = .grooves }
        else { preferred = .ridges }

        // Give each composition room to breathe. Even steady tracks evolve.
        guard opening || elapsed >= 16 else { return nil }
        if elapsed >= 42 {
            if candidate == nil || candidate == scene {
                candidate = preferred != scene ? preferred : (VisualScene(rawValue: (scene.rawValue + 1) % VisualScene.allCases.count) ?? .grooves)
                held = 0
            }
        } else if candidate != preferred {
            candidate = preferred
            held = 0
        }
        held += dt
        let delay = opening ? 3.0 : (elapsed >= 42 ? 0 : 1.5)
        guard held >= delay, kick || held >= delay + 1.4 else { return nil }
        guard opening || candidate != scene else { return nil }
        opening = false
        elapsed = 0
        held = 0
        defer { candidate = nil }
        return candidate == scene ? nil : candidate
    }
}
