import simd

/// A flat rectangle seen from above.
struct Plot {
    var x0: Float, z0: Float, x1: Float, z1: Float
    var width: Float { x1 - x0 }
    var depth: Float { z1 - z0 }
    var middle: SIMD2<Float> { [(x0 + x1) / 2, (z0 + z1) / 2] }
    func inset(_ d: Float) -> Plot { Plot(x0: x0 + d, z0: z0 + d, x1: x1 - d, z1: z1 - d) }
    func distance(_ x: Float, _ z: Float) -> Float {
        let dx = max(x0 - x, 0, x - x1), dz = max(z0 - z, 0, z - z1)
        return (dx * dx + dz * dz).squareRoot()
    }
}

/// A wall that plants can climb. `right` runs along it as seen from outside.
struct WallFace {
    var origin: Vec3
    var turn: Float
    var width: Float
    var height: Float
    var openings: [SIMD4<Float>] = []   // windows and doors: left, bottom, right, top
    var right: Vec3 { [cos(turn), 0, -sin(turn)] }
    var normal: Vec3 { [sin(turn), 0, cos(turn)] }
}

/// The built part of a world, and the places it offers to plants.
struct Site {
    enum Layout { case street, corner, square, coast }
    enum Tile { case walk, road, soil, water }
    enum Tree { case broad, palm }
    enum Roof { case flat, gable, sawtooth }
    enum Entrance { case door, shop, none }
    struct Style {
        var wall: GardenMaterial
        var paint: Paint
        var trim: Paint
        var spacing: Float = 1.15
        var window = SIMD2<Float>(0.52, 0.8)
        var ledges = true
        var roof = Paint(0.36, 0.3, 0.29)   // sloping roofs
    }

    static let half = 7   // the island is 14 tiles across; buildings stay inside the middle 12

    var mesh: MeshBuilder
    var layout = Layout.street
    var isTerrace = false
    private(set) var tiles: [Tile?] = []
    mutating func terraceFloor() {
        isTerrace = true
        layout = .square
        tiles = Array(repeating: .walk, count: 4 * Self.half * Self.half)
    }
    var walls: [WallFace] = []
    var solids: [(plot: Plot, top: Float)] = []
    var beds: [(plot: Plot, y: Float, rich: Bool)] = []
    var cables: [[Vec3]] = []
    var trees: [(place: Vec3, kind: Tree, size: Float, early: Bool)] = []
    var pots: [(place: Vec3, size: Float)] = []
    var glows: [(place: Vec3, size: Float, paint: Paint)] = []

    /// Where buildings end on the right. A corner site gives up that side to a second street.
    var right: Float { layout == .corner ? 2.6 : 6 }

    init(faces: GardenRandom) { mesh = MeshBuilder(random: faces) }

    static let iron = Paint(0.17, 0.16, 0.17), rust = Paint(0.46, 0.25, 0.15), timber = Paint(0.45, 0.31, 0.2)
    static let pale = Paint(0.78, 0.74, 0.66), dark = Paint(0.12, 0.13, 0.16), warm = Paint(1, 0.78, 0.45), cement = Paint(0.56, 0.55, 0.52)

    // MARK: Ground

    func tile(_ x: Float, _ z: Float) -> Tile? { tile(cell: Int(x.rounded(.down)), Int(z.rounded(.down))) }
    private func tile(cell x: Int, _ z: Int) -> Tile? {
        let n = Self.half
        guard (-n..<n).contains(x), (-n..<n).contains(z) else { return nil }
        return tiles[(z + n) * 2 * n + x + n]
    }
    static func level(_ tile: Tile) -> Float {
        switch tile { case .walk, .soil: return 0; case .road: return -0.12; case .water: return -0.3 }
    }

