import simd

typealias Vec3 = SIMD3<Float>

/// Surface kinds. The numbers match `surface()` in GardenShaders.swift.
enum GardenMaterial: Float {
    case plain, brick, concrete, asphalt, paving, earth, wood, metal, glass, neon
    case stone, plaster, corrugated, water, roof, court, mural, lamp, soil, panorama
}

/// Layouts match the structs in GardenShaders.swift.
struct GardenVertex {
    var place: SIMD4<Float>    // position, material
    var facing: SIMD4<Float>   // normal, random number for this face
    var paint: SIMD4<Float>    // colour, album accent (0 none, else 1...3 plus strength / 2)
    var surface: SIMD4<Float>  // position on the face in world units, face width and height
}

/// One growing part. `root` scales the whole plant, so branches and leaves stay attached.
struct PlantPart {
    var start: SIMD4<Float>    // where it grows from, birth
    var end: SIMD4<Float>      // tip of a stem, or the direction a leaf faces; growth time
    var root: SIMD4<Float>     // base of the whole plant, birth
    var form: SIMD4<Float>     // size or thickness, spin, bend in the wind, root growth time (0 = fixed)
    var paint: SIMD4<Float>    // colour, album accent
}

enum PlantShape: Int, CaseIterable { case stem, clump, leaf, grass, flower, blossom, frond, pad, sunflower }

struct Paint {
    var color: Vec3
    var accent: Float = 0
    init(_ r: Float, _ g: Float, _ b: Float) { color = [r, g, b] }
    init(_ c: Vec3) { color = c }
    /// Blends toward one of the album's three colours by `strength` (below 1).
    func album(_ index: Int, _ strength: Float) -> Paint {
        var p = self
        p.accent = Float(index + 1) + min(strength, 0.98) / 2
        return p
    }
    func lit(_ k: Float) -> Paint { var p = self; p.color = simd_clamp(color * k, .zero, .one); return p }
    var packed: SIMD4<Float> { SIMD4(color, accent) }
}

/// Builds flat-shaded geometry. Every part of every building is made from these few shapes.
struct MeshBuilder {
    private(set) var vertices: [GardenVertex] = []
    private(set) var indices: [UInt32] = []
    var random: GardenRandom
    private var origin = Vec3.zero, turn: Float = 0, lean: Float = 0

    init(random: GardenRandom) { self.random = random }

    /// Draws with a local origin, turned about the vertical and optionally leaning sideways.
    mutating func at(_ p: Vec3, turn t: Float = 0, lean l: Float = 0, _ body: (inout MeshBuilder) -> Void) {
        let saved = (origin, turn, lean)
        (origin, turn, lean) = (p, t, l)
        body(&self)
        (origin, turn, lean) = saved
    }

    private func rotate(_ p: Vec3) -> Vec3 {
        let a = Vec3(p.x, p.y * cos(lean) - p.z * sin(lean), p.y * sin(lean) + p.z * cos(lean))
        return Vec3(a.x * cos(turn) + a.z * sin(turn), a.y, a.z * cos(turn) - a.x * sin(turn))
    }

    /// Corners go around the face; `a` to `b` is its width and `a` to `d` its height.
    mutating func quad(_ a: Vec3, _ b: Vec3, _ c: Vec3, _ d: Vec3, _ material: GardenMaterial, _ paint: Paint, normal: Vec3? = nil) {
        let n = rotate(normal ?? simd_normalize(simd_cross(b - a, d - a)))
        let size = SIMD2(simd_distance(a, b), simd_distance(a, d))
        let seed = random.unit(), first = UInt32(vertices.count)
        for (p, u) in [(a, SIMD2<Float>(0, 0)), (b, SIMD2(size.x, 0)), (c, size), (d, SIMD2(0, size.y))] {
            vertices.append(GardenVertex(place: SIMD4(rotate(p) + origin, material.rawValue), facing: SIMD4(n, seed),
                                         paint: paint.packed, surface: [u.x, u.y, size.x, size.y]))
        }
        indices += [first, first + 1, first + 2, first, first + 2, first + 3]
    }

