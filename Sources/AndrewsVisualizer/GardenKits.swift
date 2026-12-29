import simd

/// Which plants a neighbourhood grows.
struct Flora {
    var leaf: [Vec3]
    var grass: Vec3
    var flowers: [Paint]
    var moss: Vec3
    var vines: Float = 1       // how much climbs the walls
    var meadow: Float = 1      // grass and flowers on the ground
    var ferns: Float = 0
    var sunflowers = false
    var glow: Float = 0        // plants that shine at night
    var clusters: Float = 0.3  // blossom on the vines
}

/// Sky and light that suit a neighbourhood, before the album colours are mixed in.
struct Mood {
    var skyTop: Vec3 = [0.42, 0.62, 0.8]
    var skyLow: Vec3 = [0.97, 0.84, 0.7]
    var sun: Vec3 = [1.0, 0.89, 0.72]
    var night: Float = 0
}

/// The shared neighbourhoods. `look` comes from the album, so its songs share materials and colours.
/// `plan` and `props` come from the track and arrange the buildings and the smaller things.
enum GardenKits {
    static func build(_ place: GardenSetting, _ s: inout Site, look: inout GardenRandom, plan: inout GardenRandom, props: inout GardenRandom) {
        switch place {
        case .penthouse, .lounge, .villa: terrace(place, &s, &look, &plan, &props)
        case .brownstone: brownstone(&s, &look, &plan, &props)
        case .neon: neon(&s, &look, &plan, &props)
        case .railway: railway(&s, &look, &plan, &props)
        case .arcade: arcade(&s, &look, &plan, &props)
        case .court: court(&s, &look, &plan, &props)
        case .cafe: cafe(&s, &look, &plan, &props)
        case .pond: pond(&s, &look, &plan, &props)
        case .foundry: foundry(&s, &look, &plan, &props)
        case .coast: coast(&s, &look, &plan, &props)
        case .farm: farm(&s, &look, &plan, &props)
        case .town: town(&s, &look, &plan, &props)
        }
    }

    static func flora(_ place: GardenSetting) -> Flora {
        let ivy: [Vec3] = [[0.2, 0.42, 0.16], [0.28, 0.5, 0.2], [0.16, 0.35, 0.17]]
        let white = Paint(0.96, 0.93, 0.88), moss = Vec3(0.3, 0.44, 0.16)
        switch place {
        case .brownstone, .penthouse, .lounge:
            return Flora(leaf: ivy, grass: [0.38, 0.53, 0.2], flowers: [Paint(0.96, 0.6, 0.25).album(0, 0.5), Paint(0.95, 0.42, 0.3).album(1, 0.5), white], moss: moss, vines: 1.15)
        case .neon:
            return Flora(leaf: [[0.1, 0.42, 0.36], [0.14, 0.5, 0.42], [0.16, 0.34, 0.4]], grass: [0.16, 0.52, 0.42],
                         flowers: [Paint(0.6, 0.95, 0.95).album(0, 0.7), Paint(0.95, 0.5, 0.95).album(1, 0.7), Paint(0.7, 0.8, 1).album(2, 0.7)],
                         moss: [0.12, 0.52, 0.4], vines: 0.85, meadow: 0.8, ferns: 0.35, glow: 1)
        case .railway:
            return Flora(leaf: [[0.32, 0.44, 0.16], [0.4, 0.47, 0.18], [0.24, 0.36, 0.14]], grass: [0.6, 0.56, 0.25],
                         flowers: [Paint(0.9, 0.75, 0.25).album(0, 0.4), white, Paint(0.75, 0.35, 0.5).album(1, 0.5)], moss: [0.4, 0.44, 0.16], vines: 1.2, meadow: 1.6, clusters: 0.1)
        case .arcade:
            return Flora(leaf: [[0.25, 0.42, 0.2], [0.32, 0.5, 0.25], [0.2, 0.36, 0.2]], grass: [0.36, 0.52, 0.24],
                         flowers: [Paint(0.68, 0.52, 0.9).album(2, 0.35), Paint(0.95, 0.55, 0.65).album(0, 0.4), white], moss: moss, vines: 1.1, meadow: 0.8, clusters: 0.85)
        case .court:
            return Flora(leaf: ivy, grass: [0.42, 0.55, 0.2], flowers: [Paint(0.98, 0.8, 0.2).album(1, 0.45), Paint(0.9, 0.4, 0.6).album(0, 0.6), white], moss: moss, vines: 0.8, meadow: 1.15)
        case .cafe:
            return Flora(leaf: [[0.3, 0.52, 0.22], [0.38, 0.58, 0.26], [0.22, 0.42, 0.2]], grass: [0.45, 0.6, 0.25],
                         flowers: [Paint(0.95, 0.5, 0.55).album(0, 0.5), Paint(0.98, 0.82, 0.35).album(1, 0.4), Paint(0.55, 0.6, 0.95).album(2, 0.5), white], moss: moss, vines: 0.8, meadow: 1.5, clusters: 0.45)
        case .pond:
            return Flora(leaf: [[0.2, 0.42, 0.28], [0.28, 0.5, 0.32], [0.16, 0.34, 0.26]], grass: [0.32, 0.5, 0.3],
                         flowers: [white, Paint(0.85, 0.75, 0.95).album(2, 0.4)], moss: [0.27, 0.47, 0.22], vines: 0.75, meadow: 0.7, ferns: 1, clusters: 0.12)
        case .foundry:
            return Flora(leaf: [[0.15, 0.24, 0.16], [0.2, 0.28, 0.17], [0.24, 0.16, 0.18]], grass: [0.3, 0.32, 0.2],
                         flowers: [Paint(0.75, 0.05, 0.12), Paint(0.6, 0.03, 0.1), Paint(0.85, 0.15, 0.15).album(0, 0.3)], moss: [0.24, 0.3, 0.14], vines: 1.1, meadow: 0.9, ferns: 0.25, clusters: 0.4)
        case .coast, .villa:
            return Flora(leaf: [[0.2, 0.5, 0.2], [0.3, 0.58, 0.22], [0.14, 0.42, 0.22]], grass: [0.45, 0.6, 0.24],
                         flowers: [Paint(0.92, 0.2, 0.55).album(0, 0.35), Paint(0.98, 0.5, 0.2).album(1, 0.35), Paint(0.8, 0.25, 0.75)], moss: moss, vines: 0.85, meadow: 0.75, ferns: 0.3, clusters: 1)
        case .farm:
            return Flora(leaf: [[0.34, 0.47, 0.18], [0.42, 0.52, 0.2], [0.27, 0.4, 0.16]], grass: [0.68, 0.62, 0.28],
                         flowers: [Paint(0.98, 0.76, 0.12), white, Paint(0.9, 0.45, 0.25).album(0, 0.4)], moss: [0.4, 0.46, 0.18], vines: 0.6, meadow: 2, sunflowers: true, clusters: 0.15)
        case .town:
            return Flora(leaf: [[0.36, 0.47, 0.2], [0.44, 0.52, 0.22], [0.28, 0.4, 0.18]], grass: [0.52, 0.56, 0.25],
                         flowers: [Paint(0.98, 0.72, 0.2), Paint(0.9, 0.4, 0.3).album(0, 0.45), white], moss: [0.42, 0.46, 0.2], vines: 1.2, meadow: 2.1, sunflowers: true, clusters: 0.45)
        }
    }