    /// Lays the tiles, then hangs an uneven block of earth, footings and pipes underneath.
    mutating func ground(_ layout: Layout, walk: (GardenMaterial, Paint), road: (GardenMaterial, Paint), soil: Paint,
                         field: Bool = false, random: inout GardenRandom) {
        self.layout = layout
        let n = Self.half, shore = 4
        let seabed = Self.level(.water) - 0.72
        tiles = []
        for z in -n..<n {
            for x in -n..<n {
                let edgeX = x == -n || x == n - 1, edgeZ = z == -n || z == n - 1
                if edgeX && edgeZ ? random.chance(0.75) : (edgeX || edgeZ) && random.chance(0.2) { tiles.append(nil); continue }
                var kind: Tile = field ? .soil : .walk
                switch layout {
                case .street: if (2...4).contains(z) { kind = .road }
                case .corner: if (2...4).contains(z) || (3...5).contains(x) { kind = .road }
                case .coast: kind = z >= shore ? .water : z >= 2 ? .soil : .walk
                case .square: break
                }
                tiles.append(kind)
            }
        }
        for corner in [0, 2 * n - 1, 2 * n * (2 * n - 1), 4 * n * n - 1] {   // a corner needs both its neighbours
            let along = corner % (2 * n) == 0 ? 1 : -1, across = corner < 2 * n ? 2 * n : -2 * n
            if tiles[corner + along] == nil || tiles[corner + across] == nil { tiles[corner] = nil }
        }
        var depth = [Float]()
        for z in 0...2 * n {
            for x in 0...2 * n {
                let p = SIMD2(Float(x - n), Float(z - n)) / Float(n), r = min(1, simd_length(p) * 0.86)
                let base = min(-0.5, -(0.75 + 3.4 * (1 - r * r) + random.range(-0.35, 0.65)))   // below the kerbs
                // Keep the underside below the water even at the shallow corners.
                depth.append(layout == .coast && z - n >= shore ? min(base, seabed - 0.16) : base)
            }
        }
        func below(_ x: Int, _ z: Int) -> Vec3 { [Float(x), depth[(z + n) * (2 * n + 1) + x + n], Float(z)] }
        let earth = Paint(0.36, 0.26, 0.19)
        for z in -n..<n {
            for x in -n..<n {
                guard let kind = tile(cell: x, z) else { continue }
                let y = Self.level(kind), fx = Float(x), fz = Float(z)
                let (material, paint): (GardenMaterial, Paint)
                switch kind {
                case .walk: (material, paint) = walk
                case .road: (material, paint) = road
                case .soil: (material, paint) = (.soil, soil)
                case .water: (material, paint) = (.water, Paint(0.13, 0.5, 0.58).album(2, 0.2))
                }
                mesh.quad([fx, y, fz + 1], [fx + 1, y, fz + 1], [fx + 1, y, fz], [fx, y, fz], material, paint, normal: [0, 1, 0])
                let a = below(x, z), b = below(x + 1, z), c = below(x + 1, z + 1), d = below(x, z + 1)
                mesh.triangle(a, b, c, .earth, earth.lit(0.8))
                mesh.triangle(a, c, d, .earth, earth.lit(0.72))
                for (nx, nz, p, q) in [(0, 1, d, c), (0, -1, b, a), (1, 0, c, b), (-1, 0, a, d)] {
                    let normal = Vec3(Float(nx), 0, Float(nz)), next = tile(cell: x + nx, z + nz)
                    let bottom: Float = next.map(Self.level) ?? (kind == .water ? seabed : y - 0.34)
                    if bottom < y {
                        // Continue the sea and sandy bank down the cut instead of capping them with pavement.
                        let natural = kind == .water || (layout == .coast && kind == .soil)
                        mesh.quad([p.x, bottom, p.z], [q.x, bottom, q.z], [q.x, y, q.z], [p.x, y, p.z],
                                  natural ? material : .concrete, natural ? paint : Self.cement, normal: normal)
                    }
                    if next == nil {
                        mesh.quad(p, q, [q.x, bottom, q.z], [p.x, bottom, p.z], .earth, earth, normal: normal)
                    }
                }
            }
        }
        for _ in 0..<5 {   // broken pipes
            let s: Float = random.chance(0.5) ? 1 : -1, t = random.range(-4.5, 4.5), y = random.range(-0.95, -0.6), r = random.range(0.1, 0.2)
            let paint = random.chance(0.5) ? Self.rust : Self.cement, out = random.range(6.7, 7.35)
            let alongX = random.chance(0.5)
            // Keep pipe outlets on land, clear of the exposed water column.
            if layout == .coast && (alongX ? t + r * 1.35 >= Float(shore) : s > 0) { continue }
            func point(_ distance: Float) -> Vec3 { alongX ? [s * distance, y, t] : [t, y, s * distance] }
            // Bury the shaft end inside the collar so only one cap faces the camera.
            mesh.rod(point(4), point(out - 0.06), r, .metal, paint)
            mesh.rod(point(out - 0.12), point(out), r * 1.35, .metal, paint.lit(0.8))
        }
        for _ in 0..<3 {
            let x = random.range(-3.5, 3.5), z = random.range(-3.5, 3.5), y = -random.range(4.4, 5.2)
            mesh.rod([x, -2, z], [x, y, z], 0.13, .metal, Self.rust)
            // A wider elbow covers the join without sharing flat faces with the vertical pipe.
            mesh.rod([x - 0.15, y, z], [x + random.range(0.4, 0.9), y, z], 0.15, .metal, Self.rust)
        }
    }

    /// Dashes along the middle of a street.
    mutating func roadMarkings(_ paint: Paint = Paint(0.8, 0.76, 0.62)) {
        for x in stride(from: Float(-6), to: 6, by: 1.5) where tile(x + 0.4, 3.5) == .road {
            mesh.quad([x, -0.11, 3.56], [x + 0.75, -0.11, 3.56], [x + 0.75, -0.11, 3.44], [x, -0.11, 3.44], .court, paint, normal: [0, 1, 0])
        }
        guard layout == .corner else { return }
        for i in 0..<5 {
            let x = 3.15 + Float(i) * 0.58
            mesh.quad([x, -0.11, 1.9], [x + 0.3, -0.11, 1.9], [x + 0.3, -0.11, 1], [x, -0.11, 1], .court, paint, normal: [0, 1, 0])
        }
    }

    // MARK: Buildings

