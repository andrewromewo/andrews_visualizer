import simd

/// A finished, immutable world. Everything that will ever grow in it is already decided.
struct GardenWorld {
    static let shadeSize = 96, reach: Float = 8   // the shade map covers -8...8

    let identity: GardenIdentity
    let vertices: [GardenVertex]
    let indices: [UInt32]
    /// Grouped by shape, and by birth within each shape.
    let plants: [PlantPart]
    let groups: [(shape: PlantShape, range: Range<Int>)]
    /// Blurred building heights, for soft shade where things meet.
    let shade: [Float16]
    /// Where blossoms open, by birth. Beats scatter petals from the open ones.
    let blooms: [SIMD4<Float>]
    let glows: [(place: Vec3, size: Float, paint: Paint)]
    let mood: Mood
    let flora: Flora

    init(_ identity: GardenIdentity) {
        var look = GardenRandom(identity.album, stream: "look")
        var plan = GardenRandom(identity.track, stream: "architecture"), props = GardenRandom(identity.track, stream: "props")
        var site = Site(faces: GardenRandom(identity.track, stream: "faces"))
        GardenKits.build(identity.setting, &site, look: &look, plan: &plan, props: &props)
        var flora = GardenKits.flora(identity.setting)
        switch identity.growth {
        case .reclaimed: break
        case .cultivated:
            flora.meadow *= 0.38
            flora.clusters = 0.9
        case .luminous:
            flora.glow = 1
            flora.clusters = 0.75
        }
        var planting = Planting(site: site, flora: flora, seed: identity.track)
        planting.plantEverything()

        let flip = plan.chance(0.5)
        if flip { site.mesh.mirror() }
        func turned(_ p: Vec3) -> Vec3 { flip ? [-p.x, p.y, p.z] : p }
        var plants: [PlantPart] = [], groups: [(PlantShape, Range<Int>)] = []
        for shape in PlantShape.allCases {
            let start = plants.count
            // Ties keep their order, so the result never depends on the sort.
            plants += planting.parts[shape.rawValue].enumerated()
                .sorted { ($0.element.firstSeen, $0.offset) < ($1.element.firstSeen, $1.offset) }
                .map { flip ? $0.element.mirrored : $0.element }
            groups.append((shape, start..<plants.count))
        }
        self.identity = identity
        self.flora = flora
        mood = GardenKits.mood(identity.setting)
        vertices = site.mesh.vertices
        indices = site.mesh.indices
        self.plants = plants
        self.groups = groups
        blooms = planting.blooms.sorted { $0.w < $1.w }.map { SIMD4(turned([$0.x, $0.y, $0.z]), $0.w) }
        glows = site.glows.map { (turned($0.place), $0.size, $0.paint) }
        shade = Self.shadeMap(site.solids.map { s in
            (flip ? Plot(x0: -s.plot.x1, z0: s.plot.z0, x1: -s.plot.x0, z1: s.plot.z1) : s.plot, s.top)
        })
    }

    private static func shadeMap(_ solids: [(plot: Plot, top: Float)]) -> [Float16] {
        let n = shadeSize, cell = 2 * reach / Float(n)
        var map = [Float](repeating: 0, count: n * n)
        for z in 0..<n {
            for x in 0..<n {
                let px = (Float(x) + 0.5) * cell - reach, pz = (Float(z) + 0.5) * cell - reach
                for s in solids where px >= s.plot.x0 && px <= s.plot.x1 && pz >= s.plot.z0 && pz <= s.plot.z1 {
                    map[z * n + x] = max(map[z * n + x], s.top)
                }
            }
        }
        for pass in 0..<4 {   // two box blurs each way are close to a bell curve
            let step = pass % 2 == 0 ? 1 : n
            var out = map
            for z in 0..<n {
                for x in 0..<n {
                    var sum: Float = 0
                    let along = pass % 2 == 0 ? x : z
                    for d in -3...3 { sum += map[z * n + x + (min(max(along + d, 0), n - 1) - along) * step] }
                    out[z * n + x] = sum / 7
                }
            }
            map = out
        }
        return map.map { Float16($0) }
    }
}