    static func mood(_ place: GardenSetting) -> Mood {
        switch place {
        case .penthouse: return Mood(skyTop: [0.075, 0.10, 0.28], skyLow: [0.77, 0.45, 0.52], sun: [1, 0.78, 0.76], night: 0.76)
        case .lounge: return Mood(skyTop: [0.28, 0.35, 0.61], skyLow: [1, 0.6, 0.39], night: 0.46)
        case .villa: return Mood(skyTop: [0.19, 0.59, 0.82], skyLow: [1, 0.9, 0.75])
        case .neon: return Mood(skyTop: [0.1, 0.1, 0.26], skyLow: [0.4, 0.26, 0.5], sun: [0.68, 0.7, 1], night: 0.85)
        case .foundry: return Mood(skyTop: [0.25, 0.22, 0.27], skyLow: [0.62, 0.38, 0.32], sun: [1, 0.72, 0.55], night: 0.35)
        case .pond: return Mood(skyTop: [0.5, 0.65, 0.72], skyLow: [0.86, 0.88, 0.84], sun: [0.96, 0.94, 0.86])
        case .coast: return Mood(skyTop: [0.3, 0.64, 0.82], skyLow: [0.99, 0.85, 0.65])
        case .railway: return Mood(skyTop: [0.5, 0.57, 0.66], skyLow: [0.95, 0.76, 0.58])
        case .town: return Mood(skyTop: [0.36, 0.5, 0.74], skyLow: [1, 0.72, 0.48], sun: [1, 0.84, 0.62], night: 0.15)
        case .farm: return Mood(skyTop: [0.45, 0.66, 0.85], skyLow: [1, 0.85, 0.6])
        default: return Mood()
        }
    }

    private static let paving = Paint(0.62, 0.59, 0.55), asphalt = Paint(0.27, 0.27, 0.3), dirt = Paint(0.4, 0.33, 0.24)

    /// Splits the back of the island into two building plots with a gap between them.
    private static func pair(_ s: Site, _ plan: inout GardenRandom, big: ClosedRange<Float>, gap: ClosedRange<Float>, front: Float = 0.7) -> (Plot, Plot) {
        let w = s.right + 6, main = w * plan.range(big.lowerBound, big.upperBound), alley = plan.range(gap.lowerBound, gap.upperBound)
        let a = Plot(x0: -6, z0: plan.range(-5.9, -4.9), x1: -6 + main, z1: front)
        let b = Plot(x0: a.x1 + alley, z0: plan.range(-5.9, -4), x1: s.right, z1: front - plan.range(0, 0.5))
        guard s.layout != .corner, plan.chance(0.5) else { return (a, b) }
        let shift = s.right - a.x1
        return (Plot(x0: a.x0 + shift, z0: a.z0, x1: s.right, z1: a.z1), Plot(x0: -6, z0: b.z0, x1: -6 + b.width, z1: b.z1))
    }

    private static func rooftop(_ s: inout Site, _ p: Plot, _ top: Float, _ props: inout GardenRandom, planters: Int) {
        let q = p.inset(0.75)
        if props.chance(0.75) {   // stair hut
            let x = q.x0 + 0.35, z = q.z0 + 0.35
            s.mesh.block([x, top, z], [1, 0.95, 0.9], .plaster, Site.cement)
            s.mesh.block([x, top + 0.95, z], [1.15, 0.07, 1.05], .metal, Site.iron)
            s.solids.append((Plot(x0: x - 0.5, z0: z - 0.45, x1: x + 0.5, z1: z + 0.45), top + 0.9))
        }
        for i in 0..<planters {
            s.planter(q.x0 + q.width * (Float(i) + 0.5) / Float(planters), p.z1 - 0.52, y: top, w: min(1.3, q.width / Float(planters) - 0.15), d: 0.55)
        }
        let x = q.x1 - 0.2, z = q.z0 + props.range(0.4, 1)
        s.mesh.block([x, top, z], [0.65, 0.45, 0.55], .corrugated, Paint(0.62, 0.63, 0.62))
        s.mesh.rod([x, top + 0.45, z], [x, top + 0.5, z], 0.2, sides: 8, .metal, Site.iron)
    }

    /// Poles along the far kerb, wired to each other and to the buildings.
    private static func overhead(_ s: inout Site, to walls: [Vec3], _ props: inout GardenRandom) {
        let z: Float = 5.45, a = s.pole(-5.4, z), b = s.pole(s.layout == .corner ? 2.3 : 5.4, z)
        s.wire(a.0, b.0)
        s.wire(a.1, b.1, sag: 0.55, planted: props.chance(0.5))
        for (i, w) in walls.enumerated() { s.wire(i % 2 == 0 ? a.0 : b.0, w, sag: 0.3) }
    }

    // MARK: Neighbourhoods

    private static func brownstone(_ s: inout Site, _ look: inout GardenRandom, _ plan: inout GardenRandom, _ props: inout GardenRandom) {
        let bricks = [Paint(0.6, 0.29, 0.21), Paint(0.5, 0.27, 0.22), Paint(0.68, 0.43, 0.29), Paint(0.45, 0.23, 0.2)]
        let first = look.pick(bricks), second = look.pick(bricks).lit(0.88).album(0, 0.12), trim = look.pick([Site.pale, Paint(0.58, 0.52, 0.45)])
        s.ground(plan.chance(0.55) ? .corner : .street, walk: (.paving, paving), road: (.asphalt, asphalt), soil: dirt, random: &plan)
        s.roadMarkings()
        let (a, b) = pair(s, &plan, big: 0.5...0.58, gap: 0.9...1.5)
        let tall = plan.int(3...4), short = plan.int(2...3)
        let top = s.building(a, floors: tall, .init(wall: .brick, paint: first, trim: trim), entrance: plan.chance(0.5) ? .shop : .door, random: &plan)
        let low = s.building(b, floors: short, .init(wall: .brick, paint: second, trim: trim, window: [0.46, 0.82]), entrance: .shop, random: &plan)
        s.fireEscape(a, floors: tall, floor: 1.35, right: plan.chance(0.5))
        s.waterTower(a.x0 + a.width * plan.range(0.55, 0.72), top, a.z0 + a.depth * 0.42, size: 0.95)
        rooftop(&s, a, top, &props, planters: 2)
        rooftop(&s, b, low, &props, planters: 2)
        overhead(&s, to: [[a.middle.x, top - 0.3, a.z1], [b.middle.x, low - 0.2, b.z1]], &props)
        s.railing([a.x0 + 0.1, 0, 1.55], [a.x0 + 1.7, 0, 1.55])
        s.bicycle(a.x0 + 0.9, 1.72, accent: props.int(0...2))
        s.lamp(b.x1 - 0.4, 1.7)
        s.lamp(-2.6 + props.range(-0.5, 0.5), 5.4)
        s.bench(props.range(-0.8, 0.8), 5.55, turn: .pi)
        s.hydrant(b.x0 + 0.1, 1.72)
        for i in 0..<props.int(2...3) { s.drum((a.x1 < b.x0 ? a.x1 : b.x1) + 0.45, -0.4 - Float(i) * 0.62, Paint(0.42, 0.44, 0.45)) }
        s.trees += [([-4.2, 0, 5.6], .broad, 1, true), ([props.range(1.3, 1.9), 0, 5.6], .broad, 0.85, false)]
        s.trees.append(([b.middle.x, low, b.middle.y - 0.6], .broad, 0.75, false))
        if props.chance(0.6) { s.truck(props.range(-3.5, 0), 2.75, y: -0.12, turn: 0, pickup: false, Paint(0.5, 0.45, 0.4).album(1, 0.55)) }
    }