    /// Four walls with windows, footings below and a roof on top. Returns the height of the roof.
    @discardableResult
    mutating func building(_ p: Plot, y: Float = 0, floors: Int, floor h: Float = 1.35, _ s: Style, roof: Roof = .flat,
                           entrance: Entrance = .door, broken: Float = 0, random: inout GardenRandom) -> Float {
        let top = y + Float(floors) * h + 0.2
        mesh.box([p.x0, y, p.z0], [p.x1, top, p.z1], s.wall, s.paint, top: (.roof, Paint(0.33, 0.31, 0.31)))
        solids.append((p, top))
        if y == 0 {
            for (x, z) in [(p.x0 + 0.5, p.z0 + 0.5), (p.x1 - 0.5, p.z0 + 0.5), (p.x0 + 0.5, p.z1 - 0.5), (p.x1 - 0.5, p.z1 - 0.5)] {
                mesh.block([x, -random.range(2.4, 3.9), z], [0.5, 3, 0.5], .concrete, Self.cement.lit(0.8))
            }
        }
        for (corner, turn, width) in [(Vec3(p.x0, y, p.z1), Float(0), p.width), (Vec3(p.x1, y, p.z1), .pi / 2, p.depth),
                                      (Vec3(p.x1, y, p.z0), .pi, p.width), (Vec3(p.x0, y, p.z0), -.pi / 2, p.depth)] {
            var face = WallFace(origin: corner, turn: turn, width: width, height: top - y)
            let count = max(1, Int((width - 0.4) / s.spacing)), step = width / Float(count)
            for f in 0..<floors {
                let v = Float(f) * h + 0.38
                let street = f == 0 && turn == 0
                if street && entrance == .shop {
                    face.openings.append(shopfront(face, h: h, s, random: &random))
                    continue
                }
                for i in 0..<count {
                    let u = (Float(i) + 0.5) * step
                    if street && entrance == .door && i == count / 2 {
                        face.openings.append(door(face, u: u, s))
                    } else {
                        window(face, u: u, v: v, s, boarded: random.chance(broken))
                        face.openings.append([u - s.window.x / 2, v, u + s.window.x / 2, v + s.window.y])
                    }
                }
            }
            walls.append(face)
            if s.ledges {
                // Slightly different heights where ledges cross, at corners and between neighbours.
                let trim = s.trim, up = (turn == 0 || turn == .pi ? 0 : 0.006) + Float(walls.count / 4 % 3) * 0.012
                mesh.at(corner, turn: turn) { m in
                    m.box([-0.06, h + 0.04, 0], [width + 0.06, h + 0.14 + up, 0.07], .stone, trim)
                    m.box([-0.1, top - y - 0.12, 0], [width + 0.1, top - y + 0.08 + up, 0.13], .stone, trim)
                }
            }
        }
        switch roof {
        case .flat:
            let t: Float = 0.12, r = top + 0.26
            for q in [Plot(x0: p.x0, z0: p.z0, x1: p.x1, z1: p.z0 + t), Plot(x0: p.x0, z0: p.z1 - t, x1: p.x1, z1: p.z1),
                      Plot(x0: p.x0, z0: p.z0 + t, x1: p.x0 + t, z1: p.z1 - t), Plot(x0: p.x1 - t, z0: p.z0 + t, x1: p.x1, z1: p.z1 - t)] {
                mesh.box([q.x0, top, q.z0], [q.x1, r, q.z1], s.wall, s.paint.lit(0.92), top: (.stone, s.trim))
            }
            beds.append((p.inset(0.25), top, false))
        case .gable:
            gable(p, y: top, rise: p.depth * 0.42, s.wall, s.paint, cover: s.roof)
        case .sawtooth:
            let n = max(2, Int(p.width / 1.7)), w = p.width / Float(n)
            for i in 0..<n {
                let a = p.x0 + Float(i) * w, b = a + w, r = top + 0.95
                mesh.quad([a, top, p.z1], [a, top, p.z0], [b, r, p.z0], [b, r, p.z1], .corrugated, s.roof, normal: simd_normalize([-0.95, w, 0]))
                mesh.quad([b, top, p.z1], [b, top, p.z0], [b, r, p.z0], [b, r, p.z1], .glass, Paint(0.42, 0.55, 0.58), normal: [1, 0, 0])
                mesh.triangle([a, top, p.z1], [b, top, p.z1], [b, r, p.z1], s.wall, s.paint)
                mesh.triangle([b, top, p.z0], [a, top, p.z0], [b, r, p.z0], s.wall, s.paint)
            }
        }
        return top
    }

    /// Ridge runs along x.
    mutating func gable(_ p: Plot, y: Float, rise: Float, _ material: GardenMaterial, _ paint: Paint, cover: Paint) {
        let o: Float = 0.22, z = p.middle.y, drop = rise * o / (p.depth / 2)
        for s: Float in [-1, 1] {
            let e = z + s * (p.depth / 2 + o)
            let a = Vec3(p.x0 - o, y - drop, e), b = Vec3(p.x1 + o, y - drop, e), c = Vec3(p.x1 + o, y + rise, z), d = Vec3(p.x0 - o, y + rise, z)
            let n = simd_normalize(Vec3(0, p.depth / 2, s * rise)), t = n * 0.1
            mesh.quad(a + t, b + t, c + t, d + t, .roof, cover, normal: n)
            mesh.quad(a, b, b + t, a + t, .wood, cover.lit(0.7), normal: [0, 0, s])
            mesh.quad(b, c, c + t, b + t, .wood, cover.lit(0.7), normal: [1, 0, 0])
            mesh.quad(a, d, d + t, a + t, .wood, cover.lit(0.7), normal: [-1, 0, 0])
        }
        mesh.triangle([p.x1, y, p.z1], [p.x1, y, p.z0], [p.x1, y + rise, z], material, paint)
        mesh.triangle([p.x0, y, p.z0], [p.x0, y, p.z1], [p.x0, y + rise, z], material, paint)
    }

    private mutating func window(_ w: WallFace, u: Float, v: Float, _ s: Style, boarded: Bool) {
        let (a, b) = (s.window.x / 2, s.window.y)
        mesh.at(w.origin, turn: w.turn) { m in
            m.box([u - a - 0.06, v - 0.05, -0.02], [u + a + 0.06, v + b + 0.06, 0.04], .plain, s.trim)
            m.quad([u - a, v, 0.05], [u + a, v, 0.05], [u + a, v + b, 0.05], [u - a, v + b, 0.05], boarded ? .wood : .glass,
                   boarded ? Site.timber : Paint(0.25, 0.34, 0.4), normal: [0, 0, 1])
            if s.ledges { m.box([u - a - 0.1, v - 0.12, 0], [u + a + 0.1, v - 0.04, 0.13], .stone, s.trim) }
        }
    }

    private mutating func door(_ w: WallFace, u: Float, _ s: Style) -> SIMD4<Float> {
        mesh.at(w.origin, turn: w.turn) { m in
            m.box([u - 0.4, 0, -0.02], [u + 0.4, 1.12, 0.07], .stone, s.trim)
            m.box([u - 0.29, 0.1, 0], [u + 0.29, 1, 0.1], .wood, Paint(0.3, 0.2, 0.16).album(0, 0.55))
            m.box([u - 0.5, 0, 0], [u + 0.5, 0.1, 0.36], .stone, s.trim.lit(0.85))
            m.box([u - 0.5, 1.12, 0], [u + 0.5, 1.2, 0.3], .stone, s.trim)
        }
        return [u - 0.5, 0, u + 0.5, 1.25]
    }