extension PlantPart {
    var mirrored: PlantPart {
        var p = self
        p.start.x.negate(); p.end.x.negate(); p.root.x.negate()
        return p
    }
    /// A part of a rooted plant shows once both it and the plant have started growing.
    var firstSeen: Float { form.w > 0 ? max(start.w, root.w) : start.w }
}

/// Decides every plant part once. Each kind of plant has its own random stream.
struct Planting {
    private(set) var parts = [[PlantPart]](repeating: [], count: PlantShape.allCases.count)
    private(set) var blooms: [SIMD4<Float>] = []
    private let site: Site
    private let flora: Flora
    private let seed: UInt64

    init(site: Site, flora: Flora, seed: UInt64) {
        (self.site, self.flora, self.seed) = (site, flora, seed)
    }

    /// Where a plant is rooted and how far it bends.
    private struct Root {
        var place: Vec3, birth: Float = 0, span: Float = 0, bend: Float = 0
    }

    private mutating func add(_ shape: PlantShape, _ at: Vec3, _ end: Vec3, birth: Float, span: Float, size: Float, spin: Float = 0, root: Root, _ paint: Paint) {
        let life = GardenGrowth.life(birth, span)
        parts[shape.rawValue].append(PlantPart(start: SIMD4(at, life.birth), end: SIMD4(end, life.span), root: SIMD4(root.place, root.birth),
                                               form: [size, spin, root.bend, root.span], paint: paint.packed))
        if shape == .flower || shape == .blossom || shape == .sunflower { blooms.append(SIMD4(at + (shape == .blossom ? .zero : [0, size * 0.8, 0]), life.birth + life.span)) }
    }

    mutating func plantEverything() {
        var random = GardenRandom(seed, stream: "climbers")
        for wall in site.walls { climb(wall, &random) }
        random = GardenRandom(seed, stream: "cables")
        for cable in site.cables { follow(cable, &random) }
        random = GardenRandom(seed, stream: "trees")
        for t in site.trees {
            let y = t.place.y == 0 && site.tile(t.place.x, t.place.z) == nil ? nil : t.place
            guard let y else { continue }
            if t.kind == .palm { palm(y, size: t.size, early: t.early, &random) } else { tree(y, size: t.size, early: t.early, &random) }
        }
        random = GardenRandom(seed, stream: "ground")
        if !site.isTerrace { meadow(&random) }
        random = GardenRandom(seed, stream: "beds")
        for bed in site.beds { fill(bed.plot, y: bed.y, rich: bed.rich, &random) }
        random = GardenRandom(seed, stream: "pots")
        for pot in site.pots { spill(pot.place, size: pot.size, &random) }
        random = GardenRandom(seed, stream: "water")
        lilies(&random)
        random = GardenRandom(seed, stream: "roots")
        if !site.isTerrace { underside(&random) }
    }

    private func shade(_ random: inout GardenRandom) -> Paint { Paint(random.pick(flora.leaf)).lit(random.range(0.82, 1.22)) }
    private let wood = Paint(0.34, 0.25, 0.17), stalk = Paint(0.32, 0.36, 0.16)

    // MARK: Climbers

    private mutating func climb(_ w: WallFace, _ random: inout GardenRandom) {
        let vines = Int((w.width * 1.6 * flora.vines + random.unit()).rounded(.down))
        // Beside a wide shop window, start at the corners.
        let blocked = w.openings.contains { $0.y < 0.1 && $0.z - $0.x > w.width * 0.6 }
        for _ in 0..<vines {
            // Some climb high, but most of the wall stays visible.
            let limit = w.height * (random.chance(0.45) ? random.range(0.6, 0.97) : random.range(0.2, 0.55))
            let side = random.chance(0.5) ? random.range(0.04, 0.2) : w.width - random.range(0.04, 0.2)
            shoot(w, u: blocked ? side : random.range(0.08, max(0.1, w.width - 0.08)), v: 0, heading: random.range(-0.4, 0.4), limit: limit, birth: random.range(0.16, 0.42), thick: 0.03, depth: 0, &random)
        }
    }

