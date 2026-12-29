import Foundation

/// Remembers which place each track got, so a cover that comes late next time cannot change it.
/// Keeps only a hash of the track's details and the place, on this Mac. The oldest are dropped.
final class GardenMemory {
    private static let key = "gardenPlaces"
    private let defaults: UserDefaults
    private let limit: Int
    private var places: [String: GardenSetting] = [:]
    private var order: [String] = []

    init(defaults: UserDefaults = .standard, limit: Int = 2000) {
        (self.defaults, self.limit) = (defaults, limit)
        for line in defaults.stringArray(forKey: Self.key) ?? [] {
            let parts = line.split(separator: "=", maxSplits: 1).map(String.init)
            guard parts.count == 2, let place = GardenSetting(rawValue: parts[1]), places[parts[0]] == nil else { continue }
            places[parts[0]] = place
            order.append(parts[0])
        }
    }

    func place(for track: UInt64) -> GardenSetting? { places[String(track, radix: 16)] }

    func remember(_ place: GardenSetting, for track: UInt64) {
        let name = String(track, radix: 16)
        guard places[name] != place else { return }
        if places.updateValue(place, forKey: name) == nil { order.append(name) }
        while order.count > limit { places[order.removeFirst()] = nil }
        defaults.set(order.map { "\($0)=\(places[$0]!.rawValue)" }, forKey: Self.key)
    }
}