    private mutating func shopfront(_ w: WallFace, h: Float, _ s: Style, random: inout GardenRandom) -> SIMD4<Float> {
        let width = w.width, accent = random.int(0...2), stripes = max(4, Int(width / 0.42))
        mesh.at(w.origin, turn: w.turn) { m in
            m.box([0.16, 0, -0.02], [width - 0.16, h - 0.04, 0.05], .wood, Paint(0.3, 0.24, 0.2).album(accent, 0.45))
            let doorAt = width * 0.72
            m.quad([0.32, 0.32, 0.06], [doorAt - 0.4, 0.32, 0.06], [doorAt - 0.4, h - 0.3, 0.06], [0.32, h - 0.3, 0.06], .glass, Paint(0.45, 0.42, 0.34), normal: [0, 0, 1])
            m.box([doorAt - 0.26, 0.04, 0], [doorAt + 0.26, 1, 0.08], .wood, Site.timber)
            m.quad([doorAt - 0.17, 0.4, 0.09], [doorAt + 0.17, 0.4, 0.09], [doorAt + 0.17, 0.9, 0.09], [doorAt - 0.17, 0.9, 0.09], .glass, Paint(0.45, 0.42, 0.34), normal: [0, 0, 1])
            for i in 0..<stripes {   // striped awning
                let a = 0.1 + (width - 0.2) * Float(i) / Float(stripes), b = 0.1 + (width - 0.2) * Float(i + 1) / Float(stripes)
                let paint = i % 2 == 0 ? Site.pale : Paint(0.62, 0.3, 0.26).album(accent, 0.75)
                m.quad([a, h - 0.32, 0.78], [b, h - 0.32, 0.78], [b, h + 0.03, 0.06], [a, h + 0.03, 0.06], .plain, paint, normal: [0, 0.9, 0.42])
                m.quad([a, h - 0.45, 0.78], [b, h - 0.45, 0.78], [b, h - 0.32, 0.78], [a, h - 0.32, 0.78], .plain, paint.lit(0.9), normal: [0, 0, 1])
            }
        }
        return [0.1, 0, width - 0.1, h + 0.05]
    }

    // MARK: Landmarks

    /// Landings, rails and ladders over the left or right part of a front wall.
    mutating func fireEscape(_ p: Plot, floors: Int, floor h: Float, right side: Bool) {
        let w: Float = min(2.1, p.width * 0.48), x0 = side ? p.x1 - w - 0.25 : p.x0 + 0.25, x1 = x0 + w, z = p.z1, d: Float = 0.62
        for f in 1..<floors {
            let y = Float(f) * h + 0.26
            for i in 0..<5 {
                let s = z + 0.06 + Float(i) * 0.12
                mesh.box([x0, y, s], [x1, y + 0.05, s + 0.08], .metal, Self.iron)
            }
            for r: Float in [0.24, 0.48] {
                mesh.box([x0, y + r, z + d], [x1, y + r + 0.035, z + d + 0.035], .metal, Self.iron)
                mesh.box([x0, y + r, z], [x0 + 0.035, y + r + 0.035, z + d], .metal, Self.iron)
                mesh.box([x1 - 0.035, y + r, z], [x1, y + r + 0.035, z + d], .metal, Self.iron)
            }
            for i in 0...6 {
                let x = x0 + (w - 0.03) * Float(i) / 6
                mesh.box([x, y, z + d], [x + 0.03, y + 0.5, z + d + 0.03], .metal, Self.iron)
            }
            // Every rail and upright is something to climb.
            cables.append([[x0, y + 0.5, z + d + 0.04], [x1, y + 0.5, z + d + 0.04]])
            cables.append([[x1, y + 0.06, z + d + 0.05], [x0, y + 0.06, z + d + 0.05]])
            for x in [x0, x1] { cables.append([[x, y - h * 0.96, z + d + 0.02], [x, y + 0.5, z + d + 0.02], [x, y + 0.5, z]]) }
            guard f > 1 || h < 1.3 else { continue }
            let flip = f % 2 == 0, a = flip ? x0 + 0.3 : x1 - 0.3, b = flip ? x1 - 0.5 : x0 + 0.5
            for s: Float in [0.2, 0.46] { mesh.rod([a, y - h + 0.05, z + s], [b, y, z + s], 0.022, sides: 4, .metal, Self.iron) }
            for i in 1..<8 {
                let t = Float(i) / 8, q = Vec3(a + (b - a) * t, y - h + 0.05 + (h - 0.05) * t, z + 0.33)
                mesh.block(q, [0.12, 0.025, 0.28], .metal, Self.iron)
            }
        }
        let y = h + 0.26   // the drop ladder
        for s: Float in [0, 0.26] { mesh.rod([x1 - 0.55 + s, 0.55, z + d - 0.05], [x1 - 0.55 + s, y, z + d - 0.05], 0.018, sides: 4, .metal, Self.iron) }
        for i in 0..<5 { mesh.block([x1 - 0.42, 0.62 + Float(i) * 0.2, z + d - 0.05], [0.26, 0.025, 0.025], .metal, Self.iron) }
    }

    mutating func waterTower(_ x: Float, _ y: Float, _ z: Float, size s: Float = 1, paint: Paint = timber) {
        let leg = 1.05 * s, r = 0.72 * s, spread = 0.5 * s
        var feet: [Vec3] = []
        for (a, b) in [(-spread, -spread), (spread, -spread), (spread, spread), (-spread, spread)] {
            feet.append([x + a, y, z + b])
            mesh.rod([x + a * 1.15, y, z + b * 1.15], [x + a, y + leg, z + b], 0.05 * s, sides: 4, .metal, Self.iron)
        }
        for i in 0..<4 {
            let a = feet[i], b = feet[(i + 1) % 4]
            mesh.rod(a + [0, 0.1, 0], b + [0, leg * 0.92, 0], 0.02, sides: 4, .metal, Self.iron)
            mesh.rod(b + [0, 0.1, 0], a + [0, leg * 0.92, 0], 0.02, sides: 4, .metal, Self.iron)
        }
        mesh.block([x, y + leg, z], [1.35 * s, 0.09, 1.35 * s], .wood, Self.timber.lit(0.7))
        let base = y + leg + 0.09, tall = 1.3 * s
        mesh.rod([x, base, z], [x, base + tall, z], r, r * 0.95, sides: 12, .wood, paint)
        for t: Float in [0.15, 0.5, 0.85] { mesh.rod([x, base + tall * t, z], [x, base + tall * t + 0.05, z], r * 1.03, sides: 12, .metal, Self.iron, caps: false) }
        mesh.rod([x, base + tall, z], [x, base + tall + 0.55 * s, z], r * 1.12, 0.02, sides: 12, .roof, Paint(0.32, 0.25, 0.23))
        cables.append([[x + spread, y, z + spread], [x + spread * 0.9, base, z + spread * 0.9], [x + r * 0.75, base + tall * 0.7, z + r * 0.75]])
        solids.append((Plot(x0: x - r, z0: z - r, x1: x + r, z1: z + r), y + leg))
    }