    private mutating func shoot(_ w: WallFace, u: Float, v: Float, heading: Float, limit: Float, birth: Float, thick: Float, depth: Int, _ random: inout GardenRandom) {
        var (u, v, heading, birth) = (u, v, heading, birth)
        let step: Float = 0.27, pace: Float = 0.034
        func place(_ u: Float, _ v: Float) -> Vec3 { w.origin + w.right * u + [0, v, 0] + w.normal * 0.04 }
        let count = max(2, Int(limit / step * (depth == 0 ? 1.25 : 0.7)))
        for i in 0..<count {
            guard v < limit, birth < 0.86 else { return }
            heading = min(max(heading * 0.86 + random.range(-0.5, 0.5), -1.25), 1.25)
            let nu = min(max(u + sin(heading) * step, 0.03), max(0.04, w.width - 0.03)), nv = min(max(v + cos(heading) * step, 0.05), w.height - 0.05)
            let from = place(u, v), to = place(nu, nv), root = Root(place: from)
            add(.stem, from, to, birth: birth, span: pace * 1.2, size: thick * (1 - 0.6 * Float(i) / Float(count)), root: root, stalk)
            for _ in 0..<random.int(3...5) {
                let t = random.unit(), lu = u + (nu - u) * t + random.range(-0.17, 0.17), lv = v + (nv - v) * t + random.range(-0.14, 0.14)
                guard lu > 0, lu < w.width, lv > 0.02, lv < w.height + 0.05 else { continue }
                // Leaves mostly part around windows and doors.
                let covers = w.openings.contains { lu > $0.x - 0.02 && lu < $0.z + 0.02 && lv > $0.y && lv < $0.w }
                if covers && random.chance(0.85) { continue }
                add(.leaf, place(lu, lv) + w.normal * random.range(0, 0.07), w.normal + [0, random.range(0.1, 0.55), 0], birth: birth + pace + random.range(0, 0.07), span: random.range(0.08, 0.18),
                    size: random.range(0.17, 0.29), spin: -.pi / 2 + random.range(-1, 1), root: Root(place: from, bend: 0.012), shade(&random))
                if random.chance(0.045 * flora.clusters * 4), !covers {
                    add(.blossom, place(lu, lv) + w.normal * 0.1, w.normal + [0, 0.3, 0], birth: random.range(0.62, 0.86), span: 0.1, size: random.range(0.08, 0.14), spin: random.range(0, 6),
                        root: Root(place: from, bend: 0.012), random.pick(flora.flowers))
                }
            }
            if depth < 2, random.chance(0.2) {
                shoot(w, u: nu, v: nv, heading: heading + (random.chance(0.5) ? 0.9 : -0.9), limit: min(limit, nv + random.range(0.6, 1.8)), birth: birth + pace, thick: thick * 0.7, depth: depth + 1, &random)
            }
            (u, v) = (nu, nv)
            birth += pace * random.range(0.8, 1.2)
        }
    }

    /// A vine that follows a cable, rail or pipe and lets strands hang from it.
    private mutating func follow(_ line: [Vec3], _ random: inout GardenRandom) {
        guard random.chance(min(1, 0.55 + 0.4 * flora.vines)) else { return }
        let path = random.chance(0.5) ? line : line.reversed()
        let length = zip(path, path.dropFirst()).reduce(0) { $0 + simd_distance($1.0, $1.1) }
        let reach = length * random.range(0.55, 1), start = random.range(0.24, 0.5), pace = min(0.4, 0.05 * reach + 0.12) / max(reach, 0.01)
        var travelled: Float = 0
        for (a, b) in zip(path, path.dropFirst()) {
            let d = simd_distance(a, b), n = max(1, Int(d / 0.3)), axis = (b - a) / max(d, 0.001)
            for i in 0..<n {
                let s = travelled + d * Float(i) / Float(n), birth = start + s * pace
                guard s < reach else { return }
                let p = a + (b - a) * Float(i) / Float(n), q = a + (b - a) * Float(i + 1) / Float(n)
                add(.stem, p, q, birth: birth, span: d / Float(n) * pace * 1.1, size: 0.022, root: Root(place: p), stalk)
                for _ in 0..<random.int(3...5) {
                    let away = simd_normalize(Vec3(random.range(-1, 1), random.range(-0.3, 1), random.range(-1, 1)) - axis * 0.2)
                    let r = p + (q - p) * random.unit()
                    add(.leaf, r + away * 0.03, away, birth: birth + random.range(0.02, 0.09), span: 0.13, size: random.range(0.13, 0.23), spin: random.range(0, 6.28), root: Root(place: r, bend: 0.012), shade(&random))
                }
                guard abs(axis.y) < 0.6, p.y > 0.8, random.chance(0.42) else { continue }
                hang(p, length: min(p.y - 0.2, random.range(0.25, 0.95)), birth: birth + 0.08, &random)
            }
            travelled += d
        }
    }

