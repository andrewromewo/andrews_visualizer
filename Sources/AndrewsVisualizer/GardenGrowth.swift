import Foundation

/// One reading of the player's clock. Missing or nonsensical values are nil.
struct PlaybackTiming: Equatable {
    var position: Double?
    var duration: Double?
    /// When the reading was taken, on the same monotonic clock as `CACurrentMediaTime()`.
    var observedAt: Double

    init(position: Double?, duration: Double?, observedAt: Double) {
        self.position = position.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil }
        self.duration = duration.flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
        self.observedAt = observedAt
    }
}

/// How far through the song we are, filled in between readings while music plays.
/// Without usable timing it follows a slow, bounded curve of active playback time instead.
struct GrowthClock {
    static let unknownStart = 0.3, unknownLimit = 0.85

    private var position: Double?
    private var duration: Double?
    private var anchor = 0.0        // when `position` was true
    private var heard = 0.0         // active playback time, up to `heardAnchor`
    private var heardAnchor = 0.0
    private(set) var playing = false

    /// Start again for a new song. Whether music is playing carries over.
    mutating func reset(at now: Double) {
        self = GrowthClock(playing: playing, at: now)
    }

    init(playing: Bool = false, at now: Double = 0) {
        self.playing = playing
        anchor = now
        heardAnchor = now
    }

    mutating func setPlaying(_ value: Bool, at now: Double) {
        guard value != playing else { return }
        position = position(at: now)
        anchor = now
        heard = heard(at: now)
        heardAnchor = now
        playing = value
    }

    /// A reading that lacks a field keeps what is already known about this song.
    /// Returns true if the song went from its last tenth back to its first, as on repeat.
    @discardableResult
    mutating func observe(_ timing: PlaybackTiming) -> Bool {
        if let d = timing.duration { duration = d }
        guard let p = timing.position, position == nil || timing.observedAt >= anchor else { return false }
        let before = songProgress(at: timing.observedAt)
        position = p
        anchor = timing.observedAt
        guard let before, let after = songProgress(at: timing.observedAt) else { return false }
        return before >= 0.9 && after <= 0.1
    }

    /// Nil when the player has not given a usable position and duration.
    func songProgress(at now: Double) -> Double? {
        guard let duration, let position = position(at: now) else { return nil }
        return min(max(position / duration, 0), 1)
    }

    func progress(at now: Double) -> Double {
        songProgress(at: now)
            ?? Self.unknownStart + (Self.unknownLimit - Self.unknownStart) * (1 - exp(-heard(at: now) / 200))
    }

    func position(at now: Double) -> Double? { position.map { $0 + (playing ? max(0, now - anchor) : 0) } }
    private func heard(at now: Double) -> Double { heard + (playing ? max(0, now - heardAnchor) : 0) }
}

enum GardenGrowth {
    /// Size of one plant part, 0...1. The vertex shader's `grown` must match.
    static func amount(_ progress: Float, birth: Float, span: Float) -> Float {
        let t = min(max((progress - birth) / max(span, 1e-4), 0), 1)
        return t * t * (3 - 2 * t)
    }

    /// Shifts a birth and span so the part is fully grown by the end of the song.
    static func life(_ birth: Float, _ span: Float) -> (birth: Float, span: Float) {
        let s = min(span, 0.9)
        return (min(birth, 0.995 - s), s)
    }
}

/// The steady gap between hits of one drum, or nil while the hits are uneven.
struct DrumPulse {
    private(set) var gap: Double?
    private var gaps: [Double] = []
    private var age: Double?       // since the last hit
    private var doubt = 0.0        // since the gaps last agreed

    mutating func advance(by dt: Double, hit: Bool) {
        doubt += dt
        if let a = age { age = a + dt }
        // A short fill should not lose the beat, but a real change should.
        if doubt > 6 { gap = nil }
        if let a = age, a > 4 { self = DrumPulse() }
        guard hit else { return }
        if let a = age {
            gaps.append(a)
            if gaps.count > 7 { gaps.removeFirst() }
            let median = gaps.sorted()[gaps.count / 2]
            let steady = gaps.filter { abs($0 - median) < median * 0.08 }
            if steady.count >= 5, (0.3...2.2).contains(median) {
                gap = steady.reduce(0, +) / Double(steady.count)
                doubt = 0
            }
        }
        age = 0
    }
}

/// One slow cycle over eight beats. Follow the song clock without snapping on a seek.
struct GardenSway {
    private(set) var beats = 0.0
    private var rate = 1.25    // beats per second in a quiet garden
    private var drift = 0.0
    private var snares = DrumPulse(), kicks = DrumPulse()
    private(set) var estimate: Double?    // beats per second
    private var pulse: Double?
    private var sincePulse = 0.0
    var phase: Float { Float(beats * .pi / 4) }

    // Keep the plants moving continuously as one song gives way to the next.
    mutating func forgetTempo() {
        (snares, kicks) = (DrumPulse(), DrumPulse())
        (estimate, pulse) = (nil, nil)
    }