    mutating func smokestack(_ x: Float, _ z: Float, height: Float, radius r: Float, _ material: GardenMaterial, _ paint: Paint) {
        mesh.block([x, 0, z], [r * 2.7, 0.8, r * 2.7], material, paint.lit(0.85))
        // The stack ends inside its collar, so only one top faces the camera.
        mesh.rod([x, 0.8, z], [x, height - 0.05, z], r, r * 0.72, sides: 10, material, paint)
        mesh.rod([x, height - 0.35, z], [x, height, z], r * 0.88, sides: 10, .stone, paint.lit(0.7))
        mesh.rod([x, height * 0.7, z], [x, height * 0.7 + 0.3, z], r * 0.85, sides: 10, .plaster, Self.pale.album(0, 0.6), caps: false)
        solids.append((Plot(x0: x - r, z0: z - r, x1: x + r, z1: z + r), height * 0.6))
        cables.append((0...8).map { i in
            let t = Float(i) / 8, a = t * 3.4
            return [x + cos(a) * r * 1.05, t * height * 0.62, z + sin(a) * r * 1.05]
        })
    }

    mutating func neonSign(_ w: WallFace, u: Float, v: Float, size: SIMD2<Float>, accent: Int, random: inout GardenRandom) {
        let bars = max(2, Int(size.y / 0.42)), hollow = random.chance(0.5)
        mesh.at(w.origin, turn: w.turn) { m in
            m.box([u, v, 0.1], [u + size.x, v + size.y, 0.24], .plain, Site.dark)
            let paint = Paint(0.9, 0.9, 0.9).album(accent, 0.9)
            for i in 0..<bars {
                let y = v + (Float(i) + 0.2) * size.y / Float(bars), h = 0.6 * size.y / Float(bars), x = u + size.x * 0.18, k = size.x * 0.64
                if hollow && i % 2 == 0 {
                    m.box([x, y, 0.24], [x + k, y + 0.06, 0.28], .neon, paint)
                    m.box([x, y + h - 0.06, 0.24], [x + k, y + h, 0.28], .neon, paint)
                    m.box([x, y + 0.06, 0.24], [x + 0.06, y + h - 0.06, 0.28], .neon, paint)
                } else {
                    m.box([x, y, 0.24], [x + k, y + h, 0.28], .neon, i % 3 == 1 ? paint.lit(0.8) : paint)
                }
            }
        }
        glows.append((w.origin + w.right * (u + size.x / 2) + [0, v + size.y / 2, 0] + w.normal * 0.4, max(size.x, size.y) * 0.9, Paint(1, 1, 1).album(accent, 0.9)))
    }

    /// A lit panel on a frame, standing on a roof.
    mutating func billboard(_ x: Float, _ y: Float, _ z: Float, width w: Float, random: inout GardenRandom) {
        for s in [-w * 0.35, w * 0.35] { mesh.rod([x + s, y, z], [x + s, y + 1.9, z], 0.05, sides: 4, .metal, Self.iron) }
        mesh.box([x - w / 2, y + 0.6, z - 0.06], [x + w / 2, y + 1.95, z + 0.06], .plain, Self.dark)
        let first = random.int(0...2), n = 7
        for side: Float in [-0.09, 0.07] {
            for i in 0..<n {   // bars of different heights, like a level meter
                let a = x - w / 2 + 0.12 + (w - 0.24) * Float(i) / Float(n), h = random.range(0.25, 1.1)
                mesh.box([a, y + 0.72, z + side], [a + (w - 0.24) / Float(n) * 0.72, y + 0.72 + h, z + side + 0.02], .neon, Paint(0.9, 0.9, 0.9).album((first + i / 3) % 3, 0.92))
            }
        }
        glows.append(([x, y + 1.2, z + 0.4], w * 0.9, Paint(1, 1, 1).album(first, 0.9)))
    }