    private mutating func hang(_ top: Vec3, length: Float, birth: Float, bloom: Bool = false, _ random: inout GardenRandom) {
        let n = max(2, Int(length / 0.18)), step = length / Float(n), pace = 0.32 / Float(n)
        // Anchored at the top: bends more toward the free end.
        let root = Root(place: top, bend: 0.06)
        for i in 0..<n {
            let a = top - [0, Float(i) * step, 0], b = a - [0, step, 0], at = birth + Float(i) * pace
            add(.stem, a, b, birth: at, span: pace, size: 0.012, root: root, stalk)
            for _ in 0..<2 {
                let t = random.range(0, 2 * .pi), away = Vec3(cos(t), 0.35, sin(t))
                add(.leaf, b, away, birth: at + pace, span: 0.12, size: random.range(0.1, 0.17), spin: random.range(-2, -1), root: root, shade(&random))
            }
            if (bloom || random.chance(flora.clusters * 0.5)), i > 0 {
                add(.blossom, b + [0, 0.02, 0], [random.range(-1, 1), 0.7, random.range(-1, 1)], birth: max(at + 0.2, random.range(0.6, 0.8)), span: 0.12, size: random.range(0.06, 0.1), spin: random.range(0, 6), root: root, random.pick(flora.flowers))
            }
        }
    }

    // MARK: Trees

    private mutating func tree(_ at: Vec3, size: Float, early: Bool, _ random: inout GardenRandom) {
        let root = Root(place: at, birth: early ? -0.22 : random.range(0.36, 0.46), span: early ? 0.95 : 0.52, bend: 0.05)
        let first = max(root.birth, 0), canopy = Paint(random.pick(flora.leaf)).lit(1.08), flowering = random.chance(0.3 + flora.clusters * 0.6), bloom = random.pick(flora.flowers)
        func branch(_ base: Vec3, _ dir: Vec3, length: Float, thick: Float, level: Int, birth: Float, _ me: inout Planting, _ random: inout GardenRandom) {
            let mid = base + dir * length * 0.55 + Vec3(random.range(-1, 1), 0, random.range(-1, 1)) * length * 0.08, tip = base + dir * length
            let early = birth <= 0.001 ? Float(-0.1) : birth
            me.add(.stem, base, mid, birth: early, span: 0.05, size: thick, root: root, me.wood)
            me.add(.stem, mid, tip, birth: early + 0.04, span: 0.05, size: thick * 0.74, root: root, me.wood)
            if level >= 2 {
                for k in 0..<(level == 3 ? 2 : 1) {
                    let p = tip + Vec3(random.range(-0.2, 0.2), random.range(-0.05, 0.22), random.range(-0.2, 0.2)) * size, s = random.range(0.4, 0.62) * size
                    let born = max(birth + 0.12 + 0.05 * Float(k), 0.24 + random.range(0, 0.14))
                    me.add(.clump, p, [random.range(-0.3, 0.3), 1, random.range(-0.3, 0.3)], birth: born, span: random.range(0.25, 0.4), size: s, spin: random.range(0, 6), root: root, canopy.lit(random.range(0.86, 1.16)))
                    if flowering {
                        for _ in 0..<4 {
                            let n = simd_normalize(Vec3(random.range(-1, 1), random.range(-0.2, 1), random.range(-1, 1)))
                            me.add(.blossom, p + n * s * 0.92, n, birth: random.range(0.66, 0.84), span: 0.12, size: random.range(0.07, 0.11), spin: random.range(0, 6), root: root, bloom)
                        }
                    }
                }
            }
            guard level < 3 else { return }
            let children = level == 0 ? 3 : random.int(2...3), offset = random.range(0, 6.28)
            for i in 0..<children {
                let t = offset + Float(i) / Float(children) * 2 * .pi + random.range(-0.4, 0.4), spread = random.range(0.55, 0.95)
                let next = simd_normalize(dir + Vec3(cos(t), 0.12, sin(t)) * spread)
                branch(tip, next, length: length * random.range(0.55, 0.72), thick: thick * 0.58, level: level + 1, birth: birth + 0.07, &me, &random)
            }
        }
        let lean = simd_normalize(Vec3(random.range(-0.14, 0.14), 1, random.range(-0.14, 0.14)))
        branch(at - [0, 0.05, 0], lean, length: 1.35 * size, thick: 0.13 * size, level: 0, birth: first, &self, &random)
        // Roots push up through the paving.
        for i in 0..<5 {
            let t = Float(i) / 5 * 6.28 + random.range(-0.4, 0.4), far = Vec3(cos(t), 0, sin(t)) * random.range(0.35, 0.75) * size
            add(.stem, at + [0, 0.1 * size, 0], at + far - [0, 0.03, 0], birth: 0.4 + random.range(0, 0.15), span: 0.3, size: 0.055 * size, root: Root(place: at), wood)
        }
    }

