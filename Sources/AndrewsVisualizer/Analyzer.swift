import Accelerate
import Foundation

/// Turns raw samples into a smoothed, log-spaced spectrum (0...1) plus a few summary levels.
final class Analyzer {
    static let bands = 256
    private static let size = 4096
    private static let log2n = vDSP_Length(12)

    private(set) var spectrum = [Float](repeating: 0, count: bands)
    private(set) var loudnessDB: Float = -120
    private(set) var bass: Float = 0
    private(set) var mid: Float = 0
    private(set) var treble: Float = 0
    /// Jumps to 1 on a kick, then decays.
    private(set) var beat: Float = 0
    /// True for the one update in which a snare or clap lands.
    private(set) var snare = false

    private let setup = vDSP_create_fftsetup(log2n, FFTRadix(kFFTRadix2))!
    private var window = [Float](repeating: 0, count: size)
    private var samples = [Float](repeating: 0, count: size)
    private var real = [Float](repeating: 0, count: size / 2)
    private var imag = [Float](repeating: 0, count: size / 2)
    private var magnitude = [Float](repeating: 0, count: size / 2)
    private var target = [Float](repeating: 0, count: bands)
    private var ceiling: Float = -30   // dB; follows the loudness of the music
    private var bassAverage: Float = 0
    private var sinceBeat: Float = 1
    private var crackAverage: Float = 0
    private var sinceSnare: Float = 1

    init() { vDSP_hann_window(&window, vDSP_Length(Self.size), Int32(vDSP_HANN_DENORM)) }
    deinit { vDSP_destroy_fftsetup(setup) }

    func update(from buffer: SampleBuffer, dt: Float) {
        buffer.latest(into: &samples)
        var rms: Float = 0
        vDSP_rmsqv(samples, 1, &rms, vDSP_Length(samples.count))
        loudnessDB = 20 * log10(max(1e-6, rms))
        transform()

        let binWidth = Float(buffer.sampleRate) / Float(Self.size)
        var peak: Float = -120
        for b in 0..<Self.bands {
            let f = Self.frequency(Float(b)), next = Self.frequency(Float(b) + 1)
            let lo = f / binWidth, hi = next / binWidth
            var m: Float
            if lo >= Float(magnitude.count - 1) {
                m = 0
            } else if hi - lo < 1 {
                let i = min(Int(lo), Self.size / 2 - 2), t = lo - Float(i)
                m = magnitude[i] * (1 - t) + magnitude[i + 1] * t
            } else {
                m = 0
                for i in Int(lo)...min(Int(hi), Self.size / 2 - 1) { m = max(m, magnitude[i]) }
            }
            // Music carries less energy up high; tilt so treble is as visible as bass.
            let db = 20 * log10(m + 1e-7) + 3.5 * log2(f / 1000)
            target[b] = db
            peak = max(peak, db)
        }

        // Automatic gain, so quiet songs and low volumes still fill the picture.
        if peak > ceiling { ceiling += (peak - ceiling) * (1 - exp(-dt * 12)) }
        else { ceiling = max(ceiling - 2 * dt, -65) }

        let rise = 1 - exp(-dt * 45), fall = 1 - exp(-dt * 9)
        for b in 0..<Self.bands {
            let left = target[max(b - 1, 0)], right = target[min(b + 1, Self.bands - 1)]
            let db = (left + 2 * target[b] + right) / 4
            let v = pow(min(max((db - ceiling + 40) / 40, 0), 1), 1.7)
            spectrum[b] += (v - spectrum[b]) * (v > spectrum[b] ? rise : fall)
        }

        bass = mean(0..<70)
        mid = mean(70..<170)
        treble = mean(170..<256)

        sinceBeat += dt
        beat *= exp(-dt * 5)
        if bass > bassAverage * 1.22 + 0.03, sinceBeat > 0.22 {
            beat = 1
            sinceBeat = 0
        }
        bassAverage += (bass - bassAverage) * (1 - exp(-dt * 4))

        // A snare is a burst of noise from about 1 to 5 kHz: above the kick, below most of the hi-hat.
        let crack = mean(143..<212)
        sinceSnare += dt
        snare = crack > crackAverage * 1.3 + 0.04 && sinceSnare > 0.22
        if snare { sinceSnare = 0 }
        crackAverage += (crack - crackAverage) * (1 - exp(-dt * 4))
    }

    private static func frequency(_ band: Float) -> Float { 35 * pow(14000 / 35, band / Float(bands)) }

    /// The spectrum with a bell-shaped blur across neighbouring bands.
    var softSpectrum: [Float] {
        let weights: [Float] = [0.03, 0.07, 0.12, 0.18, 0.20, 0.18, 0.12, 0.07, 0.03]
        return (0..<Self.bands).map { b in
            var v: Float = 0
            for (i, w) in weights.enumerated() { v += w * spectrum[min(max(b + i - 4, 0), Self.bands - 1)] }
            return v
        }
    }

    private func mean(_ r: Range<Int>) -> Float { spectrum[r].reduce(0, +) / Float(r.count) }

    private func transform() {
        vDSP_vmul(samples, 1, window, 1, &samples, 1, vDSP_Length(Self.size))
        real.withUnsafeMutableBufferPointer { re in
            imag.withUnsafeMutableBufferPointer { im in
                var split = DSPSplitComplex(realp: re.baseAddress!, imagp: im.baseAddress!)
                samples.withUnsafeBytes {
                    vDSP_ctoz($0.bindMemory(to: DSPComplex.self).baseAddress!, 2, &split, 1, vDSP_Length(Self.size / 2))
                }
                vDSP_fft_zrip(setup, &split, 1, Self.log2n, FFTDirection(FFT_FORWARD))
                im[0] = 0   // packed Nyquist term
                vDSP_zvabs(&split, 1, &magnitude, 1, vDSP_Length(Self.size / 2))
            }
        }
        var scale = 2 / Float(Self.size)   // a full-scale sine reads as 1
        vDSP_vsmul(magnitude, 1, &scale, &magnitude, 1, vDSP_Length(Self.size / 2))
    }
}