    private static func neon(_ s: inout Site, _ look: inout GardenRandom, _ plan: inout GardenRandom, _ props: inout GardenRandom) {
        let slab = look.pick([Paint(0.42, 0.43, 0.48), Paint(0.36, 0.36, 0.42), Paint(0.48, 0.45, 0.48)])
        s.ground(plan.chance(0.5) ? .street : .corner, walk: (.concrete, slab.lit(0.95)), road: (.asphalt, Paint(0.18, 0.18, 0.23)), soil: dirt, random: &plan)
        s.roadMarkings(Paint(0.6, 0.7, 0.75).album(2, 0.7))
        let style = Site.Style(wall: .concrete, paint: slab, trim: Paint(0.24, 0.25, 0.3), spacing: 1.5, window: [1.05, 0.34], ledges: false)
        let (a, b) = pair(s, &plan, big: 0.5...0.6, gap: 0.8...1.3, front: 0.6)
        // A stack of blocks that slide past each other.
        let base = s.building(a, floors: 1, floor: 1.5, style, random: &plan)
        let shift = plan.range(-0.35, 0.35), core = a.inset(0.75)
        let mid = s.building(core, y: base, floors: 2, style, entrance: .none, random: &plan)
        let crown = Plot(x0: a.x0 + max(0, shift), z0: a.z0 + 0.3, x1: a.x1 + min(0, shift), z1: a.z1 + 0.25)
        let top = s.building(crown, y: mid, floors: plan.int(1...2), style, entrance: .none, random: &plan)
        let low = s.building(b, floors: plan.int(2...3), .init(wall: .concrete, paint: slab.lit(0.8), trim: Site.dark, spacing: 0.8, window: [0.5, 0.5], ledges: false), random: &plan)
        let bridge = min(low, mid) - 1.1, x0 = min(a.x1, b.x1) - 0.9, x1 = max(a.x0, b.x0) + 0.4
        s.mesh.box([x0, bridge, -2.8], [x1, bridge + 0.75, -1.9], .concrete, slab.lit(0.9))
        s.mesh.box([x0, bridge + 0.24, -2.84], [x1, bridge + 0.52, -1.86], .glass, Paint(0.3, 0.5, 0.6))
        s.cables.append([[x0, bridge, -1.85], [x1, bridge, -1.85]])
        for w in s.walls where w.turn == 0 || w.turn == .pi / 2 {
            guard w.height > 1.6 else { continue }
            let tall = min(w.height - 0.3, plan.range(1.6, 2.7))
            s.neonSign(w, u: plan.range(0.1, max(0.2, w.width - 1)), v: plan.range(0.15, max(0.2, w.height - tall - 0.1)), size: [0.78, tall], accent: plan.int(0...2), random: &plan)
        }
        for (p, h) in [(crown, top), (b, low)] {
            s.mesh.box([p.x0 - 0.03, h - 0.12, p.z1], [p.x1 + 0.03, h - 0.04, p.z1 + 0.05], .neon, Paint(0.8, 0.9, 1).album(plan.int(0...2), 0.9))
            let x = p.x0 + p.width * 0.7, z = p.middle.y - 0.8
            s.mesh.rod([x, h, z], [x, h + 1.9, z], 0.05, 0.02, .metal, Site.iron)
            for i in 0..<3 { s.mesh.block([x, h + 0.8 + Float(i) * 0.35, z], [0.7 - Float(i) * 0.18, 0.035, 0.035], .metal, Site.iron) }
            s.mesh.block([x, h + 1.9, z], [0.09, 0.09, 0.09], .neon, Paint(1, 0.25, 0.2))
            rooftop(&s, p, h, &props, planters: 1)
        }
        s.billboard(crown.x0 + crown.width * 0.36, top, crown.z1 - 0.9, width: 2.2, random: &plan)
        for x in [b.x0, b.x1 - 0.05] { s.mesh.box([x, 0.2, b.z1], [x + 0.05, low, b.z1 + 0.05], .neon, Paint(0.8, 0.9, 1).album(plan.int(0...2), 0.9)) }
        overhead(&s, to: [[a.middle.x, mid - 0.2, a.z1 - 0.7], [b.middle.x, low - 0.3, b.z1]], &props)
        for i in 0..<2 {   // vending machines
            let x = -5 + Float(i) * 0.75
            s.mesh.block([x, 0, 5.5], [0.62, 1.15, 0.5], .plain, Paint(0.7, 0.72, 0.75).album(i, 0.6))
            s.mesh.box([x - 0.24, 0.42, 5.24], [x + 0.24, 1.04, 5.25], .neon, Paint(0.85, 0.95, 1).album(i, 0.4))
            s.glows.append(([x, 0.8, 5.1], 0.7, Paint(0.8, 0.9, 1).album(i, 0.5)))
        }
        for x: Float in [-1.5, 0.2] { s.planter(x, 5.5, w: 1.2, d: 0.6, slab, .concrete) }
        s.lamp(props.range(1.2, 2), 5.4)
        s.trees += [([-3, 0, 5.6], .broad, 0.9, true), ([core.middle.x + 1, mid, a.z1 - 0.5], .broad, 0.5, false)]
    }

