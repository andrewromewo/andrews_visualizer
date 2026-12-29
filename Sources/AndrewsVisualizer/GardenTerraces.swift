import simd

extension GardenKits {
    static func terrace(_ place: GardenSetting, _ s: inout Site, _ look: inout GardenRandom,
                        _ plan: inout GardenRandom, _ props: inout GardenRandom) {
        s.terraceFloor()
        let villa = place == .villa, lounge = place == .lounge
        let ivory = Paint(0.96, 0.93, 0.84), trim = villa ? ivory : Site.dark
        let teak = look.pick([Site.timber, Paint(0.62, 0.4, 0.24), Paint(0.52, 0.32, 0.19)])
        let glass = Paint(0.19, 0.36, 0.47).album(2, 0.22)
        let accent = Paint(0.91, 0.46, 0.32).album(props.int(0...2), 0.6)
        let light = Site.warm.lit(1)
        if villa {
            s.mesh.box([-5.85,-1.2,-5.85], [5.85,-0.18,5.85], .stone, Site.pale)
        } else {
            for floor in 1...2 {
                let y = -Float(floor) * 1.15 - 0.18
                s.mesh.box([-5.68,y,-5.68], [5.68,y+1.15,5.68], .panorama, glass)
                s.mesh.box([-5.8,y,-5.8], [5.8,y+0.14,5.8], .plain, trim)
            }
            let corners: [Vec3] = [[-5.9,0,-5.9], [5.9,0,-5.9], [5.9,0,5.9], [-5.9,0,5.9]]
            for i in corners.indices { s.railing(corners[i], corners[(i+1)%4], Site.dark) }
        }
        s.mesh.box([-6,-0.23,-6], [6,0,6], .plain, trim, top: villa ? (.paving, Site.pale) : (.wood, teak))
        s.mesh.box([-6.01,-0.17,-6.01], [6.01,-0.13,6.01], .lamp, light)

        // Rear pavilion. Deep eaves, timber fins and a planted roof.
        let edge = plan.range(0.8, 2.1), h: Float = lounge ? 2.2 : 2.65
        func pavilion(_ p: Plot, _ y: Float, _ height: Float) {
            let top = y + height
            s.mesh.box([p.x0,y,p.z0], [p.x1,top,p.z1], .panorama, glass)
            s.mesh.box([p.x0-0.23,top,p.z0-0.23], [p.x1+0.23,top+0.21,p.z1+0.23], .plain, ivory)
            s.mesh.box([p.x0,top-0.07,p.z0], [p.x1+0.08,top,p.z1+0.08], .lamp, light)
            for i in 0..<6 {
                let x = p.x0 + 0.17 + Float(i)*0.2
                s.mesh.block([x,y,p.z1+0.09], [0.1,height,0.21], .wood, teak)
            }
            s.solids.append((p,top+0.21))
            s.cables.append([[p.x0,top+0.23,p.z1+0.24], [p.x1,top+0.23,p.z1+0.24]])
            s.cables.append([[p.x1+0.24,top+0.23,p.z1], [p.x1+0.24,top+0.23,p.z0]])
            s.planter(p.middle.x, p.z1-0.32, y: top+0.21, w: p.width, d: 0.7, trim, .plain)
        }
        pavilion(Plot(x0: -5.4,z0: -5.35,x1: edge,z1: -2.35), 0, h)
        if !lounge {
            pavilion(Plot(x0: -5.4,z0: -2.35,x1: -2.6,z1: villa ? 2.9 : 1.4), 0, h-0.28)
            if villa {
                pavilion(Plot(x0: -5.18,z0: -5.2,x1: -0.8,z1: -3.36), h+0.21, 1.95)
            }
            s.pool(Plot(x0: 1.8,z0: -1.6,x1: 5.55,z1: 5.45), rim: ivory)
            s.ponds.removeAll()
            for x: Float in [-0.85,0.62] {
                s.mesh.block([x,0,3.72], [1,0.21,2.3], .wood, teak)
                s.mesh.block([x,0.21,3.72], [0.94,0.14,2.24], .plain, ivory)
                s.mesh.block([x,0.35,2.92], [0.88,0.13,0.44], .plain, accent)
            }
            s.planter(-4,4.35,w: 3.1,d: 1.7,trim,.plain)
            s.trees.append(([-4.5,0.34,4.3], .palm, 0.88, true))
        } else {
            // Open pergola, suspended lights and a backlit bar.
            for x: Float in [-5.35,1.25] {
                s.mesh.block([x,0,1.75], [0.15,2.6,0.15], .wood, teak)
                s.mesh.block([x,2.52,-0.33], [0.2,0.16,4.55], .wood, teak)
            }
            for i in 0...10 {
                s.mesh.block([-2,2.68,1.85-Float(i)*0.42], [7.1,0.12,0.17], .wood, teak)
            }
            for x: Float in [-5.35,-3.7,-0.35,1.25] {
                s.cables.append([[x,2.81,-2.35],[x,2.81,1.85]])
            }
            for z: Float in [-1.85,0.15,1.75] {
                s.wire([-5.35,2.64,z],[1.25,2.64,z],sag: 0.38, bulbs: true)
            }
            s.mesh.block([-2,0,-1.16],[5.1,0.86,0.67],.wood,teak)
            s.mesh.block([-2,0.8,-1.16],[5.2,0.07,0.77],.lamp,light)
            s.mesh.block([-2,0.87,-1.16],[5.35,0.1,0.89],.plain,ivory)
            for x: Float in [-4,-3,-2,-1,0] {
                s.mesh.rod([x,0,-0.28],[x,0.55,-0.28],0.07,.plain,trim)
                s.mesh.rod([x,0.55,-0.28],[x,0.68,-0.28],0.26,.plain,accent)
            }
            s.cafeTable(3.55,0,accent: 0,umbrella: true)
            s.cafeTable(3.55,3.6,accent: 1,umbrella: false)
            s.planter(5.3,1.6,w: 0.8,d: 7,trim,.plain)
            s.planter(-5,3.7,w: 1.25,d: 3,trim,.plain)
            s.trees.append(([-5,0.34,3.7],.broad,0.77,true))
        }
        // Modular seating and lanterns.
        let x: Float = lounge ? -1.85 : -0.38, z: Float = lounge ? 2.5 : -1.4
        s.mesh.block([x,0,z],[3.56,0.24,1.12],.wood,teak)
        s.mesh.block([x,0.24,z-0.47],[3.52,0.65,0.25],.plain,ivory)
        for dx: Float in [-1.16,0,1.16] {
            s.mesh.block([x+dx,0.24,z+0.1],[1.13,0.24,0.85],.plain,ivory)
            s.mesh.block([x+dx,0.48,z-0.19],[0.54,0.47,0.27],.plain,accent)
        }
        s.mesh.block([x,0,z+1.52],[1.76,0.34,0.81],.wood,teak)
        for dx: Float in [-0.3,0.3] {
            let p = Vec3(x+dx,0.34,z+1.52)
            s.mesh.block(p,[0.17,0.24,0.17],.lamp,light)
            s.glows.append((p+[0,0.15,0],0.34,Site.warm))
        }
        s.planter(3.94,-3.98,w: 3,d: 2.8,trim,.plain)
        s.trees.append(([4.32,0.34,-4.13],.palm,plan.range(0.8,1.12),true))
        s.planter(-0.42,5.42,w: 3.9,d: 0.64,trim,.plain)
    }
}
