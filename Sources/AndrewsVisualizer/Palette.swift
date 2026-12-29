import CoreGraphics
import simd

/// Four colours taken from the album artwork: a dark ground and three accents.
struct Palette {
    private(set) var coverMean: SIMD3<Float>?
    var ground: SIMD3<Float>
    var accents: [SIMD3<Float>]

    static let standard = Palette(ground: [0.03, 0.035, 0.06],
                                  accents: [[0.96, 0.42, 0.30], [0.93, 0.78, 0.45], [0.33, 0.66, 0.82]])

    init(ground: SIMD3<Float>, accents: [SIMD3<Float>]) {
        self.ground = ground
        self.accents = accents
    }

    init(artwork: CGImage) {
        let n = 48
        var bytes = [UInt8](repeating: 0, count: n * n * 4)
        bytes.withUnsafeMutableBytes { raw in
            let ctx = CGContext(data: raw.baseAddress, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            ctx.interpolationQuality = .medium
            ctx.draw(artwork, in: CGRect(x: 0, y: 0, width: n, height: n))
        }
        let pixels = (0..<n * n).map {
            SIMD3(Float(bytes[$0 * 4]), Float(bytes[$0 * 4 + 1]), Float(bytes[$0 * 4 + 2])) / 255
        }

        // k-means, seeded with mutually distant pixels so small vivid areas get a cluster.
        var centers = [pixels.reduce(.zero, +) / Float(pixels.count)]
        coverMean = centers[0]
        while centers.count < 8 {
            centers.append(pixels.max { a, b in
                centers.map { simd_distance_squared(a, $0) }.min()! < centers.map { simd_distance_squared(b, $0) }.min()!
            }!)
        }
        var counts = [Float](repeating: 0, count: centers.count)
        for _ in 0..<8 {
            var sums = [SIMD3<Float>](repeating: .zero, count: centers.count)
            counts = counts.map { _ in 0 }
            for p in pixels {
                let k = centers.indices.min { simd_distance_squared(p, centers[$0]) < simd_distance_squared(p, centers[$1]) }!
                sums[k] += p
                counts[k] += 1
            }
            for k in centers.indices where counts[k] > 0 { centers[k] = sums[k] / counts[k] }
        }

        func chroma(_ c: SIMD3<Float>) -> Float { c.max() - c.min() }
        func score(_ k: Int) -> Float { (0.08 + chroma(centers[k])) * (0.15 + centers[k].max()) * pow(counts[k], 0.35) }
        var ranked = centers.indices.filter { counts[$0] > 0 }.sorted { score($0) > score($1) }
        var picked: [SIMD3<Float>] = []
        for minimum: Float in [0.35, 0.18, 0] {
            for k in ranked where picked.count < 3 && picked.allSatisfy({ simd_distance($0, centers[k]) > minimum }) {
                picked.append(centers[k])
                ranked.removeAll { $0 == k }
            }
        }
        while picked.count < 3 { picked.append(picked.last ?? [0.8, 0.8, 0.8]) }

        accents = picked.map { c in
            // Lift dark colours so they read as light, keeping their hue.
            let top = max(c.max(), 0.04)
            let gray = SIMD3<Float>(repeating: c.sum() / 3)
            let vivid = simd_clamp(gray + (c - gray) * 1.45, .zero, .one)
            return simd_clamp(vivid * max(1, 0.92 / max(vivid.max(), 0.04)) + max(0, 0.25 - top) * 0.5, .zero, .one)
        }
        let dark = centers.indices.filter { counts[$0] > 0 }.min { centers[$0].sum() < centers[$1].sum() }!
        ground = centers[dark] * (0.05 / max(centers[dark].max(), 0.05))
    }

    mutating func approach(_ other: Palette, amount: Float) {
        ground += (other.ground - ground) * amount
        for i in 0..<3 { accents[i] += (other.accents[i] - accents[i]) * amount }
    }
}