    private static func railway(_ s: inout Site, _ look: inout GardenRandom, _ plan: inout GardenRandom, _ props: inout GardenRandom) {
        let wall = look.pick([Paint(0.5, 0.31, 0.25), Paint(0.45, 0.35, 0.3), Paint(0.56, 0.4, 0.3)]), sheet = look.pick([Paint(0.45, 0.42, 0.4), Site.rust])
        s.ground(.street, walk: (.concrete, Paint(0.55, 0.52, 0.47)), road: (.soil, Paint(0.42, 0.38, 0.34)), soil: dirt, random: &plan)
        s.rails(z: 3.5)
        let left = plan.chance(0.5), w = plan.range(6.4, 7.4)
        let hall = left ? Plot(x0: -6, z0: -5.6, x1: -6 + w, z1: -0.2) : Plot(x0: 6 - w, z0: -5.6, x1: 6, z1: -0.2)
        s.building(hall, floors: 2, floor: 1.5, .init(wall: .brick, paint: wall, trim: sheet, spacing: 1.3, window: [0.85, 1], ledges: false, roof: sheet), roof: .sawtooth, broken: 0.35, random: &plan)
        let side: Float = left ? hall.x1 : hall.x0, dir: Float = left ? 1 : -1
        s.smokestack(side + dir * 1.1, -4.6, height: plan.range(7, 8.2), radius: 0.58, .brick, wall.lit(0.95))
        s.smokestack(side + dir * 2.6, -4.9, height: plan.range(5, 6), radius: 0.46, .brick, wall.lit(0.85))
        let shed = Plot(x0: min(side + dir * 0.7, side + dir * 3.4), z0: -2.6, x1: max(side + dir * 0.7, side + dir * 3.4), z1: 0.3)
        s.building(shed, floors: 1, floor: 1.7, .init(wall: .corrugated, paint: sheet, trim: Site.iron, spacing: 1.3, window: [0.6, 0.5], ledges: false, roof: Site.rust), roof: .gable, broken: 0.4, random: &plan)
        s.mesh.rod([side - dir * 0.3, 2.3, -3.6], [side + dir * 2.6, 2.3, -3.6], 0.2, sides: 8, .metal, Site.rust)
        s.cables.append([[side, 2.5, -3.6], [side + dir * 2.6, 2.5, -3.6]])
        s.mesh.box([hall.x0 + 0.6, 0, hall.z1], [hall.x0 + 3.2, 0.42, hall.z1 + 0.9], .concrete, Site.cement)
        s.solids.append((Plot(x0: hall.x0 + 0.6, z0: hall.z1, x1: hall.x0 + 3.2, z1: hall.z1 + 0.9), 0.4))
        for i in 0..<3 { s.crate(hall.x0 + 1 + Float(i) * 0.62, hall.z1 + 0.45, y: 0.42, size: props.range(0.4, 0.55), turn: props.range(-0.3, 0.3)) }
        let car = props.range(-3, 3)   // a flat wagon left on the rails
        s.mesh.box([car - 1.4, 0.32, 2.9], [car + 1.4, 0.48, 4.1], .wood, Site.timber.lit(0.8))
        for (x, z): (Float, Float) in [(-1, 2.95), (1, 2.95), (-1, 3.9), (1, 3.9)] { s.mesh.rod([car + x, 0.2, z], [car + x, 0.2, z + 0.13], 0.2, sides: 9, .metal, Site.iron) }
        s.solids.append((Plot(x0: car - 1.4, z0: 2.9, x1: car + 1.4, z1: 4.1), 0.45))
        s.pots.append(([car - 0.5, 0.5, 3.4], 0.5))
        s.drum(car + 0.7, 3.4, y: 0.48)
        for i in 0..<4 { s.drum(side + dir * props.range(0.5, 3), props.range(0.8, 1.6), props.chance(0.5) ? Site.rust : Paint(0.35, 0.42, 0.45).album(2, 0.4), h: 0.6 + Float(i) * 0.012) }
        s.railing([-5.6, 0, 5.4], [-0.6, 0, 5.4], height: 1.05)
        let a = s.pole(-5.6, 1.4, height: 4.6), b = s.pole(5.6, 1.4, height: 4.6)
        s.wire(a.0, b.0, sag: 0.7)
        s.wire(a.1, b.1, sag: 0.85)
        s.trees += [([props.range(1, 2.6), 0, 5.6], .broad, 1.1, true), ([hall.x0 + 4.6, 0, 1], .broad, 0.8, false)]
    }

    private static func arcade(_ s: inout Site, _ look: inout GardenRandom, _ plan: inout GardenRandom, _ props: inout GardenRandom) {
        let stone = look.pick([Paint(0.78, 0.72, 0.6), Paint(0.72, 0.69, 0.64), Paint(0.8, 0.68, 0.55)]), roof = look.pick([Paint(0.6, 0.36, 0.27), Paint(0.36, 0.42, 0.46)])
        s.ground(.square, walk: (.paving, stone.lit(0.9)), road: (.paving, stone), soil: dirt, random: &plan)
        let left = plan.chance(0.5), hallWidth = plan.range(6.2, 7.6)
        let hall = left ? Plot(x0: -6, z0: -6, x1: -6 + hallWidth, z1: -2.7) : Plot(x0: 6 - hallWidth, z0: -6, x1: 6, z1: -2.7)
        s.building(hall, floors: plan.int(2...3), floor: 1.5, .init(wall: .stone, paint: stone, trim: stone.lit(1.12), spacing: 1.2, window: [0.5, 0.95], roof: roof), roof: .gable, random: &plan)
        let tower = left ? Plot(x0: hall.x1 - 0.05, z0: -5.9, x1: hall.x1 + 2.3, z1: -3.6) : Plot(x0: hall.x0 - 2.3, z0: -5.9, x1: hall.x0 + 0.05, z1: -3.6)
        let top = s.building(tower, floors: 4, floor: 1.45, .init(wall: .stone, paint: stone.lit(0.95), trim: stone.lit(1.12), spacing: 1.1, window: [0.42, 0.9]), entrance: .none, random: &plan)
        let c = tower.middle
        s.mesh.rod([c.x, top + 0.2, c.y], [c.x, top + 1.7, c.y], 1.35, 0.03, sides: 8, .roof, roof)
        let wing: Float = left ? 5.2 : -5.2
        s.arcade([wing, 0, 5.2], turn: .pi / 2, count: 4, span: 1.7, height: 2.7, stone)
        s.arcade([-wing - (left ? 0.3 : 3.1), 0, plan.range(4.9, 5.3)], turn: 0, count: 2, span: 1.7, height: 2.7, stone)
        s.fountain(left ? 0.4 : -0.4, 1.4, radius: plan.range(1.2, 1.5), stone.lit(1.05))
        for i in 0..<3 {   // broad steps up to the hall
            let k = Float(i) * 0.3
            s.mesh.box([hall.x0 + 1.4 - k * 0.5, 0, hall.z1], [hall.x1 - 1.4 + k * 0.5, 0.3 - Float(i) * 0.1, hall.z1 + 0.35 + k], .stone, stone.lit(1.05))
        }
        for x in [hall.x0 + 1, hall.x1 - 1] {   // urns
            s.mesh.block([x, 0, hall.z1 + 1.2], [0.5, 0.6, 0.5], .stone, stone)
            s.mesh.rod([x, 0.6, hall.z1 + 1.2], [x, 0.95, hall.z1 + 1.2], 0.14, 0.27, sides: 8, .stone, stone.lit(1.1))
            s.pots.append(([x, 0.95, hall.z1 + 1.2], 0.34))
        }
        s.bench(left ? 3.4 : -3.4, 1.6, turn: left ? -.pi / 2 : .pi / 2)
        for (x, z): (Float, Float) in [(-3.4, 0.2), (3, 4.4)] { s.planter(x, z, w: 1.3, d: 1.3, stone, .stone) }
        s.lamp(props.range(-2.6, -2), 3.4)
        s.trees += [([-3.4, 0.34, 0.2], .broad, 0.95, true), ([3, 0.34, 4.4], .broad, 0.75, false)]
    }