    private mutating func palm(_ at: Vec3, size: Float, early: Bool, _ random: inout GardenRandom) {
        let root = Root(place: at, birth: early ? -0.3 : random.range(0.3, 0.42), span: early ? 1 : 0.55, bend: 0.035)
        let t = random.range(0, 6.28), curve = Vec3(cos(t), 0, sin(t)) * random.range(0.3, 0.8), height = random.range(2.8, 3.4) * size
        func spine(_ s: Float) -> Vec3 { at + [0, height * s, 0] + curve * s * s }
        for i in 0..<8 {
            add(.stem, spine(Float(i) / 8), spine(Float(i + 1) / 8 + 0.02), birth: -0.1, span: 0.05, size: (0.13 - 0.007 * Float(i)) * size, root: root, i % 2 == 0 ? Paint(0.52, 0.41, 0.29) : Paint(0.45, 0.35, 0.25))
        }
        for i in 0..<13 {
            let start = i < 5 ? Float(-0.1) : max(root.birth + 0.1, random.range(0.2, 0.6))
            add(.frond, spine(1), [random.range(-0.35, 0.35), 1, random.range(-0.35, 0.35)], birth: start, span: 0.28, size: random.range(1.15, 1.6) * size, spin: Float(i) * 2.4, root: root, shade(&random))
        }
    }

    // MARK: Ground

    /// How inviting a spot is: seams, corners and rough edges come first.
    private func welcome(_ x: Float, _ z: Float) -> Float {
        guard let tile = site.tile(x, z), tile != .water else { return 0 }
        var near: Float = 9
        for s in site.solids where s.top > 0.25 || s.plot.distance(x, z) == 0 {
            let d = s.plot.distance(x, z)
            if d == 0 { return 0 }
            near = min(near, d)
        }
        let edge = [(0.8, 0), (-0.8, 0), (0, 0.8), (0, -0.8)].contains { site.tile(x + $0.0, z + $0.1) != tile }
        let base: Float = tile == .soil ? 0.8 : tile == .road ? 0.05 : 0.16
        return min(1, base + 0.75 * exp(-near * 2.6) + (edge ? 0.4 : 0))
    }