    mutating func advance(by dt: Double, bpm: Int?, position: Double?, playing: Bool, kick: Bool, snare: Bool = false) {
        var target = 1.25
        var reference: Double?
        if !playing {
            forgetTempo()
        } else if let bpm, (30...240).contains(bpm) {
            target = Double(bpm) / 60
            if let position { reference = position * target }
        } else {
            // Snares usually keep steadier time than kicks. If neither is steady, stay with the quiet pace.
            snares.advance(by: dt, hit: snare)
            kicks.advance(by: dt, hit: kick)
            estimate = (snares.gap ?? kicks.gap).map(tempo)
            sincePulse += dt
            if estimate == nil { pulse = nil }
            else if snares.gap != nil ? snare : kick { (pulse, sincePulse) = (beats.rounded(), 0) }
            if let estimate {
                target = estimate
                if let pulse { reference = pulse + sincePulse * estimate }
            }
        }

        // Ease the speed over several seconds. Correct drift by at most 20%,
        // even when a seek puts the music on the opposite side of the cycle.
        rate += (target - rate) * (1 - exp(-dt / 2.5))
        let step = rate * dt
        var correction = 0.0
        if let reference {
            let error = (reference - beats - step).remainder(dividingBy: 8)
            correction = min(0.2, max(-0.2, error / (2 * rate)))
        }
        drift += (correction - drift) * (1 - exp(-dt / 0.5))
        beats = (beats + step * (1 + drift)).truncatingRemainder(dividingBy: 8)
    }

    /// A drum may land on every beat, or every second or fourth. Pick the reading between about
    /// 69 and 138 BPM, or the one nearest the last estimate, so a song near the edge does not flip.
    /// Fast songs sway at half speed, which still fits and suits a garden better than double.
    private func tempo(_ gap: Double) -> Double {
        let middle = estimate ?? 1.15 * 2.0.squareRoot()
        return exp2((log2(middle * gap)).rounded()) / gap
    }
}

/// What moves right now. Everything here is smoothed and bounded, and none of it affects growth.
struct GardenMotion {
    private(set) var bass: Float = 0
    private(set) var mid: Float = 0
    private(set) var treble: Float = 0
    private(set) var energy: Float = 0
    private(set) var beat: Float = 0
    /// Accumulated, so a change in strength changes speed rather than jumping.
    private(set) var windPhase = 0.0
    private(set) var cloudPhase = 0.0

    mutating func advance(by dt: Double, bass b: Float, mid m: Float, treble t: Float, beat k: Float) {
        func clean(_ v: Float) -> Float { v.isFinite ? min(max(v, 0), 1) : 0 }
        func ease(_ value: inout Float, _ goal: Float, _ rate: Double) {
            value += (goal - value) * Float(1 - exp(-dt * rate))
        }
        ease(&bass, clean(b), 0.85)
        ease(&mid, clean(m), 4)
        ease(&treble, clean(t), 7)
        ease(&beat, clean(k), 12)
        ease(&energy, min(1, 1.6 * (clean(b) * 0.4 + clean(m) * 0.4 + clean(t) * 0.2)), 0.45)
        windPhase += dt * Double(0.7 + 1.3 * energy)
        cloudPhase += dt * Double(0.006 + 0.03 * energy)
        // Wrap where the shader's sines and noise repeat, so Float precision holds.
        if windPhase > 200 * 2 * .pi { windPhase -= 200 * 2 * .pi }
    }
}

/// Orbit and zoom. Turns slowly by itself, and eases back to that after a drag.
struct GardenCamera {
    static let restPitch = 0.56, pitches = 0.3...1.12, zooms = 0.8...2.4
    private static let patience = 3.5, turnRate = 0.024

    private(set) var yaw: Double
    private(set) var pitch = restPitch
    private(set) var zoom = 1.0
    private var zoomGoal = 1.0
    private var idle = 100.0

    init(yaw: Double = 0.62) { self.yaw = yaw }

    /// Deltas in points.
    mutating func drag(dx: Double, dy: Double) {
        guard dx.isFinite, dy.isFinite else { return }
        yaw = (yaw - dx * 0.007).remainder(dividingBy: 2 * .pi)
        pitch = min(max(pitch + dy * 0.005, Self.pitches.lowerBound), Self.pitches.upperBound)
        idle = 0
    }

    mutating func scroll(_ amount: Double) {
        guard amount.isFinite else { return }
        zoomGoal = min(max(zoomGoal * exp(amount), Self.zooms.lowerBound), Self.zooms.upperBound)
    }

    mutating func advance(by dt: Double) {
        idle += dt
        let ease = min(max((idle - Self.patience) / 2.5, 0), 1), back = ease * ease * (3 - 2 * ease)
        yaw = (yaw + dt * Self.turnRate * back).remainder(dividingBy: 2 * .pi)
        pitch += (Self.restPitch - pitch) * (1 - exp(-dt * 0.5 * back))
        zoom += (zoomGoal - zoom) * (1 - exp(-dt * 9))
    }
}