    private static func court(_ s: inout Site, _ look: inout GardenRandom, _ plan: inout GardenRandom, _ props: inout GardenRandom) {
        let wall = look.pick([Paint(0.62, 0.42, 0.32), Paint(0.52, 0.48, 0.44), Paint(0.48, 0.3, 0.27)])
        s.ground(.square, walk: (.paving, paving), road: (.asphalt, asphalt), soil: dirt, random: &plan)
        let (a, b) = pair(s, &plan, big: 0.52...0.6, gap: 0.8...1.4, front: -1.4)
        let trim = Paint(0.55, 0.52, 0.48)
        let top = s.building(a, floors: plan.int(3...4), .init(wall: .brick, paint: wall, trim: trim), random: &plan)
        let low = s.building(b, floors: 2, .init(wall: .brick, paint: wall.lit(0.85), trim: trim), entrance: .shop, random: &plan)
        for w in s.walls where w.turn != 0 && w.turn != .pi && w.height > 3 {   // painted walls
            let height = min(3.4, w.height - 0.4)
            s.mesh.at(w.origin, turn: w.turn) { m in
                m.quad([0.25, 0.15, 0.09], [w.width - 0.25, 0.15, 0.09], [w.width - 0.25, height, 0.09], [0.25, height, 0.09], .mural, Paint(0.7, 0.7, 0.7).album(0, 0.8), normal: [0, 0, 1])
            }
        }
        // The court fills the front.
        let c = Plot(x0: -4.6, z0: 0.6, x1: 4.6, z1: 5.4), line = Paint(0.92, 0.9, 0.84)
        s.mesh.box([c.x0, -0.1, c.z0], [c.x1, 0.03, c.z1], .court, Paint(0.38, 0.42, 0.46).album(2, 0.45))
        func stripe(_ x0: Float, _ z0: Float, _ x1: Float, _ z1: Float) {
            s.mesh.quad([x0, 0.04, z1], [x1, 0.04, z1], [x1, 0.04, z0], [x0, 0.04, z0], .court, line, normal: [0, 1, 0])
        }
        stripe(-4.4, 0.8, 4.4, 0.88); stripe(-4.4, 5.12, 4.4, 5.2); stripe(-4.4, 0.8, -4.32, 5.2); stripe(4.32, 0.8, 4.4, 5.2); stripe(-0.04, 0.8, 0.04, 5.2)
        for i in 0..<20 {
            let t = Float(i) / 20 * 2 * .pi, u = t + 0.32
            s.mesh.quad([cos(t) * 0.8, 0.04, 3 + sin(t) * 0.8], [cos(u) * 0.8, 0.04, 3 + sin(u) * 0.8], [cos(u) * 0.72, 0.04, 3 + sin(u) * 0.72], [cos(t) * 0.72, 0.04, 3 + sin(t) * 0.72], .court, line, normal: [0, 1, 0])
        }
        for d: Float in [-1, 1] {
            s.mesh.quad([d * 4.36, 0.035, 3.7], [d * 3, 0.035, 3.7], [d * 3, 0.035, 2.3], [d * 4.36, 0.035, 2.3], .court, Paint(0.6, 0.4, 0.35).album(0, 0.7), normal: [0, 1, 0])
            let x = d * 4.75
            s.mesh.rod([x, 0, 3], [x, 2.15, 3], 0.07, .metal, Site.iron)
            s.mesh.rod([x, 2.1, 3], [x - d * 0.55, 2.3, 3], 0.05, .metal, Site.iron)
            s.mesh.block([x - d * 0.6, 1.95, 3], [0.06, 0.75, 1.15], .plain, Site.pale)
            s.mesh.block([x - d * 0.64, 2.05, 3], [0.03, 0.35, 0.45], .plain, Paint(0.8, 0.3, 0.2).album(0, 0.6))
            for i in 0..<10 {
                let t = Float(i) / 10 * 2 * .pi, u = t + 0.63, o = Vec3(x - d * 0.86, 2.05, 3)
                let p = o + [cos(t) * 0.2, 0, sin(t) * 0.2], q = o + [cos(u) * 0.2, 0, sin(u) * 0.2]
                s.mesh.rod(p, q, 0.02, sides: 4, .plain, Paint(0.9, 0.35, 0.12), caps: false)
                s.mesh.rod(p, o + [cos(u) * 0.12, -0.34, sin(u) * 0.12], 0.008, sides: 4, .plain, Site.pale, caps: false)
            }
            s.cables.append([[x, 0, 3.08], [x, 2.1, 3.08]])
        }
        s.mesh.rod([1.4, 0.03, 2.2], [1.4, 0.27, 2.2], 0.12, sides: 8, .plain, Paint(0.85, 0.42, 0.15))
        for (p, q): (Vec3, Vec3) in [([-5.4, 0, 0.6], [-5.4, 0, 5.6]), ([-5.4, 0, 5.75], [-1.2, 0, 5.75])] { s.railing(p, q, height: 1.45) }
        s.bench(props.range(1.6, 2.6), 5.7, turn: .pi)
        s.mesh.block([props.range(2.9, 3.3), 0, 5.65], [0.62, 0.36, 0.2], .plain, Site.dark)   // the boombox
        s.waterTower(a.middle.x, top, a.z0 + 1.5, size: 0.85)
        rooftop(&s, a, top, &props, planters: 1)
        rooftop(&s, b, low, &props, planters: 2)
        s.lamp(5.5, 0.2)
        s.trees += [([5.5, 0, 5.4], .broad, 0.95, true), ([b.middle.x, low, b.middle.y], .broad, 0.9, false), ([a.x0 + 1, top, a.z1 - 1], .broad, 0.6, false), ([-5.7, 0, -0.5], .broad, 0.7, false)]
        s.wire([a.middle.x, top - 0.4, a.z1], [5.5, 2.4, 0.2], sag: 0.5)
    }

    private static func cafe(_ s: inout Site, _ look: inout GardenRandom, _ plan: inout GardenRandom, _ props: inout GardenRandom) {
        let plaster = Paint(0.86, 0.8, 0.7), roof = look.pick([Paint(0.62, 0.36, 0.28), Paint(0.35, 0.4, 0.46), Paint(0.5, 0.42, 0.34)]), first = look.int(0...2)
        s.ground(plan.chance(0.6) ? .street : .corner, walk: (.paving, Paint(0.7, 0.62, 0.53)), road: (.paving, Paint(0.46, 0.44, 0.44)), soil: dirt, random: &plan)
        let count = s.layout == .corner ? 2 : 3
        var x: Float = -6
        for i in 0..<count {   // a row of small houses
            let w = i == count - 1 ? s.right - x : (s.right + 6) / Float(count) + plan.range(-0.5, 0.4)
            let p = Plot(x0: x, z0: plan.range(-4.8, -4.2), x1: x + w - 0.12, z1: plan.range(-0.1, 0.6))
            let floors = plan.int(2...3), shop = i == 0 || plan.chance(0.5)
            let top = s.building(p, floors: floors, floor: 1.25, .init(wall: .plaster, paint: plaster.album((first + i) % 3, 0.38), trim: Paint(0.93, 0.9, 0.84), spacing: 1.1, window: [0.5, 0.7], roof: roof),
                                 roof: plan.chance(0.75) ? .gable : .flat, entrance: shop ? .shop : .door, random: &plan)
            s.mesh.block([p.x0 + p.width * 0.75, top, p.middle.y - 0.9], [0.42, 2.3, 0.42], .brick, Paint(0.55, 0.32, 0.25))
            for k in 0..<2 {
                let u = p.x0 + p.width * (0.25 + 0.5 * Float(k))
                s.mesh.rod([u, 1.95, p.z1], [u, 1.95, p.z1 + 0.42], 0.018, sides: 4, .metal, Site.iron)
                s.basket([u, 1.52, p.z1 + 0.42])
                s.planter(u, p.z1 + 0.17, y: floors > 2 ? 2.62 : 1.42, w: 0.85, d: 0.22, roof)
            }
            if shop { for k in 0..<2 { s.cafeTable(p.x0 + 0.8 + Float(k) * 1.6, 1.42, accent: (first + i + 1) % 3, umbrella: k == 0) } }
            x += w
        }
        s.planter(-4.6, -5.6, w: 2, d: 0.9)
        s.planter(0, -5.6, w: 2.6, d: 0.9)
        s.lamp(-5.5, 5.35)
        s.lamp(s.layout == .corner ? 2.4 : 5.5, 5.35)
        s.wire([-5.5, 2.3, 5.35], [-3.2, 3, 0.5], sag: 0.4, planted: false, bulbs: true)
        s.wire([s.layout == .corner ? 2.4 : 5.5, 2.3, 5.35], [0.6, 3, 0.5], sag: 0.5, planted: false, bulbs: true)
        s.wire([-5.5, 2.35, 5.35], [s.layout == .corner ? 2.4 : 5.5, 2.35, 5.35], sag: 0.5)
        s.railing([-1.4, 0, 5.7], [0.8, 0, 5.7])
        s.bicycle(-0.8, 5.52, turn: .pi, accent: first)
        s.bicycle(0.4, 5.52, turn: .pi, accent: (first + 1) % 3)
        s.bench(-2.8, 5.55, turn: .pi)
        s.mesh.block([1.6, 0, 5.5], [0.36, 0.75, 0.32], .plain, Paint(0.75, 0.25, 0.2).album(first, 0.4))
        s.trees += [([-4.1, 0, 5.6], .broad, 0.95, true), ([2.2, 0, 5.6], .broad, 0.75, false), ([-2.4, 0, -5.6], .broad, 1, false)]
        if props.chance(0.5) { s.truck(props.range(-2, 1), 2.75, y: -0.12, turn: .pi, pickup: false, Paint(0.7, 0.66, 0.55).album(first, 0.5)) }
    }