    mutating func triangle(_ a: Vec3, _ b: Vec3, _ c: Vec3, _ material: GardenMaterial, _ paint: Paint) {
        quad(a, b, c, c, material, paint, normal: simd_normalize(simd_cross(b - a, c - a)))
    }

    mutating func box(_ lo: Vec3, _ hi: Vec3, _ material: GardenMaterial, _ paint: Paint, top: (GardenMaterial, Paint)? = nil) {
        let (x0, y0, z0, x1, y1, z1) = (lo.x, lo.y, lo.z, hi.x, hi.y, hi.z)
        quad([x0, y0, z1], [x1, y0, z1], [x1, y1, z1], [x0, y1, z1], material, paint, normal: [0, 0, 1])
        quad([x1, y0, z0], [x0, y0, z0], [x0, y1, z0], [x1, y1, z0], material, paint, normal: [0, 0, -1])
        quad([x1, y0, z1], [x1, y0, z0], [x1, y1, z0], [x1, y1, z1], material, paint, normal: [1, 0, 0])
        quad([x0, y0, z0], [x0, y0, z1], [x0, y1, z1], [x0, y1, z0], material, paint, normal: [-1, 0, 0])
        quad([x0, y1, z1], [x1, y1, z1], [x1, y1, z0], [x0, y1, z0], top?.0 ?? material, top?.1 ?? paint, normal: [0, 1, 0])
        quad([x0, y0, z0], [x1, y0, z0], [x1, y0, z1], [x0, y0, z1], material, paint, normal: [0, -1, 0])
    }

    /// Box from the middle of its base.
    mutating func block(_ base: Vec3, _ size: Vec3, _ material: GardenMaterial, _ paint: Paint) {
        box([base.x - size.x / 2, base.y, base.z - size.z / 2], [base.x + size.x / 2, base.y + size.y, base.z + size.z / 2], material, paint)
    }

    /// Round bar, tapering from `r0` to `r1`. Also makes drums, cones and wheels.
    mutating func rod(_ a: Vec3, _ b: Vec3, _ r0: Float, _ r1: Float, sides: Int = 6, _ material: GardenMaterial, _ paint: Paint, caps: Bool = true) {
        let axis = simd_normalize(b - a)
        let side = simd_normalize(simd_cross(axis, abs(axis.y) < 0.9 ? [0, 1, 0] : [1, 0, 0])), up = simd_cross(side, axis)
        func ring(_ i: Int) -> Vec3 {
            let t = Float(i % sides) / Float(sides) * 2 * .pi + .pi / Float(sides)
            return side * cos(t) + up * sin(t)
        }
        for i in 0..<sides {
            let p = ring(i), q = ring(i + 1)
            quad(a + p * r0, a + q * r0, b + q * r1, b + p * r1, material, paint, normal: simd_normalize(p + q))
            if caps {
                if r1 > 0.001 { quad(b, b + p * r1, b + q * r1, b, material, paint, normal: axis) }
                if r0 > 0.001 { quad(a, a + p * r0, a + q * r0, a, material, paint, normal: -axis) }
            }
        }
    }

    mutating func rod(_ a: Vec3, _ b: Vec3, _ r: Float, sides: Int = 6, _ material: GardenMaterial, _ paint: Paint, caps: Bool = true) {
        rod(a, b, r, r, sides: sides, material, paint, caps: caps)
    }

    /// Mirrors the finished world left to right.
    mutating func mirror() {
        for i in vertices.indices { vertices[i].place.x.negate(); vertices[i].facing.x.negate() }
    }
}

/// Unit-sized plant shapes, drawn many times over.
struct PlantVertex {
    var place: SIMD4<Float>    // position, colour part (0 plant colour, 1 green stem, 2 dark centre, 3 pale centre)
    var facing: SIMD4<Float>   // normal, how loosely it hangs (0...1)
}

