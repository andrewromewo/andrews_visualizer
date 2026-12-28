import Foundation

enum VisualScene: Int, CaseIterable {
    case grooves, ridges, melt, aurora, skyline, orbit, ink, cathedral, constellation
    var title: String { ["Grooves", "Ridges", "Melt", "Aurora", "Skyline", "Orbit", "Ink", "Cathedral", "Constellation"][rawValue] }

    /// The heavier scenes draw fewer pixels on large Retina screens to hold 60 fps.
    private var maxPixels: Double { [6.0e6, 2.3e6, 1.8e6, 2.3e6, 3.2e6, 2.8e6, 1.8e6, 2.5e6, 1.1e6][rawValue] }
    static func presentationSize(for size: CGSize) -> CGSize {
        // Changing the drawable pool mid-fade can briefly expose an older frame.
        scaled(size, maxPixels: 6.0e6)
    }

    func drawableSize(for size: CGSize) -> CGSize {
        Self.scaled(size, maxPixels: maxPixels)
    }

    private static func scaled(_ size: CGSize, maxPixels: Double) -> CGSize {
        let k = min(1, (maxPixels / max(size.width * size.height, 1)).squareRoot())
        return CGSize(width: max(1, (size.width * k).rounded()), height: max(1, (size.height * k).rounded()))
    }
}

/// Picks scenes by how energetic the music is compared with the rest of the song,
/// and by how long each scene has been away. All timers use audible playback time.
/// A pick must hold briefly, then the next kick (or a short timeout for music
/// without drums) starts the change.
struct Director {
    private static let shortest = 16.0, longest = 42.0

    /// The energy each scene suits, in typical swings above or below the song's average.
    private static func suits(_ scene: VisualScene) -> Float {
        switch scene {
        case .aurora: return -1.2
        case .cathedral: return 0.26
        case .constellation: return -0.25
        case .orbit: return -0.85
        case .ink: return 0.85
        case .ridges: return -0.5
        case .grooves: return 0
        case .skyline: return 0.5
        case .melt: return 1.2
        }
    }

    private var elapsed = 0.0
    private var opening = true
    private var candidate: VisualScene?
    private var held = 0.0
    private var previousBeat: Float = 0
    private var away = [Double](repeating: 0, count: VisualScene.allCases.count)

    // Loudness and activity, each as a short-term level against a slow average.
    private var loudness: (recent: Float, average: Float)?
    private var activityNow: Float?
    // Starting guesses from real music; the song's own values soon replace them.
    private var activityAverage: Float = 0.2
    private var activitySwing: Float = 0.1

    /// 0.5 is typical for this song. Also sets the brightness of the picture.
    private(set) var intensity: Float = 0.5

    mutating func update(scene: VisualScene, dt: Double, loudnessDB: Float,
                         activity: Float, beat: Float) -> VisualScene? {
        guard loudnessDB > -85 else { return nil }
        let kick = beat > 0.9 && previousBeat < 0.9
        previousBeat = beat
        elapsed += dt
        for s in VisualScene.allCases { away[s.rawValue] = s == scene ? 0 : away[s.rawValue] + dt }

        let energy = relativeEnergy(dt: dt, loudnessDB: loudnessDB, activity: activity)
        let target = min(1, max(0, 0.5 + energy * 0.2))
        intensity += (target - intensity) * Self.ease(dt, 1.2)

        guard opening || elapsed >= Self.shortest else { return nil }
        let overdue = elapsed >= Self.longest
        if !overdue || candidate == nil || candidate == scene {
            let pick = choose(scene: scene, energy: energy)
            if pick != candidate {
                candidate = pick
                held = 0
            }
        }
        held += dt
        let delay = opening ? 3.0 : (overdue ? 0 : 1.5)
        guard held >= delay, kick || held >= delay + 1.4 else { return nil }
        guard opening || candidate != scene else { return nil }
        opening = false
        elapsed = 0
        held = 0
        defer { candidate = nil }
        return candidate == scene ? nil : candidate
    }

    private mutating func relativeEnergy(dt: Double, loudnessDB: Float, activity: Float) -> Float {
        var level = loudness ?? (loudnessDB, loudnessDB)
        level.recent += (loudnessDB - level.recent) * Self.ease(dt, 0.65)
        level.average += (level.recent - level.average) * Self.ease(dt, 14)
        loudness = level

        let now = (activityNow ?? activity) + (activity - (activityNow ?? activity)) * Self.ease(dt, 1.5)
        activityNow = now
        let offset = now - activityAverage
        activityAverage += offset * Self.ease(dt, 20)
        activitySwing += (abs(offset) - activitySwing) * Self.ease(dt, 20)
        return offset / max(activitySwing, 0.04) + (level.recent - level.average) / 4
    }

    /// The current scene starts with an advantage that fades, so changes come
    /// early only when the music really moves, and always by the longest stay.
    private func choose(scene: VisualScene, energy: Float) -> VisualScene {
        let clamped = min(1.5, max(-1.5, energy))
        func score(_ s: VisualScene) -> Float {
            let fit = -abs(clamped - Self.suits(s))
            if s == scene {
                if opening { return fit }
                return elapsed >= Self.longest ? -.infinity : fit + 1.4 * Float(1 - elapsed / Self.longest) + 0.4
            }
            return fit + Float(min(away[s.rawValue] / 60, 2.5)) * (opening ? 0 : 1)
        }
        return VisualScene.allCases.max { score($0) < score($1) } ?? scene
    }

    private static func ease(_ dt: Double, _ seconds: Double) -> Float { Float(1 - exp(-dt / seconds)) }
}