    private static func pond(_ s: inout Site, _ look: inout GardenRandom, _ plan: inout GardenRandom, _ props: inout GardenRandom) {
        let raw = look.pick([Paint(0.62, 0.62, 0.59), Paint(0.56, 0.57, 0.58), Paint(0.66, 0.62, 0.56)])
        s.ground(.square, walk: (.concrete, raw.lit(0.9)), road: (.concrete, raw), soil: Paint(0.33, 0.36, 0.27), random: &plan)
        let left = plan.chance(0.5), d: Float = left ? 1 : -1
        // A great open frame: tall fins carrying a heavy slab.
        let height = plan.range(4.6, 5.8), count = plan.int(4...5)
        for i in 0..<count {
            let x = d * (-5.6 + Float(i) * 1.55), p = Plot(x0: x - 0.2, z0: -5.8, x1: x + 0.2, z1: -1.8)
            let h = i == count - 1 ? height * plan.range(0.5, 0.75) : height
            s.mesh.box([p.x0, 0, p.z0], [p.x1, h, p.z1], .concrete, raw)
            s.solids.append((p, h))
            s.walls.append(WallFace(origin: [p.x0, 0, p.z1], turn: 0, width: 0.4, height: h))
            s.walls.append(WallFace(origin: [p.x1, 0, p.z1], turn: .pi / 2, width: p.depth, height: h))
            s.walls.append(WallFace(origin: [p.x0, 0, p.z0], turn: -.pi / 2, width: p.depth, height: h))
            s.mesh.block([x, -3, -3.6], [0.5, 2.8, 0.5], .concrete, raw.lit(0.75))
        }
        let ends = [d * -6.1, d * (-5.6 + Float(count - 2) * 1.55 + 0.7)]
        let slab = Plot(x0: ends.min()!, z0: -6, x1: ends.max()!, z1: -1.3)
        s.mesh.box([slab.x0, height, slab.z0], [slab.x1, height + 0.6, slab.z1], .concrete, raw.lit(1.05))
        s.beds.append((slab.inset(0.2), height + 0.6, false))
        s.cables.append([[slab.x0, height + 0.6, slab.z1], [slab.x1, height + 0.6, slab.z1]])
        // A fallen monolith, a portal and two pools.
        let q = Vec3(d * 3.9, 0, -3.6), tall = plan.range(3.4, 4.4)
        for o: Float in [-0.95, 0.95] {
            s.mesh.block(q + [o, 0, 0], [0.6, tall, 1.3], .concrete, raw.lit(0.94))
            let p = Plot(x0: q.x + o - 0.3, z0: q.z - 0.65, x1: q.x + o + 0.3, z1: q.z + 0.65)
            s.solids.append((p, tall))
            s.walls.append(WallFace(origin: [p.x0, 0, p.z1], turn: 0, width: 0.6, height: tall))
            s.walls.append(WallFace(origin: [p.x1, 0, p.z1], turn: .pi / 2, width: 1.3, height: tall))
            s.walls.append(WallFace(origin: [p.x0, 0, p.z0], turn: -.pi / 2, width: 1.3, height: tall))
        }
        s.mesh.block(q + [0, tall, 0], [3, 0.65, 1.5], .concrete, raw)
        s.beds.append((Plot(x0: q.x - 1.4, z0: q.z - 0.7, x1: q.x + 1.4, z1: q.z + 0.7), tall + 0.65, false))
        s.pool(Plot(x0: d > 0 ? -5.4 : 0.2, z0: 0.4, x1: d > 0 ? -0.2 : 5.4, z1: plan.range(4, 5)), rim: raw.lit(1.08))
        s.pool(Plot(x0: d > 0 ? 1.6 : -5, z0: -0.6, x1: d > 0 ? 5 : -1.6, z1: 2), rim: raw.lit(1.08))
        for i in 0..<4 { s.mesh.block([d * (0.7 + Float(i) * 0.02), 0, 0.7 + Float(i) * 1.1], [0.95, 0.09, 0.75], .stone, raw.lit(1.1)) }
        s.mesh.at([d * 3.5, 0, 4], turn: props.range(0.2, 0.7), lean: 0.12) { $0.block(.zero, [2.6, 0.55, 0.8], .concrete, raw.lit(0.88)) }
        s.solids.append((Plot(x0: d * 3.5 - 1.2, z0: 3.6, x1: d * 3.5 + 1.2, z1: 4.4), 0.5))
        s.ruin([d > 0 ? 2 : -5.2, 5.3], along: true, length: 3.2, height: 1.3, .concrete, raw.lit(0.92), random: &plan)
        s.trees += [([d * 1, 0, -2.6], .broad, 1.15, true), ([d * 5.6, 0, 3], .broad, 0.8, false)]
    }

