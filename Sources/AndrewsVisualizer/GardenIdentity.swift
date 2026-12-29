import Foundation

/// Small seeded generator (SplitMix64). Swift's own hashing changes on every launch.
struct GardenRandom: RandomNumberGenerator {
    private var state: UInt64
    init(_ seed: UInt64) { state = seed }

    /// Separate named streams, so adding flowers cannot rearrange buildings.
    init(_ seed: UInt64, stream: String) { state = stableHash(stream, from: seed) }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    mutating func unit() -> Float { Float(next() >> 40) / Float(1 << 24) }
    mutating func range(_ low: Float, _ high: Float) -> Float { low + (high - low) * unit() }
    mutating func int(_ range: ClosedRange<Int>) -> Int { range.lowerBound + Int(next() % UInt64(range.count)) }
    mutating func chance(_ p: Float) -> Bool { unit() < p }
    mutating func pick<T>(_ items: [T]) -> T { items[Int(next() % UInt64(items.count))] }
}

/// FNV-1a. The same text gives the same number on every launch.
func stableHash(_ text: String, from seed: UInt64 = 0xCBF2_9CE4_8422_2325) -> UInt64 {
    var h = seed ^ 0x51_7C_C1_B7_27_22_0A_95
    for byte in text.utf8 { h = (h ^ UInt64(byte)) &* 0x0000_0100_0000_01B3 }
    return h
}

enum GardenGenre: String, CaseIterable {
    case jazz, electronic, rock, classical, hiphop, rnb, soul, funk, indie, ambient, metal, reggae, country, other

    private static let library: [(GardenGenre, String)] = [
        (.jazz, "jazz|blues|swing|bebop|bossa nova|big band|ragtime"),
        (.electronic, "electronic|electronica|electro|dance|house|techno|trance|edm|dubstep|drum and bass|synthpop|synthwave|idm|garage house|disco"),
        (.rock, "rock|hard rock|punk|grunge|rock and roll|post punk"),
        (.classical, "classical|baroque|opera|orchestral|chamber music|choral|classical crossover|original score|romantic era"),
        (.hiphop, "hip hop|hiphop|rap|trap|grime"),
        (.rnb, "rnb|r and b|rhythm and blues|rhythm blues"),
        (.soul, "soul|neo soul|neosoul|motown"),
        (.funk, "funk|p funk"),
        (.indie, "indie|indie rock|indie pop|indie folk|alternative|alternative rock|folk|folk rock|singer songwriter|singer|shoegaze|dream pop"),
        (.ambient, "ambient|new age|drone|chillout|downtempo|meditation"),
        (.metal, "metal|heavy metal|death metal|black metal|metalcore|thrash|doom"),
        (.reggae, "reggae|ska|dub|dancehall|reggaeton|roots reggae|calypso|soca"),
        (.country, "country|country rock|americana|bluegrass|honky tonk|western swing"),
    ]
    private static let aliases: [(String, GardenGenre)] = library.flatMap { genre, names in
        names.split(separator: "|").map { (String($0), genre) }
    }

    /// Understands common aliases. In a mixed label the first recognized part wins, and
    /// within a part the longest match wins ("Indie Rock" is indie). Nil if unrecognized.
    init?(label: String) {
        var text = GardenIdentity.normalize(label)
        for (from, to) in [("rhythm & blues", "rnb"), ("r&b", "rnb"), ("r & b", "rnb"), ("rock & roll", "rock and roll"), ("rock 'n' roll", "rock and roll"),
                           ("drum & bass", "drum and bass"), ("singer/songwriter", "singer songwriter")] {
            text = text.replacingOccurrences(of: from, with: to)
        }
        for part in text.split(whereSeparator: { "/,;|&+".contains($0) }) {
            let words = " " + part.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).joined(separator: " ") + " "
            var best: (length: Int, at: String.Index, genre: GardenGenre)?
            for (name, genre) in Self.aliases {
                guard let found = words.range(of: " \(name) ") else { continue }
                if best == nil || name.count > best!.length || (name.count == best!.length && found.lowerBound < best!.at) {
                    best = (name.count, found.lowerBound, genre)
                }
            }
            if let best { self = best.genre; return }
        }
        return nil
    }
}

/// Which world a song gets. Depends only on the song's details and its cover, if that came in time
/// (see `Garden.setSong`), never on the position or the sound.
struct GardenIdentity: Equatable {
    let album: UInt64
    let track: UInt64
    let genre: GardenGenre

    let setting: GardenSetting
    let growth: GardenStyle

    init(_ song: Track, cover: SIMD3<Float>? = nil, selection: GardenSetting? = nil) {
        let artist = Self.normalize(song.artist), record = Self.normalize(song.album)
        let owner = Self.normalize(song.albumArtist)
        album = stableHash([owner.isEmpty ? artist : owner, record].joined(separator: "\u{1F}"))
        track = stableHash([artist, Self.normalize(song.title), song.id].joined(separator: "\u{1F}"), from: album)
        genre = GardenGenre(label: song.genre) ?? .other
        setting = selection ?? GardenSetting.pick(for: genre, seed: track, bpm: song.bpm, cover: cover)
        growth = GardenStyle.choose(seed: track, setting: setting)
    }

    static func normalize(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
