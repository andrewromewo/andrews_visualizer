import Foundation

/// Places are shared across genres.
enum GardenSetting: String, CaseIterable {
    case penthouse = "Skyline Penthouse"
    case lounge = "Rooftop Lounge"
    case villa = "Poolside Villa"
    case brownstone = "Brownstones"
    case cafe = "Café Street"
    case arcade = "Stone Courtyard"
    case coast = "Coastal Village"
    case pond = "Reflecting Pools"
    case neon = "Neon District"
    case railway = "Rail Yard"
    case foundry = "Old Foundry"
    case farm = "Farmstead"
    case town = "Country Town"
    case court = "Basketball Court"

    /// Start with overlapping shortlists. Bias the draw with stable musical and
    /// visual cues, never the instantaneous level or where playback started.
    static func pick(for genre: GardenGenre, seed: UInt64, bpm: Int?, cover: SIMD3<Float>?) -> Self {
        // A separate draw keeps the court rare across all genres and stable on replay.
        var court = GardenRandom(seed, stream: "court")
        if court.chance(0.03) { return .court }

        var options: [(Self, Int)]
        switch genre {
        case .rnb: options = [(.penthouse, 35), (.lounge, 25), (.villa, 20), (.coast, 10), (.cafe, 10)]
        case .hiphop: options = [(.penthouse, 25), (.lounge, 25), (.villa, 15), (.brownstone, 15), (.neon, 10), (.cafe, 10)]
        case .jazz: options = [(.lounge, 25), (.brownstone, 20), (.penthouse, 20), (.villa, 15), (.cafe, 10), (.arcade, 10)]
        case .soul: options = [(.cafe, 25), (.brownstone, 20), (.lounge, 20), (.villa, 20), (.penthouse, 15)]
        case .funk: options = [(.lounge, 30), (.neon, 25), (.coast, 20), (.penthouse, 15), (.villa, 10)]
        case .electronic: options = [(.neon, 55), (.penthouse, 20), (.lounge, 15), (.pond, 10)]
        case .rock: options = [(.railway, 55), (.brownstone, 15), (.lounge, 15), (.foundry, 15)]
        case .indie: options = [(.cafe, 50), (.brownstone, 20), (.lounge, 15), (.coast, 15)]
        case .ambient: options = [(.pond, 55), (.villa, 25), (.penthouse, 20)]
        case .classical: options = [(.arcade, 60), (.villa, 20), (.pond, 20)]
        case .reggae: options = [(.coast, 55), (.villa, 25), (.lounge, 20)]
        case .country: options = [(.farm, 45), (.town, 40), (.railway, 15)]
        case .metal: options = [(.foundry, 55), (.railway, 25), (.neon, 20)]
        // Nothing to go on, as with every Spotify song, so anywhere is possible.
        case .other: options = allCases.filter { $0 != .court }.map { ($0, 10) }
        }
        for i in options.indices {
            let place = options[i].0
            if let c = cover {
                let light = c.x * 0.21 + c.y * 0.72 + c.z * 0.07
                if light < 0.32 && [.penthouse, .neon].contains(place) { options[i].1 *= 2 }
                if light > 0.62 && [.villa, .coast, .arcade].contains(place) { options[i].1 *= 2 }
                if c.x - c.z > 0.12 && [.lounge, .cafe].contains(place) { options[i].1 += 10 }
            }
            if let bpm, bpm > 0 {
                if bpm < 90 && [.penthouse, .pond, .villa].contains(place) { options[i].1 += 15 }
                if bpm >= 115 && [.lounge, .neon, .coast].contains(place) { options[i].1 += 15 }
            }
        }
        var rng = GardenRandom(seed, stream: "setting")
        var draw = rng.int(1...options.reduce(0) { $0 + $1.1 })
        for (place, weight) in options {
            draw -= weight
            if draw <= 0 { return place }
        }
        return options[0].0
    }
}

enum GardenStyle {
    case reclaimed, cultivated, luminous

    static func choose(seed: UInt64, setting: GardenSetting) -> Self {
        var random = GardenRandom(seed, stream: "growth")
        switch setting {
        case .villa, .penthouse, .lounge: return random.chance(0.22) ? .luminous : .cultivated
        case .neon: return .luminous
        case .railway, .foundry: return .reclaimed
        default: return random.pick([.reclaimed, .cultivated, .luminous])
        }
    }
}