    private static func foundry(_ s: inout Site, _ look: inout GardenRandom, _ plan: inout GardenRandom, _ props: inout GardenRandom) {
        let wall = look.pick([Paint(0.33, 0.29, 0.29), Paint(0.38, 0.27, 0.24), Paint(0.3, 0.31, 0.34)]), steel = look.pick([Site.rust, Paint(0.38, 0.22, 0.16), Paint(0.33, 0.33, 0.36)])
        s.ground(plan.chance(0.5) ? .street : .square, walk: (.concrete, Paint(0.4, 0.38, 0.37)), road: (.soil, Paint(0.27, 0.24, 0.23)), soil: dirt, random: &plan)
        let left = plan.chance(0.5), d: Float = left ? 1 : -1
        let block = left ? Plot(x0: -6, z0: -5.7, x1: -1.6, z1: -1) : Plot(x0: 1.6, z0: -5.7, x1: 6, z1: -1)
        let top = s.building(block, floors: plan.int(2...3), floor: 1.5, .init(wall: .brick, paint: wall, trim: Site.iron, spacing: 1.25, window: [0.7, 0.9], ledges: false), broken: 0.5, random: &plan)
        s.smokestack(d * -0.5, -4.9, height: plan.range(7, 8), radius: 0.55, .metal, steel)
        // Furnace with a ring of pipes.
        let f = Vec3(d * 2.6, 0, -3.4), r = plan.range(1.15, 1.4)
        s.mesh.rod(f, f + [0, 0.7, 0], r * 1.15, sides: 10, .concrete, Site.cement.lit(0.7))
        s.mesh.rod(f + [0, 0.7, 0], f + [0, 3.3, 0], r, r * 0.9, sides: 10, .metal, steel)
        s.mesh.rod(f + [0, 3.3, 0], f + [0, 4.3, 0], r * 0.9, r * 0.35, sides: 10, .metal, steel.lit(0.85))
        for h: Float in [1.2, 2.2, 3.2] { s.mesh.rod(f + [0, h, 0], f + [0, h + 0.12, 0], r * 1.06, sides: 10, .metal, Site.iron, caps: false) }
        s.mesh.box([f.x - 0.35, 0.85, f.z + r * 0.86], [f.x + 0.35, 1.35, f.z + r * 1.02], .lamp, Paint(1, 0.4, 0.12))
        s.glows.append((f + [0, 1.1, r * 1.2], 1.3, Paint(1, 0.38, 0.12)))
        s.solids.append((Plot(x0: f.x - r, z0: f.z - r, x1: f.x + r, z1: f.z + r), 2.6))
        s.cables.append((0...9).map { f + [cos(Float($0) * 0.45) * r * 1.04, 0.3 + Float($0) * 0.32, sin(Float($0) * 0.45) * r * 1.04] })
        for i in 0..<3 {
            let y = 1.6 + Float(i) * 0.55, z = -4.3 + Float(i) * 0.5
            s.mesh.rod([d * -1.9, y, z], [f.x, y, z], 0.13, sides: 7, .metal, i == 1 ? Site.iron : steel)
            s.cables.append([[d * -1.6, y + 0.13, z], [f.x - d * r, y + 0.13, z]])
        }
        // Gantry over the yard.
        for x: Float in [-4.8, 4.8] {
            for z: Float in [0.6, 1.6] { s.mesh.rod([x, 0, z], [x, 3.7, 1.1], z < 1 ? 0.08 : 0.072, sides: 4, .metal, steel) }
            for i in 1..<4 { s.mesh.box([x - 0.03, Float(i) * 0.9, 0.7 + Float(i) * 0.09], [x + 0.03, Float(i) * 0.9 + 0.07, 1.5 - Float(i) * 0.09], .metal, steel) }
            s.cables.append([[x, 0, 1.6], [x, 3.7, 1.1]])
        }
        s.mesh.box([-5.3, 3.7, 0.92], [5.3, 4.05, 1.28], .metal, steel.lit(1.1))
        s.cables.append([[-5, 4.05, 1.3], [5, 4.05, 1.3]])
        let hook = props.range(-2.5, 2.5)
        s.mesh.block([hook, 3.42, 1.1], [0.8, 0.3, 0.6], .metal, Site.iron)
        s.mesh.rod([hook, 1.7, 1.1], [hook, 3.42, 1.1], 0.025, sides: 4, .metal, Site.iron)
        s.mesh.block([hook, 1.45, 1.1], [0.32, 0.28, 0.2], .metal, steel)
        // Gears left where they fell.
        for i in 0..<2 {
            let g = Vec3(d * (i == 0 ? -3.4 : 1.4), 0, i == 0 ? 5.5 : 5.3), k: Float = i == 0 ? 0.85 : 0.55
            s.mesh.at(g + [0, k * 0.8, 0], turn: props.range(-0.5, 0.5), lean: -0.25) { m in
                m.rod([0, 0, -0.1], [0, 0, 0.1], k * 0.82, sides: 12, .metal, steel)
                m.rod([0, 0, -0.16], [0, 0, 0.16], k * 0.28, sides: 8, .metal, Site.iron)
                for t in 0..<10 {
                    let a = Float(t) / 10 * 2 * .pi, u = Vec3(cos(a), sin(a), 0)
                    m.rod(u * k * 0.75, u * k, 0.13 * k, sides: 4, .metal, steel.lit(0.9))
                }
            }
        }
        s.ruin([d > 0 ? 0.8 : -5.2, 5.2 - 0.9], along: true, length: 4.4, height: 1.9, .brick, wall.lit(1.05), random: &plan)
        s.ruin([d * 5.6 - 0.18, -1.2], along: false, length: 3.4, height: 2.3, .brick, wall, random: &plan)
        for i in 0..<5 { s.drum(d * props.range(-4.6, -1), props.range(-0.4, 1.6), props.chance(0.6) ? steel : Site.iron, h: 0.6 + Float(i) * 0.012) }
        rooftop(&s, block, top, &props, planters: 0)
        s.trees += [([d * -0.6, 0, -1.6], .broad, 1, true), ([d * -5.4, 0, 0.6], .broad, 0.75, false)]
    }

    private static func coast(_ s: inout Site, _ look: inout GardenRandom, _ plan: inout GardenRandom, _ props: inout GardenRandom) {
        let first = look.int(0...2), base = [Paint(0.95, 0.75, 0.35), Paint(0.4, 0.75, 0.68), Paint(0.92, 0.5, 0.42), Paint(0.55, 0.7, 0.88)], turn = look.int(0...3)
        s.ground(.coast, walk: (.paving, Paint(0.76, 0.7, 0.58)), road: (.paving, paving), soil: Paint(0.87, 0.77, 0.56), random: &plan)
        var x: Float = -6
        for i in 0..<3 {
            let w = i == 2 ? 6 - x : 4 + plan.range(-0.6, 0.5)
            let p = Plot(x0: x, z0: plan.range(-5.4, -4.4), x1: x + w - 0.25, z1: plan.range(-1.2, -0.4)), floors = plan.int(1...3)
            let paint = base[(turn + i) % 4].album((first + i) % 3, 0.3), h: Float = 1.45
            let top = s.building(p, floors: floors, floor: h, .init(wall: .plaster, paint: paint, trim: Paint(0.96, 0.93, 0.86), spacing: 1.2, window: [0.5, 0.82], roof: Paint(0.68, 0.36, 0.26)),
                                 roof: plan.chance(0.45) ? .gable : .flat, entrance: i == 1 ? .shop : .door, random: &plan)
            for f in 1..<max(2, floors) where floors > 1 {   // balconies
                let y = Float(f) * h + 0.2
                s.mesh.box([p.x0 + 0.2, y, p.z1], [p.x1 - 0.2, y + 0.08, p.z1 + 0.72], .wood, Paint(0.9, 0.86, 0.78))
                s.railing([p.x0 + 0.24, y + 0.08, p.z1 + 0.68], [p.x1 - 0.24, y + 0.08, p.z1 + 0.68], height: 0.45, Paint(0.95, 0.92, 0.85), wood: true)
                for q in [p.x0 + 0.26, p.x1 - 0.26] { s.mesh.rod([q, y - (f == 1 ? 1.65 : 1.35), p.z1 + 0.66], [q, y, p.z1 + 0.66], 0.045, .wood, Paint(0.95, 0.92, 0.85)) }
            }
            if floors < 3 { s.mesh.rod([p.x0 + 0.8, top, p.z0 + 0.9], [p.x0 + 0.8, top + 0.8, p.z0 + 0.9], 0.36, sides: 9, .plain, Paint(0.25, 0.3, 0.32)) }
            x += w
        }
        // A jetty, a drinks stall and boards in the sand.
        let jetty = props.range(-4, -1.6)
        for i in 0..<8 { s.mesh.box([jetty, 0.04, 2.5 + Float(i) * 0.5], [jetty + 1, 0.11, 2.94 + Float(i) * 0.5], .wood, Site.timber.lit(1.35)) }
        for z: Float in [3.9, 6.2] { for q in [jetty + 0.05, jetty + 0.95] { s.mesh.rod([q, -0.8, z], [q, 0.5, z], 0.06, .wood, Site.timber) } }
        let c = props.range(2.2, 3.4)
        s.mesh.box([c - 0.8, 0, 1.6], [c + 0.8, 0.75, 2.4], .wood, Paint(0.7, 0.55, 0.38).album(first, 0.4))
        for q: Float in [-0.72, 0.72] { for z: Float in [1.66, 2.34] { s.mesh.rod([c + q, 0.75, z], [c + q, 1.7, z], 0.035, .wood, Site.timber) } }
        s.gable(Plot(x0: c - 0.85, z0: 1.5, x1: c + 0.85, z1: 2.5), y: 1.7, rise: 0.4, .wood, Site.timber, cover: Paint(0.85, 0.72, 0.42))
        s.solids.append((Plot(x0: c - 0.8, z0: 1.6, x1: c + 0.8, z1: 2.4), 0.8))
        for i in 0..<3 { s.mesh.at([-0.2 + Float(i) * 0.4, 0, 2.5], turn: 0.3, lean: -0.15) { $0.box([-0.13, 0, -0.03], [0.13, 1.35, 0.03], .plain, Site.pale.album(i, 0.85)) } }
        let boat = Vec3(props.range(1.6, 4.4), -0.22, 5.3)   // a small fishing boat
        s.mesh.at(boat, turn: props.range(-0.5, 0.5)) { m in
            m.box([-0.7, 0, -0.3], [0.7, 0.26, 0.3], .wood, Paint(0.85, 0.82, 0.75).album((first + 1) % 3, 0.6), top: (.wood, Site.timber))
            m.box([0.7, 0.08, -0.16], [1, 0.3, 0.16], .wood, Paint(0.85, 0.82, 0.75).album((first + 1) % 3, 0.6))
        }
        let a = s.pole(-5.6, 1.2, height: 3.8), b = s.pole(5.6, 1.2, height: 3.8)
        s.wire(a.0, b.0, sag: 0.6, bulbs: true)
        s.bicycle(jetty + 2.2, 1.3, turn: 0.1, accent: first)
        s.trees += [([-5.3, 0, 2.6], .palm, 1.05, true), ([props.range(0.8, 1.5), 0, 3.2], .palm, 0.9, false), ([5.4, 0, 2.9], .palm, 1.1, true), ([5.6, 0, -5.8], .palm, 1.3, false), ([-3.4, 0, 0.9], .palm, 0.7, false)]
    }