    private mutating func meadow(_ random: inout GardenRandom) {
        func spot() -> (Vec3, Float)? {
            let x = random.range(-6.95, 6.95), z = random.range(-6.95, 6.95), w = welcome(x, z)
            guard w > 0, random.unit() < w, let tile = site.tile(x, z) else { return nil }
            return ([x, Site.level(tile), z], w)
        }
        let green = Paint(flora.grass)
        for i in 0..<Int(4200 * flora.meadow) {
            guard let (p, w) = spot() else { continue }
            // A few seedlings are there from the first bar.
            let seedling = i % 14 == 0, birth = seedling ? Float(-0.12) : 0.17 + 0.3 * (1 - w) + random.range(0, 0.2)
            add(.grass, p, [random.range(-0.2, 0.2), 1, random.range(-0.2, 0.2)], birth: birth, span: seedling ? 0.6 : 0.24, size: random.range(0.2, 0.42) * (flora.meadow > 1.3 ? 1.2 : 1), spin: random.range(0, 6.28),
                root: Root(place: p, bend: 0.12), green.lit(random.range(0.78, 1.22)))
        }
        for _ in 0..<Int(850 * flora.meadow) {
            guard let (p, _) = spot() else { continue }
            if flora.sunflowers, random.chance(0.22), site.tile(p.x, p.z) == .soil, abs(p.z - 3.5) > 1.7 {
                add(.sunflower, p, [random.range(-0.08, 0.08), 1, random.range(-0.08, 0.08)], birth: random.range(0.45, 0.62), span: 0.33, size: random.range(0.95, 1.5), spin: random.range(-2.4, -0.4), root: Root(place: p, bend: 0.07), Paint(0.98, 0.76, 0.12))
            } else {
                add(.flower, p, [random.range(-0.25, 0.25), 1, random.range(-0.25, 0.25)], birth: random.range(0.56, 0.84), span: 0.13, size: random.range(0.26, 0.46), spin: random.range(0, 6), root: Root(place: p, bend: 0.12), random.pick(flora.flowers))
            }
        }
        for _ in 0..<Int(230 * flora.meadow) {
            guard let (p, w) = spot(), w > 0.4 else { continue }
            shrub(p, size: random.range(0.18, 0.36), birth: random.range(0.42, 0.6), &random)
        }
        for _ in 0..<Int(420 * flora.ferns) {
            guard let (p, _) = spot() else { continue }
            fern(p, size: random.range(0.35, 0.65), birth: random.range(0.25, 0.6), &random)
        }
    }

    private mutating func shrub(_ p: Vec3, size: Float, birth: Float, _ random: inout GardenRandom) {
        let root = Root(place: p, birth: birth, span: 0.3, bend: 0.06), paint = shade(&random), bloom = random.pick(flora.flowers), flowering = random.chance(0.55)
        for i in 0..<random.int(1...3) {
            let q = p + Vec3(i == 0 ? 0 : random.range(-1, 1), i == 0 ? 0.6 : random.range(0.4, 0.8), i == 0 ? 0 : random.range(-1, 1)) * size, s = size * random.range(0.7, 1)
            add(.clump, q, [0, 1, 0], birth: birth, span: 0.32, size: s, spin: random.range(0, 6), root: root, paint.lit(random.range(0.9, 1.12)))
            guard flowering else { continue }
            for _ in 0..<5 {
                let n = simd_normalize(Vec3(random.range(-1, 1), random.range(0.1, 1), random.range(-1, 1)))
                add(.blossom, q + n * s * 0.95, n, birth: random.range(0.66, 0.85), span: 0.12, size: random.range(0.06, 0.1), spin: random.range(0, 6), root: root, bloom)
            }
        }
    }

    private mutating func fern(_ p: Vec3, size: Float, birth: Float, _ random: inout GardenRandom) {
        let root = Root(place: p, bend: 0.05), paint = shade(&random).lit(1.1), turn = random.range(0, 6)
        for i in 0..<6 {
            add(.frond, p, [0, 1, 0], birth: birth + Float(i) * 0.02, span: 0.25, size: size * random.range(0.8, 1.1), spin: turn + Float(i) * 1.05, root: root, paint)
        }
    }