    /// Semicircular arches side by side, standing along x (or along z when turned).
    mutating func arcade(_ start: Vec3, turn: Float, count: Int, span: Float, height: Float, _ paint: Paint) {
        let post: Float = 0.42, thick: Float = 0.5, r = (span - post) / 2, spring = height - r - 0.35
        mesh.at(start, turn: turn) { m in
            for i in 0...count {
                let x = Float(i) * span
                m.box([x - post / 2, 0, -thick / 2], [x + post / 2, spring, thick / 2], .stone, paint)
                m.box([x - post * 0.68, 0, -thick * 0.64], [x + post * 0.68, 0.22, thick * 0.64], .stone, paint.lit(0.85))
                m.box([x - post * 0.65, spring - 0.12, -thick * 0.6], [x + post * 0.65, spring, thick * 0.6], .stone, paint.lit(1.08))
            }
            for i in 0..<count {
                let c = (Float(i) + 0.5) * span
                for k in 0..<8 {
                    let a = Float(k) / 8 * .pi, b = Float(k + 1) / 8 * .pi
                    let p = Vec3(c - cos(a) * r, spring + sin(a) * r, 0), q = Vec3(c - cos(b) * r, spring + sin(b) * r, 0), up = height - 0.2
                    let h = Vec3(0, 0, thick / 2)
                    m.quad(p + h, q + h, [q.x, up, h.z], [p.x, up, h.z], .stone, paint, normal: [0, 0, 1])
                    m.quad(p - h, q - h, [q.x, up, -h.z], [p.x, up, -h.z], .stone, paint, normal: [0, 0, -1])
                    m.quad(p + h, p - h, q - h, q + h, .stone, paint.lit(0.8), normal: simd_normalize(Vec3(cos((a + b) / 2), -sin((a + b) / 2), 0)))
                }
            }
            for i in 0...count {
                let x = Float(i) * span
                m.box([x - post / 2, spring, -thick / 2], [x + post / 2, height - 0.2, thick / 2], .stone, paint)
            }
            m.box([-post * 0.7, height - 0.2, -thick * 0.68], [Float(count) * span + post * 0.7, height, thick * 0.68], .stone, paint.lit(1.08))
        }
        // Climbers use the posts and the ledge.
        let along = Vec3(cos(turn), 0, -sin(turn)), out = Vec3(sin(turn), 0, cos(turn))
        for i in 0...count {
            let onward: Float = i < count ? 1 : -1   // the last one turns back
            let foot = start + along * (Float(i) * span)
            let half = post * 0.7, across = thick * 0.6
            let corners = [foot + along * half + out * across, foot - along * half - out * across]
            solids.append((Plot(x0: min(corners[0].x, corners[1].x), z0: min(corners[0].z, corners[1].z),
                                x1: max(corners[0].x, corners[1].x), z1: max(corners[0].z, corners[1].z)), height * 0.7))
            for s: Float in [-1, 1] {
                cables.append([foot + out * (s * 0.28), foot + out * (s * 0.28) + [0, spring, 0], foot + out * (s * 0.36) + [0, height, 0],
                               foot + out * (s * 0.36) + along * (span * 0.8 * onward) + [0, height + 0.02, 0]])
            }
        }
    }

    mutating func fountain(_ x: Float, _ z: Float, radius r: Float, _ paint: Paint) {
        mesh.rod([x, 0, z], [x, 0.42, z], r, sides: 12, .stone, paint)
        mesh.rod([x, 0.4, z], [x, 0.44, z], r * 0.86, sides: 12, .water, Paint(0.25, 0.5, 0.55).album(2, 0.2))
        mesh.rod([x, 0.4, z], [x, 1.1, z], 0.2, 0.14, sides: 8, .stone, paint)
        mesh.rod([x, 1.05, z], [x, 1.25, z], 0.18, r * 0.52, sides: 12, .stone, paint)
        mesh.rod([x, 1.24, z], [x, 1.28, z], r * 0.46, sides: 12, .water, Paint(0.25, 0.5, 0.55).album(2, 0.2))
        mesh.rod([x, 1.25, z], [x, 1.8, z], 0.1, 0.05, sides: 8, .stone, paint)
        solids.append((Plot(x0: x - r, z0: z - r, x1: x + r, z1: z + r), 0.5))
        cables.append((0...8).map { [x + cos(Float($0) * 0.5) * r * 1.02, 0.44, z + sin(Float($0) * 0.5) * r * 1.02] })
    }

    mutating func pool(_ p: Plot, rim: Paint) {
        mesh.box([p.x0, -0.05, p.z0], [p.x1, 0.14, p.z1], .concrete, rim)
        let q = p.inset(0.2)
        mesh.quad([q.x0, 0.15, q.z1], [q.x1, 0.15, q.z1], [q.x1, 0.15, q.z0], [q.x0, 0.15, q.z0], .water, Paint(0.12, 0.42, 0.46).album(2, 0.2), normal: [0, 1, 0])
        solids.append((p, 0.15))
        ponds.append((q, 0.15))
    }
    var ponds: [(plot: Plot, y: Float)] = []

    /// A free-standing wall with a broken top.
    mutating func ruin(_ a: SIMD2<Float>, along x: Bool, length: Float, height: Float, _ material: GardenMaterial, _ paint: Paint, random: inout GardenRandom) {
        let n = max(2, Int(length / 0.7)), step = length / Float(n), t: Float = 0.36
        var lowest = height
        for i in 0..<n {
            let h = height * random.range(0.42, 1), s = Float(i) * step
            lowest = min(lowest, h)
            let p = x ? Plot(x0: a.x + s, z0: a.y, x1: a.x + s + step, z1: a.y + t) : Plot(x0: a.x, z0: a.y + s, x1: a.x + t, z1: a.y + s + step)
            mesh.box([p.x0, 0, p.z0], [p.x1, h, p.z1], material, paint)
            if random.chance(0.4) { mesh.rod([p.middle.x, h, p.middle.y], [p.middle.x + 0.08, h + 0.35, p.middle.y], 0.02, sides: 4, .metal, Self.rust) }
        }
        let p = x ? Plot(x0: a.x, z0: a.y, x1: a.x + length, z1: a.y + t) : Plot(x0: a.x, z0: a.y, x1: a.x + t, z1: a.y + length)
        solids.append((p, height * 0.7))
        walls.append(WallFace(origin: x ? [p.x0, 0, p.z1] : [p.x1, 0, p.z1], turn: x ? 0 : .pi / 2, width: length, height: lowest))
        walls.append(WallFace(origin: x ? [p.x1, 0, p.z0] : [p.x0, 0, p.z0], turn: x ? .pi : -.pi / 2, width: length, height: lowest))
    }

    // MARK: Street furniture

    mutating func wire(_ a: Vec3, _ b: Vec3, sag: Float = 0.45, planted: Bool = true, bulbs: Bool = false) {
        let points = (0...10).map { i -> Vec3 in
            let t = Float(i) / 10
            return a + (b - a) * t - [0, sag * 4 * t * (1 - t), 0]
        }
        for i in 0..<10 { mesh.rod(points[i], points[i + 1], 0.016, sides: 4, .plain, Self.dark, caps: false) }
        if bulbs {
            for p in points.dropFirst().dropLast() {
                mesh.block(p - [0, 0.12, 0], [0.09, 0.11, 0.09], .lamp, Self.warm)
                glows.append((p - [0, 0.07, 0], 0.35, Self.warm))
            }
        }
        if planted { cables.append(points) }
    }