    private static func farm(_ s: inout Site, _ look: inout GardenRandom, _ plan: inout GardenRandom, _ props: inout GardenRandom) {
        let red = look.pick([Paint(0.6, 0.2, 0.15), Paint(0.5, 0.25, 0.18), Paint(0.55, 0.48, 0.4)]), trim = Paint(0.9, 0.87, 0.8), roof = look.pick([Paint(0.4, 0.38, 0.38), Site.rust])
        s.ground(.street, walk: (.soil, Paint(0.52, 0.48, 0.27)), road: (.soil, Paint(0.62, 0.49, 0.34)), soil: Paint(0.52, 0.48, 0.27), field: true, random: &plan)
        let left = plan.chance(0.5), d: Float = left ? 1 : -1, w = plan.range(5, 5.8)
        let barn = left ? Plot(x0: -5.9, z0: -5.4, x1: -5.9 + w, z1: -0.7) : Plot(x0: 5.9 - w, z0: -5.4, x1: 5.9, z1: -0.7)
        let top = s.building(barn, floors: 2, floor: 1.35, .init(wall: .wood, paint: red, trim: trim, spacing: 1.7, window: [0.55, 0.6], ledges: false, roof: roof), roof: .gable, entrance: .none, random: &plan)
        let m = barn.middle.x   // the big doors, with their crossed boards
        s.mesh.box([m - 1.05, 0, barn.z1], [m + 1.05, 1.95, barn.z1 + 0.07], .wood, trim)
        for q: Float in [-0.98, 0.04] {
            s.mesh.box([m + q, 0.06, barn.z1], [m + q + 0.94, 1.88, barn.z1 + 0.1], .wood, red.lit(0.85))
            s.mesh.rod([m + q + 0.05, 0.1, barn.z1 + 0.11], [m + q + 0.89, 1.84, barn.z1 + 0.11], 0.035, sides: 4, .wood, trim)
            s.mesh.rod([m + q + 0.89, 0.1, barn.z1 + 0.11], [m + q + 0.05, 1.84, barn.z1 + 0.11], 0.035, sides: 4, .wood, trim)
        }
        if let i = s.walls.lastIndex(where: { $0.turn == 0 }) { s.walls[i].openings.append([barn.width / 2 - 1.05, 0, barn.width / 2 + 1.05, 2]) }
        s.mesh.rod([m, top + barn.depth * 0.42 - 0.1, barn.middle.y], [m, top + barn.depth * 0.42 + 0.7, barn.middle.y], 0.02, .metal, Site.iron)
        s.mesh.box([m - 0.3, top + barn.depth * 0.42 + 0.5, barn.middle.y - 0.015], [m + 0.3, top + barn.depth * 0.42 + 0.58, barn.middle.y + 0.015], .metal, roof)
        s.waterTower(d * 3.3, 0, -4.2, size: plan.range(1.7, 2), paint: Paint(0.6, 0.5, 0.4))
        if plan.chance(0.6) {   // silo
            let x = d * 1, z: Float = -4.9
            s.mesh.rod([x, 0, z], [x, 4.4, z], 0.72, sides: 12, .corrugated, Paint(0.66, 0.66, 0.64))
            s.mesh.rod([x, 4.4, z], [x, 5.1, z], 0.76, 0.1, sides: 12, .corrugated, Paint(0.58, 0.58, 0.58))
            s.solids.append((Plot(x0: x - 0.7, z0: z - 0.7, x1: x + 0.7, z1: z + 0.7), 4.4))
            s.cables.append((0...8).map { [x + cos(Float($0) * 0.35) * 0.75, Float($0) * 0.38, z + sin(Float($0) * 0.35) * 0.75] })
        }
        s.truck(d * props.range(0.6, 2.2), 1.0, turn: d > 0 ? props.range(0.1, 0.4) : .pi - props.range(0.1, 0.4), pickup: true, Paint(0.45, 0.55, 0.55).album(props.int(0...2), 0.4))
        for i in 0..<3 {
            let x = d * (3.9 + Float(i % 2) * 1.05), z = 0.1 + Float(i / 2) * 1.1
            s.mesh.rod([x - 0.4, 0.42, z], [x + 0.4, 0.42, z], 0.42, sides: 10, .wood, Paint(0.82, 0.66, 0.34))
        }
        s.railing([-5.8, 0, 5.25], [-1, 0, 5.25], trim, wood: true)
        s.railing([0.6, 0, 5.25], [5.8, 0, 5.25], trim, wood: true)
        s.railing([d * 5.8, 0, -5.6], [d * 5.8, 0, 0.6], trim, wood: true)
        let a = s.pole(-5.6, 1.6, height: 4), b = s.pole(5.6, 1.6, height: 4)
        s.wire(a.0, b.0, sag: 0.6)
        s.wire(a.1, b.1, sag: 0.7)
        s.crate(m + 1.7, barn.z1 + 0.5, turn: 0.2)
        s.drum(m - 1.6, barn.z1 + 0.45, Site.timber)
        s.trees += [([d * -0.2 + 0.3, 0, 5.9], .broad, 1.1, true), ([d * 5, 0, -2], .broad, 0.8, false)]
    }
}