    /// Roof gardens and planters.
    private mutating func fill(_ p: Plot, y: Float, rich: Bool, _ random: inout GardenRandom) {
        let area = p.width * p.depth
        func spot() -> Vec3? {
            let x = random.range(p.x0, p.x1), z = random.range(p.z0, p.z1)
            // On a roof, keep clear of whatever stands there.
            if !rich, site.solids.contains(where: { $0.top > y + 0.1 && $0.plot.distance(x, z) < 0.05 }) { return nil }
            if !rich, !random.chance(0.25 + 0.75 * exp(-2 * min(x - p.x0, p.x1 - x, z - p.z0, p.z1 - z))) { return nil }
            return [x, y, z]
        }
        let green = Paint(flora.grass)
        for i in 0..<Int(area * (rich ? 42 : 9)) + 2 {
            guard let q = spot() else { continue }
            add(.grass, q, [random.range(-0.2, 0.2), 1, random.range(-0.2, 0.2)], birth: rich && i % 5 == 0 ? -0.1 : random.range(0.2, 0.52), span: 0.28, size: random.range(0.22, 0.42), spin: random.range(0, 6), root: Root(place: q, bend: 0.12), green.lit(random.range(0.8, 1.2)))
        }
        for _ in 0..<Int(area * (rich ? 24 : 2.5)) + 1 {
            guard let q = spot() else { continue }
            add(.flower, q, [random.range(-0.3, 0.3), 1, random.range(-0.3, 0.3)], birth: random.range(0.46, 0.8), span: 0.15, size: random.range(0.3, 0.5), spin: random.range(0, 6), root: Root(place: q, bend: 0.12), random.pick(flora.flowers))
        }
        for _ in 0..<Int(area * (rich ? 2.5 : 0.7)) + (rich ? 1 : 0) {
            guard let q = spot() else { continue }
            shrub(q, size: random.range(0.16, 0.3), birth: random.range(0.36, 0.56), &random)
        }
        if !rich {   // cascades from the other three sides of a roof
            for _ in 0..<Int((p.width + p.depth * 2) * 0.7) {
                let side = random.int(0...2), o: Float = 0.33, length = min(max(0.2, y - 0.1), random.range(0.3, 1.8)), birth = random.range(0.38, 0.55)
                let q: Vec3 = side == 0 ? [random.range(p.x0, p.x1), y + 0.28, p.z0 - o] : [side == 1 ? p.x0 - o : p.x1 + o, y + 0.28, random.range(p.z0, p.z1)]
                hang(q, length: length, birth: birth, &random)
            }
        }
        guard p.width > 0.7 else { return }
        for _ in 0..<Int(p.width * (rich ? 1.6 : 1.3)) {   // over the front edge
            hang([random.range(p.x0, p.x1), y + (rich ? 0.02 : 0.28), p.z1 + (rich ? 0.09 : 0.33)], length: min(max(0.2, y - 0.1), random.range(0.3, rich ? 0.6 : 1.5)), birth: random.range(0.38, 0.55), &random)
        }
    }

    private mutating func spill(_ p: Vec3, size: Float, _ random: inout GardenRandom) {
        let root = Root(place: p, birth: 0.12, span: 0.6, bend: 0.03)
        add(.clump, p + [0, size * 0.4, 0], [0, 1, 0], birth: 0.12, span: 0.5, size: size, spin: random.range(0, 6), root: root, shade(&random))
        for _ in 0..<8 {
            let n = simd_normalize(Vec3(random.range(-1, 1), random.range(-0.1, 1), random.range(-1, 1)))
            add(.blossom, p + [0, size * 0.4, 0] + n * size * 0.92, n, birth: random.range(0.5, 0.8), span: 0.14, size: random.range(0.06, 0.1), spin: random.range(0, 6), root: root, random.pick(flora.flowers))
        }
        for i in 0..<4 {
            let t = Float(i) * 1.57 + random.range(-0.4, 0.4)
            hang(p + [cos(t) * size * 0.7, 0, sin(t) * size * 0.7], length: random.range(0.25, 0.6), birth: random.range(0.35, 0.5), &random)
        }
    }