    /// Returns the ends of the crossbar.
    @discardableResult
    mutating func pole(_ x: Float, _ z: Float, height h: Float = 4.2) -> (Vec3, Vec3) {
        mesh.rod([x, 0, z], [x, h, z], 0.075, 0.055, .wood, Self.timber.lit(0.8))
        mesh.block([x, h - 0.4, z], [0.08, 0.09, 1], .wood, Self.timber.lit(0.7))
        mesh.rod([x + 0.14, h - 1.05, z], [x + 0.14, h - 0.62, z], 0.12, .metal, Self.cement)
        for s: Float in [-0.42, 0.42] { mesh.block([x, h - 0.31, z + s], [0.06, 0.1, 0.06], .plain, Self.pale) }
        cables.append([[x + 0.08, 0, z], [x + 0.07, h * 0.75, z]])
        return ([x, h - 0.22, z - 0.42], [x, h - 0.22, z + 0.42])
    }

    mutating func lamp(_ x: Float, _ z: Float) {
        mesh.rod([x, 0, z], [x, 0.3, z], 0.12, 0.07, .metal, Self.iron)
        mesh.rod([x, 0.3, z], [x, 2, z], 0.045, .metal, Self.iron)
        mesh.block([x, 2, z], [0.24, 0.05, 0.24], .metal, Self.iron)
        mesh.block([x, 2.05, z], [0.18, 0.26, 0.18], .lamp, Self.warm)
        mesh.rod([x, 2.31, z], [x, 2.45, z], 0.18, 0.02, sides: 4, .metal, Self.iron)
        glows.append(([x, 2.18, z], 1.1, Self.warm))
    }

    mutating func bench(_ x: Float, _ z: Float, turn: Float = 0) {
        mesh.at([x, 0, z], turn: turn) { m in
            for i in 0..<3 { m.box([-0.6, 0.32, -0.2 + Float(i) * 0.14], [0.6, 0.37, -0.09 + Float(i) * 0.14], .wood, Site.timber) }
            for i in 0..<2 { m.box([-0.6, 0.48 + Float(i) * 0.15, -0.26], [0.6, 0.58 + Float(i) * 0.15, -0.22], .wood, Site.timber) }
            for s: Float in [-0.5, 0.45] {
                m.box([s, 0, -0.22], [s + 0.05, 0.32, 0.18], .metal, Site.iron)
                m.box([s, 0.32, -0.28], [s + 0.05, 0.72, -0.235], .metal, Site.iron)
            }
        }
    }

    mutating func bicycle(_ x: Float, _ z: Float, turn: Float = 0, accent: Int = 0) {
        let paint = Paint(0.5, 0.3, 0.3).album(accent, 0.8)
        mesh.at([x, 0, z], turn: turn, lean: -0.16) { m in
            for c: Float in [-0.36, 0.36] {
                for i in 0..<10 {
                    let a = Float(i) / 10 * 2 * .pi, b = Float(i + 1) / 10 * 2 * .pi
                    m.rod([c + cos(a) * 0.25, 0.27 + sin(a) * 0.25, 0], [c + cos(b) * 0.25, 0.27 + sin(b) * 0.25, 0], 0.022, sides: 4, .plain, Site.dark, caps: false)
                }
                for i in 0..<3 {
                    let a = Float(i) / 3 * .pi
                    m.rod([c - cos(a) * 0.24, 0.27 - sin(a) * 0.24, 0], [c + cos(a) * 0.24, 0.27 + sin(a) * 0.24, 0], 0.007, sides: 4, .plain, Site.pale, caps: false)
                }
            }
            let bars: [(Vec3, Vec3)] = [([-0.36, 0.27, 0], [-0.12, 0.6, 0]), ([-0.36, 0.27, 0], [-0.02, 0.27, 0]), ([-0.02, 0.27, 0], [-0.14, 0.68, 0]),
                                        ([-0.02, 0.27, 0], [0.25, 0.6, 0]), ([-0.12, 0.6, 0], [0.25, 0.6, 0]), ([0.36, 0.27, 0], [0.22, 0.76, 0])]
            for (a, b) in bars { m.rod(a, b, 0.022, sides: 4, .plain, paint) }
            m.box([-0.24, 0.67, -0.05], [-0.04, 0.72, 0.05], .plain, Site.timber)
            m.rod([0.2, 0.76, -0.2], [0.2, 0.76, 0.2], 0.018, sides: 4, .plain, Site.iron)
            m.box([0.27, 0.56, -0.12], [0.47, 0.73, 0.12], .wood, Site.timber.lit(1.3))
        }
    }

    mutating func railing(_ a: Vec3, _ b: Vec3, height: Float = 0.62, _ paint: Paint = iron, wood: Bool = false) {
        let n = max(2, Int(simd_distance(a, b) / (wood ? 0.24 : 0.3))), up = Vec3(0, height, 0), material: GardenMaterial = wood ? .wood : .metal
        for i in 0...n {
            let p = a + (b - a) * Float(i) / Float(n)
            if wood { mesh.block(p, [0.11, height + 0.08, 0.11], material, paint) } else { mesh.rod(p, p + up, 0.02, sides: 4, material, paint) }
        }
        for t: Float in wood ? [0.35, 0.75] : [0.2, 1] { mesh.rod(a + up * t, b + up * t, wood ? 0.04 : 0.025, sides: 4, material, paint) }
        cables.append([a + up, b + up])
    }