enum PlantShapes {
    static func make(_ shape: PlantShape) -> [PlantVertex] {
        var out: [PlantVertex] = []
        var random = GardenRandom(77, stream: "shape \(shape.rawValue)")
        func tri(_ a: Vec3, _ b: Vec3, _ c: Vec3, part: Float = 0, normal: Vec3? = nil, loose: (Float, Float, Float) = (0, 0, 0)) {
            let n = normal ?? simd_normalize(simd_cross(b - a, c - a))
            for (p, l) in [(a, loose.0), (b, loose.1), (c, loose.2)] {
                out.append(PlantVertex(place: SIMD4(p, part), facing: SIMD4(n, l)))
            }
        }
        func ring(_ t: Float, _ r: Float, _ y: Float) -> Vec3 { [cos(t) * r, y, sin(t) * r] }
        func petals(_ count: Int, at y: Float, reach: Float, width: Float, lift: Float) {
            for i in 0..<count {
                let t = Float(i) / Float(count) * 2 * .pi, w = width / 2
                let mid = ring(t, reach * 0.6, y + lift * 0.7), side = Vec3(-sin(t), 0, cos(t)) * w
                let tip = ring(t, reach, y + lift), base = Vec3(0, y, 0), n = simd_normalize(ring(t, 0.35, 1))
                tri(base, mid - side, mid + side, normal: n, loose: (0, 0.3, 0.3))
                tri(mid - side, tip, mid + side, normal: n, loose: (0.3, 0.6, 0.3))
            }
        }
        func bud(_ r: Float, at y: Float, part: Float) {
            for i in 0..<5 {
                let t = Float(i) / 5 * 2 * .pi, u = t + 2 * .pi / 5
                tri([0, y + r * 0.7, 0], ring(t, r, y), ring(u, r, y), part: part, normal: [0, 1, 0])
            }
        }
        func stalk(to y: Float, _ r: Float) {
            for i in 0..<3 {
                let t = Float(i) / 3 * 2 * .pi, u = t + 2 * .pi / 3
                tri(ring(t, r, 0), ring(u, r, 0), [0, y, 0], part: 1, normal: ring((t + u) / 2, 1, 0))
            }
        }
        func blade(_ t: Float, base: Vec3, side w: Float, reach: Float, height: Float, part: Float) {
            let out2 = ring(t, 1, 0), side = Vec3(-sin(t), 0, cos(t)) * w
            let mid = base + out2 * reach * 0.35 + [0, height * 0.62, 0], tip = base + out2 * reach + [0, height, 0]
            let n = simd_normalize(out2 * 0.5 + [0, 0.9, 0])
            tri(base - side, base + side, mid + side * 0.7, part: part, normal: n, loose: (0, 0, 0.4))
            tri(base - side, mid + side * 0.7, mid - side * 0.7, part: part, normal: n, loose: (0, 0.4, 0.4))
            tri(mid - side * 0.7, mid + side * 0.7, tip, part: part, normal: n, loose: (0.4, 0.4, 1))
        }

        switch shape {
        case .stem:   // unit radius, from y = 0 to 1
            for i in 0..<5 {
                let t = Float(i) / 5 * 2 * .pi, u = Float(i + 1) / 5 * 2 * .pi, n = ring((t + u) / 2, 1, 0)
                tri(ring(t, 1, 0), ring(u, 1, 0), ring(u, 0.72, 1), normal: n)
                tri(ring(t, 1, 0), ring(u, 0.72, 1), ring(t, 0.72, 1), normal: n)
            }
        case .clump:  // a ball of leaves around a solid heart
            let k: Float = 0.62
            let p: [Vec3] = [[k, 0, 0], [0, 0, k], [-k, 0, 0], [0, 0, -k]]
            for i in 0..<4 {
                tri(p[i], p[(i + 1) % 4], [0, k, 0], part: 0)
                tri(p[i], p[(i + 1) % 4], [0, -k, 0], part: 2)
            }
            for i in 0..<34 {
                let y = 1 - 2 * (Float(i) + 0.5) / 34, r = (1 - y * y).squareRoot(), t = Float(i) * 2.39996
                let n = Vec3(cos(t) * r, y, sin(t) * r), c = n * random.range(0.66, 0.92)
                let away = simd_normalize(n + Vec3(random.range(-1, 1), random.range(-1, 1), random.range(-1, 1)) * 0.75)
                let a = simd_normalize(simd_cross(away, [0.31, 0.7, 0.64])), b = simd_cross(away, a)
                let s = random.range(0.24, 0.36)
                tri(c - a * s, c - b * s * 0.7, c + a * s, normal: n, loose: (0.3, 0.6, 1))
                tri(c - a * s, c + a * s, c + b * s * 0.7, normal: n, loose: (0.3, 1, 0.6))
            }
        case .leaf:   // lies along x, facing y
            for side: Float in [-1, 1] {
                let edge = Vec3(0.42, 0.1, 0.42 * side), n = simd_normalize(Vec3(0, 1, -0.35 * side))
                tri([0, 0.06, 0], edge, [0.55, 0.02, 0], normal: n, loose: (0, 0.5, 0.5))
                tri(edge, [1, 0.12, 0], [0.55, 0.02, 0], normal: n, loose: (0.5, 1, 0.5))
            }
        case .grass:
            for i in 0..<7 {
                let t = Float(i) * 2.39996 + random.range(-0.3, 0.3)
                blade(t, base: ring(t, random.range(0.02, 0.16), 0), side: 0.035, reach: random.range(0.12, 0.45), height: random.range(0.55, 1), part: 0)
            }
        case .flower:
            stalk(to: 0.8, 0.03)
            for i in 0..<2 { blade(Float(i) * 2.6 + 0.5, base: [0, 0.05, 0], side: 0.05, reach: 0.28, height: 0.4, part: 1) }
            petals(6, at: 0.8, reach: 0.3, width: 0.24, lift: 0.1)
            bud(0.09, at: 0.83, part: 3)
        case .blossom:
            petals(5, at: 0.05, reach: 1, width: 0.85, lift: 0.3)
            bud(0.28, at: 0.14, part: 3)
        case .frond:  // arches outward along x with paired leaflets
            func spine(_ s: Float) -> Vec3 { [s, 0.62 * s - 0.85 * s * s, 0] }
            for i in 0..<8 {
                let s = Float(i) / 8, u = Float(i + 1) / 8, w = 0.3 * sin(.pi * min(1, 0.22 + s * 0.8))
                tri(spine(s) + [0, 0, 0.02], spine(s) - [0, 0, 0.02], spine(u), part: 1, normal: [0, 1, 0], loose: (s, s, u))
                for side: Float in [-1, 1] {
                    let tip = spine(min(1, u + 0.1)) + [0, -0.08 - 0.1 * s, w * side]
                    tri(spine(s), tip, spine(u), normal: simd_normalize(Vec3(0.2, 1, 0.4 * side)), loose: (s, min(1, s + 0.3), u))
                }
            }
        case .pad:
            for i in 0..<9 {
                let t = 0.3 + Float(i) / 9 * 5.7, u = 0.3 + Float(i + 1) / 9 * 5.7
                tri([0, 0.02, 0], ring(t, 1, 0.05), ring(u, 1, 0.05), normal: [0, 1, 0])
            }
        case .sunflower:
            stalk(to: 0.92, 0.022)
            for i in 0..<4 { blade(Float(i) * 1.9, base: [0, 0.15 + 0.15 * Float(i), 0], side: 0.06, reach: 0.24, height: 0.1, part: 1) }
            // The head looks out sideways, along x.
            let c = Vec3(0.03, 0.92, 0)
            for i in 0..<11 {
                let t = Float(i) / 11 * 2 * .pi, w: Float = 0.24
                let p = c + Vec3(0.03, cos(t - w) * 0.1, sin(t - w) * 0.1), q = c + Vec3(0.03, cos(t + w) * 0.1, sin(t + w) * 0.1)
                tri(p, q, c + Vec3(0.06, cos(t) * 0.24, sin(t) * 0.24), normal: [0.9, 0.4, 0], loose: (0.2, 0.2, 0.5))
                tri(c + [0.07, 0, 0], p + [0.02, 0, 0], q + [0.02, 0, 0], part: 2, normal: [0.9, 0.4, 0])
                tri(c - [0.02, 0, 0], p, q, part: 1, normal: [-1, 0, 0])
            }
        }
        return out
    }
}