    private mutating func lilies(_ random: inout GardenRandom) {
        for pond in site.ponds {
            for _ in 0..<Int(pond.plot.width * pond.plot.depth * 1.5) {
                let s = random.range(0.13, 0.26), q = pond.plot.inset(s)
                lily([random.range(q.x0, q.x1), pond.y + 0.01, random.range(q.z0, q.z1)], s, &random)
            }
            for _ in 0..<Int(pond.plot.width * 3) {   // reeds along the back
                let p = Vec3(random.range(pond.plot.x0, pond.plot.x1), pond.y - 0.02, pond.plot.z0 + random.range(0.02, 0.25))
                add(.grass, p, [0, 1, 0], birth: random.range(0.2, 0.5), span: 0.3, size: random.range(0.5, 0.9), spin: random.range(0, 6), root: Root(place: p, bend: 0.1), Paint(flora.grass))
            }
        }
        for _ in 0..<40 {
            let x = random.range(-6.8, 6.8), z = random.range(4, 6.8)
            guard site.tile(x, z) == .water, site.tile(x - 0.3, z) == .water, site.tile(x + 0.3, z) == .water, site.tile(x, z + 0.3) == .water, site.tile(x, z - 0.3) == .water else { continue }
            lily([x, Site.level(.water) + 0.01, z], random.range(0.12, 0.2), &random)
        }
    }

    private mutating func lily(_ p: Vec3, _ size: Float, _ random: inout GardenRandom) {
        let birth = random.range(0.18, 0.62), root = Root(place: p)
        add(.pad, p, [0, 1, 0], birth: birth, span: 0.25, size: size, spin: random.range(0, 6), root: root, shade(&random).lit(1.1))
        if random.chance(0.35) { add(.blossom, p + [0, 0.05, 0], [0, 1, 0], birth: max(0.6, birth + 0.2), span: 0.15, size: size * 0.55, spin: random.range(0, 6), root: root, random.pick(flora.flowers)) }
    }

    // MARK: Underneath

    private mutating func underside(_ random: inout GardenRandom) {
        let n = Float(Site.half)
        for _ in 0..<46 {   // roots
            let t = random.range(0, 6.28), r = random.range(2, 6.2), p = Vec3(cos(t) * r, 0, sin(t) * r)
            guard site.tile(p.x, p.z) != nil else { continue }
            let q = r / n * 0.86, top = -(0.7 + 3.2 * (1 - q * q))
            var a = Vec3(p.x, top + 0.5, p.z), birth = random.chance(0.4) ? Float(-0.1) : random.range(0.1, 0.5)
            let root = Root(place: a, bend: 0.015)
            for i in 0..<random.int(3...6) {
                let b = a + [random.range(-0.2, 0.2), -random.range(0.25, 0.45), random.range(-0.2, 0.2)]
                add(.stem, a, b, birth: birth, span: 0.09, size: 0.06 * (1 - 0.14 * Float(i)), root: root, wood.lit(1.15))
                a = b
                birth += 0.075
            }
        }
        for _ in 0..<150 {   // greenery over the rim
            let along = random.range(-n, n), side = random.int(0...3), deep = random.range(0, 1.1) > 0.9 ? n - 1 : n
            let p = side == 0 ? Vec3(along, 0, deep) : side == 1 ? Vec3(along, 0, -deep) : side == 2 ? Vec3(deep, 0, along) : Vec3(-deep, 0, along)
            let out = side == 0 ? Vec3(0, 0, 1) : side == 1 ? Vec3(0, 0, -1) : side == 2 ? Vec3(1, 0, 0) : Vec3(-1, 0, 0)
            let inside = p - out * 0.1
            guard let tile = site.tile(inside.x, inside.z), tile != .water, site.tile(p.x + out.x * 0.1, p.z + out.z * 0.1) == nil else { continue }
            hang(p + out * 0.05 + [0, Site.level(tile), 0], length: random.range(0.4, 1.7), birth: random.range(0.22, 0.55), &random)
        }
    }
}
