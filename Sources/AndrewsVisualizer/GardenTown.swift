import simd

extension GardenKits {
    /// A dusty main street: a saloon, a general store and a post office behind tall false fronts.
    static func town(_ s: inout Site, _ look: inout GardenRandom, _ plan: inout GardenRandom, _ props: inout GardenRandom) {
        let dust = Paint(0.66, 0.53, 0.37), trim = Paint(0.9, 0.86, 0.76), boards = Paint(0.5, 0.37, 0.25)
        let saloon = look.pick([Paint(0.55, 0.24, 0.18), Paint(0.3, 0.42, 0.42), Paint(0.62, 0.45, 0.26)])
        let office = look.pick([Paint(0.78, 0.7, 0.55), Paint(0.5, 0.58, 0.52), Paint(0.72, 0.56, 0.34)])
        let brick = look.pick([Paint(0.6, 0.34, 0.25), Paint(0.54, 0.38, 0.3)]), roof = Paint(0.38, 0.33, 0.31)
        s.ground(.street, walk: (.soil, dust.lit(0.92)), road: (.soil, dust), soil: dust.lit(0.85), field: true, random: &plan)

        // Left to right, or mirrored: saloon, store, post office.
        let flip = plan.chance(0.5), front: Float = 0.2, gap: Float = 0.3
        let widths = [plan.range(4.3, 4.7), plan.range(3.5, 3.8)]
        func plot(from a: Float, width w: Float, depth: Float) -> Plot {
            flip ? Plot(x0: -a - w, z0: front - depth, x1: -a, z1: front) : Plot(x0: a, z0: front - depth, x1: a + w, z1: front)
        }
        let big = plot(from: -5.9, width: widths[0], depth: plan.range(4.4, 5))
        let store = plot(from: -5.9 + widths[0] + gap, width: widths[1], depth: plan.range(4, 4.6))
        let small = plot(from: -5.9 + widths[0] + widths[1] + 2 * gap, width: 11.8 - widths[0] - widths[1] - 2 * gap, depth: 2.5)

        /// The tall front that makes a small building look grand, with a signboard across it.
        func falseFront(_ p: Plot, _ top: Float, rise: Float, _ material: GardenMaterial, _ paint: Paint, accent: Int) {
            let m = p.middle.x, half = p.width / 2, z0 = p.z1 - 0.17, z1 = p.z1 + 0.02
            s.mesh.box([p.x0 - 0.03, top, z0], [p.x1 + 0.03, top + rise, z1], material, paint)
            s.mesh.box([p.x0 - 0.08, top + rise, z0 - 0.05], [p.x1 + 0.08, top + rise + 0.1, z1 + 0.1], .wood, trim)
            s.mesh.box([m - half * 0.5, top + rise + 0.1, z0], [m + half * 0.5, top + rise + 0.42, z1], material, paint)
            s.mesh.box([m - half * 0.55, top + rise + 0.42, z0 - 0.05], [m + half * 0.55, top + rise + 0.52, z1 + 0.1], .wood, trim)
            s.mesh.box([m - half * 0.74, top + 0.2, z1], [m + half * 0.74, top + rise - 0.12, z1 + 0.07], .wood, trim)
            s.mesh.box([m - half * 0.7, top + 0.25, z1], [m + half * 0.7, top + rise - 0.17, z1 + 0.1], .plain, Paint(0.4, 0.26, 0.2).album(accent, 0.6))
            // Raised bars stand in for lettering.
            let n = 6
            for i in 0..<n {
                let a = m - half * 0.56 + half * 1.12 * Float(i) / Float(n)
                s.mesh.box([a, top + 0.34, z1], [a + half * 0.12, top + rise - 0.26, z1 + 0.13], .plain, trim)
            }
            s.cables.append([[p.x0, top + rise + 0.12, z1 + 0.12], [p.x1, top + rise + 0.12, z1 + 0.12]])
        }
        /// A raised boardwalk under a roof on posts.
        func porch(_ p: Plot, posts: Int) {
            let out = p.z1 + 1.2
            s.mesh.box([p.x0, 0, p.z1], [p.x1, 0.13, out], .wood, boards)
            s.mesh.box([p.x0 - 0.06, 1.5, p.z1], [p.x1 + 0.06, 1.6, out + 0.1], .wood, trim, top: (.roof, roof))
            s.solids.append((Plot(x0: p.x0, z0: p.z1, x1: p.x1, z1: out), 0.13))
            for i in 0..<posts {
                let x = p.x0 + 0.12 + (p.width - 0.24) * Float(i) / Float(posts - 1)
                s.mesh.block([x, 0.13, out - 0.08], [0.1, 1.37, 0.1], .wood, trim)
                s.mesh.block([x, 1.32, out - 0.08], [0.3, 0.08, 0.09], .wood, trim)
                if i == 0 || i == posts - 1 {
                    let inward: Float = i == 0 ? 1 : -1
                    s.cables.append([[x, 0.05, out], [x, 1.5, out], [x, 1.64, out + 0.1], [x + inward * p.width * 0.45, 1.64, out + 0.1]])
                }
            }
        }
        func style(_ material: GardenMaterial, _ paint: Paint, _ p: Plot, windows: Int) -> Site.Style {
            .init(wall: material, paint: paint, trim: trim, spacing: (p.width - 0.4) / Float(windows) - 0.01, window: [0.52, 0.72], ledges: false, roof: roof)
        }

        let bigTop = s.building(big, floors: 2, floor: 1.4, style(.wood, saloon, big, windows: 3), entrance: .door, random: &plan)
        falseFront(big, bigTop, rise: 0.95, .wood, saloon, accent: 0)
        porch(big, posts: 4)
        s.railing([big.x0 + 0.05, 1.6, big.z1 + 1.2], [big.x1 - 0.05, 1.6, big.z1 + 1.2], height: 0.5, trim, wood: true)
        let m = big.middle.x, z = big.z1   // swinging doors
        s.mesh.box([m - 0.36, 0.13, z], [m + 0.36, 1.06, z + 0.12], .plain, Site.dark)
        for x in [m - 0.34, m + 0.02] {
            s.mesh.box([x, 0.36, z], [x + 0.32, 0.86, z + 0.17], .wood, Paint(0.62, 0.42, 0.25))
            s.mesh.box([x + 0.06, 0.46, z], [x + 0.26, 0.76, z + 0.19], .wood, Paint(0.48, 0.31, 0.19))
        }
        s.glows.append(([m, 1.25, z + 0.6], 0.6, Site.warm))

        let storeTop = s.building(store, floors: 1, floor: 1.55, style(.brick, brick, store, windows: 3), entrance: .shop, random: &plan)
        falseFront(store, storeTop, rise: 0.8, .brick, brick, accent: 1)
        s.mesh.box([store.x0, 0, store.z1], [store.x1, 0.1, store.z1 + 1.2], .wood, boards)
        s.solids.append((Plot(x0: store.x0, z0: store.z1, x1: store.x1, z1: store.z1 + 1.2), 0.1))
        s.crate(store.x0 + 0.5, store.z1 + 0.5, y: 0.1, size: 0.42, turn: 0.2)
        s.crate(store.x0 + 1, store.z1 + 0.42, y: 0.1, size: 0.34, turn: -0.3)

        let smallTop = s.building(small, floors: 1, floor: 1.4, style(.wood, office, small, windows: 3), entrance: .door, random: &plan)
        falseFront(small, smallTop, rise: 0.7, .wood, office, accent: 2)
        porch(small, posts: 3)

        // The water tower stands in the yard behind the post office.
        s.waterTower(small.middle.x, 0, -4.1, size: plan.range(1.55, 1.75), paint: Paint(0.62, 0.5, 0.38))
        s.drum(small.x0 + 0.3, small.z0 - 0.4, Site.timber)

        // The street: a pickup, hitching rails and barrels.
        s.truck(props.range(-2.2, 2.2), 2.75, y: -0.12, turn: props.chance(0.5) ? 0 : .pi, pickup: true, Paint(0.5, 0.55, 0.52).album(props.int(0...2), 0.45))
        for p in [big, small] {
            let a = p.middle.x - 0.7, b = p.middle.x + 0.7
            for x in [a, b] { s.mesh.block([x, 0, 1.72], [0.09, 0.62, 0.09], .wood, Site.timber) }
            s.mesh.rod([a - 0.12, 0.56, 1.72], [b + 0.12, 0.56, 1.72], 0.045, sides: 5, .wood, Site.timber)
            s.cables.append([[a, 0.02, 1.76], [a, 0.6, 1.76], [b, 0.6, 1.76]])
        }
        s.drum(big.x0 + 0.35, big.z1 + 0.35, y: 0.13, Site.timber)
        s.drum(big.x0 + 0.85, big.z1 + 0.3, y: 0.13, Site.timber, r: 0.2, h: 0.52)
        s.planter(small.x0 + 0.55, small.z1 + 0.25, y: 0.13, w: 0.7, d: 0.3)

        // Across the road: a fence, hay, a bench and strings of lights.
        let d: Float = flip ? -1 : 1
        s.railing([-5.7, 0, 5.6], [-2, 0, 5.6], trim, wood: true)
        s.railing([2.4, 0, 5.6], [5.7, 0, 5.6], trim, wood: true)
        s.bench(0.2, 5.6, turn: .pi)
        for (x, y) in [(Float(3.4), Float(0)), (4.2, 0), (3.8, 0.55)] {
            s.mesh.block([d * x, y, 6.15], [0.75, 0.52, 0.5], .wood, Paint(0.82, 0.66, 0.34))
        }
        let a = s.pole(-5.4, 5.3, height: 4), b = s.pole(5.4, 5.3, height: 4)
        s.wire(a.0, b.0, sag: 0.55)
        s.wire(a.0, [-3.6, flip ? smallTop + 0.6 : bigTop + 0.5, front + 0.1], sag: 0.4, planted: false, bulbs: true)
        s.wire(b.0, [3.6, flip ? bigTop + 0.5 : smallTop + 0.6, front + 0.1], sag: 0.4, planted: false, bulbs: true)
        s.trees += [([d * -4.2, 0, 6.2], .broad, 1, true), ([d * 1.6, 0, -5.6], .broad, 0.85, false)]
    }
}