    mutating func planter(_ x: Float, _ z: Float, y: Float = 0, w: Float = 1.1, d: Float = 0.5, _ paint: Paint = timber, _ material: GardenMaterial = .wood) {
        mesh.box([x - w / 2, y, z - d / 2], [x + w / 2, y + 0.34, z + d / 2], material, paint, top: (.soil, Paint(0.24, 0.18, 0.14)))
        beds.append((Plot(x0: x - w / 2 + 0.05, z0: z - d / 2 + 0.05, x1: x + w / 2 - 0.05, z1: z + d / 2 - 0.05), y + 0.34, true))
        solids.append((Plot(x0: x - w / 2, z0: z - d / 2, x1: x + w / 2, z1: z + d / 2), y + 0.3))
    }

    mutating func hydrant(_ x: Float, _ z: Float) {
        let paint = Paint(0.72, 0.2, 0.15)
        mesh.rod([x, 0, z], [x, 0.42, z], 0.1, .plain, paint)
        mesh.rod([x, 0.42, z], [x, 0.54, z], 0.12, 0.04, .plain, paint)
        mesh.rod([x - 0.17, 0.3, z], [x + 0.17, 0.3, z], 0.05, .plain, paint.lit(0.8))
    }

    mutating func drum(_ x: Float, _ z: Float, y: Float = 0, _ paint: Paint = rust, r: Float = 0.24, h: Float = 0.62) {
        mesh.rod([x, y, z], [x, y + h, z], r, sides: 9, .metal, paint)
        mesh.rod([x, y + h, z], [x, y + h + 0.04, z], r * 1.08, sides: 9, .metal, paint.lit(0.75))
    }

    mutating func crate(_ x: Float, _ z: Float, y: Float = 0, size s: Float = 0.5, turn: Float = 0) {
        mesh.at([x, y, z], turn: turn) { $0.block(.zero, [s, s, s], .wood, Site.timber.lit(1.15)) }
    }

    /// The front faces +x before turning.
    mutating func truck(_ x: Float, _ z: Float, y: Float = 0, turn: Float, pickup: Bool, _ paint: Paint) {
        mesh.at([x, y, z], turn: turn) { m in
            m.box([-1.1, 0.24, -0.45], [1.1, 0.56, 0.45], .metal, paint)
            m.box([-0.15, 0.56, -0.4], [0.5, 0.98, 0.4], .metal, paint)
            m.box([-0.11, 0.62, -0.41], [0.46, 0.9, 0.41], .glass, Paint(0.25, 0.32, 0.36))
            m.box([0.49, 0.62, -0.34], [0.515, 0.9, 0.34], .glass, Paint(0.25, 0.32, 0.36))
            if pickup {
                for s: Float in [-0.45, 0.39] { m.box([-1.1, 0.56, s], [-0.15, 0.76, s + 0.06], .metal, paint) }
                m.box([-1.095, 0.56, -0.44], [-1.04, 0.75, 0.44], .metal, paint)
            } else {
                m.box([-0.85, 0.56, -0.4], [-0.15, 0.92, 0.4], .metal, paint)
            }
            for s: Float in [-0.34, 0.22] { m.box([1.09, 0.36, s], [1.13, 0.48, s + 0.12], .lamp, Site.warm) }
            for (a, b): (Float, Float) in [(-0.7, -0.47), (-0.7, 0.33), (0.72, -0.47), (0.72, 0.33)] {
                m.rod([a, 0.22, b], [a, 0.22, b + 0.14], 0.22, sides: 9, .plain, Site.dark)
            }
        }
        solids.append((Plot(x0: x - 0.9, z0: z - 0.5, x1: x + 0.9, z1: z + 0.5), y + 0.6))
        if pickup { pots.append(([x - 0.6 * cos(turn), y + 0.62, z + 0.6 * sin(turn)], 0.42)) }
    }

    mutating func cafeTable(_ x: Float, _ z: Float, accent: Int, umbrella: Bool) {
        mesh.rod([x, 0, z], [x, 0.44, z], 0.03, .metal, Self.iron)
        mesh.rod([x, 0.44, z], [x, 0.48, z], 0.29, sides: 9, .plain, Self.pale)
        for s: Float in [-1, 1] {
            mesh.block([x + s * 0.48, 0.25, z], [0.25, 0.04, 0.25], .wood, Self.timber)
            mesh.block([x + s * 0.59, 0.25, z], [0.04, 0.34, 0.25], .wood, Self.timber)
            for (a, b): (Float, Float) in [(-0.1, -0.1), (0.1, 0.1), (-0.1, 0.1), (0.1, -0.1)] { mesh.block([x + s * 0.48 + a, 0, z + b], [0.025, 0.25, 0.025], .metal, Self.iron) }
        }
        guard umbrella else { return }
        mesh.rod([x, 0.48, z], [x, 1.45, z], 0.025, .wood, Self.timber)
        mesh.rod([x, 1.2, z], [x, 1.52, z], 0.78, 0.02, sides: 8, .plain, Self.pale.album(accent, 0.7))
    }

    mutating func rails(z: Float) {
        for x in stride(from: Float(-6.8), to: 6.8, by: 0.55) where tile(x + 0.1, z) != nil {
            mesh.box([x, -0.13, z - 0.8], [x + 0.24, -0.06, z + 0.8], .wood, Self.timber.lit(0.6))
        }
        for s: Float in [-0.5, 0.5] {
            for x in -6..<6 { mesh.box([Float(x), -0.06, z + s - 0.035], [Float(x) + 1, 0.03, z + s + 0.035], .metal, Self.rust) }
            cables.append([[-5.5, 0.02, z + s], [5.5, 0.02, z + s]])
        }
    }

    /// A basket on a bracket. Plants spill out of it later.
    mutating func basket(_ p: Vec3) {
        mesh.rod(p + [0, 0.42, 0], p + [0, 0.1, 0], 0.01, sides: 4, .plain, Self.iron)
        mesh.rod(p, p + [0, 0.15, 0], 0.09, 0.17, sides: 7, .wood, Self.timber.lit(0.8))
        pots.append((p + [0, 0.17, 0], 0.26))
    }
}
