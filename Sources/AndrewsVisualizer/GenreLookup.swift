import Foundation

/// Finds the genre of a Spotify song, which Spotify does not share, so the garden can suit it.
/// Sends the artist and title to Apple's public song search, and remembers each answer on this Mac.
final class GenreLookup {
    typealias Fetch = (URL, @escaping (Data?) -> Void) -> Void
    private static let settingKey = "genreLookup", answersKey = "spotifyGenres", limit = 2000

    private let defaults: UserDefaults
    private let fetch: Fetch
    private var answers: [String: String] = [:]   // empty if Apple did not know the song
    private var order: [String] = []

    /// On unless switched off in the menu. Genres found earlier are used either way.
    var isOn: Bool {
        get { defaults.object(forKey: Self.settingKey) as? Bool ?? true }
        set { defaults.set(newValue, forKey: Self.settingKey) }
    }

    init(defaults: UserDefaults = .standard, fetch: @escaping Fetch = GenreLookup.download) {
        (self.defaults, self.fetch) = (defaults, fetch)
        for line in defaults.stringArray(forKey: Self.answersKey) ?? [] {
            let parts = line.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
            guard parts.count == 2, answers.updateValue(parts[1], forKey: parts[0]) == nil else { continue }
            order.append(parts[0])
        }
    }

    /// The genre found earlier, or an empty text if the search did not know the song. Nil if never asked.
    func known(_ track: Track) -> String? { Self.applies(to: track) ? answers[Self.key(track)] : nil }

    /// Whether a search would be made for this song. Adverts, podcasts and local files are never sent.
    func wants(_ track: Track) -> Bool { isOn && Self.applies(to: track) && known(track) == nil }

    /// Searches still out for one song, which can overlap after leaving it and coming back.
    private struct Open {
        var searches = 0
        var replies: [(String?) -> Void] = []
    }
    private var open: [String: Open] = [:]

    /// Main thread only. Replies there with the first genre any search for this song finds,
    /// or nil once they have all ended without one.
    func find(_ track: Track, then reply: @escaping (String?) -> Void) {
        guard wants(track), let url = Self.search(for: track) else { return reply(nil) }
        open[Self.key(track), default: Open()].searches += 1
        open[Self.key(track)]!.replies.append(reply)
        fetch(url) { data in
            DispatchQueue.main.async { self.finish(track, genre: data.flatMap { Self.genre(in: $0, for: track) }) }
        }
    }

    /// `genre` is empty if the search did not know the song, and nil if it failed.
    private func finish(_ track: Track, genre: String?) {
        let key = Self.key(track)
        guard var all = open[key] else { return }
        all.searches -= 1
        // A failure is not remembered, so the song can be tried again.
        if let genre { remember(genre, for: track) }
        let found = genre.flatMap { $0.isEmpty ? nil : $0 }, replies = all.replies
        let done = found != nil || all.searches == 0
        if done { all.replies = [] }
        open[key] = all.searches == 0 ? nil : all
        if done { replies.forEach { $0(found) } }
    }

    private func remember(_ genre: String, for track: Track) {
        let key = Self.key(track)
        if answers[key]?.isEmpty == false { return }   // the first genre found stays, like the garden it chose
        if answers.updateValue(genre, forKey: key) == nil { order.append(key) }
        while order.count > Self.limit { answers[order.removeFirst()] = nil }
        defaults.set(order.map { "\($0)=\(answers[$0]!)" }, forKey: Self.answersKey)
    }

    private static func applies(to track: Track) -> Bool {
        track.player == .spotify && track.id.hasPrefix("spotify:track:") && track.genre.isEmpty && !track.title.isEmpty && !track.artist.isEmpty
    }
    private static func key(_ track: Track) -> String { String(stableHash(track.id), radix: 16) }

    static func search(for track: Track) -> URL? {
        var parts = URLComponents(string: "https://itunes.apple.com/search")!
        parts.queryItems = [.init(name: "term", value: "\(track.artist) \(plain(track.title))"), .init(name: "entity", value: "song"), .init(name: "limit", value: "10")]
        return parts.url
    }

    /// The title without notes such as "(feat. Someone)" or "- 2011 Remaster", which can hide a match.
    static func plain(_ title: String) -> String {
        var text = title
        if let dash = text.range(of: " - ") { text = String(text[..<dash.lowerBound]) }
        text = text.replacingOccurrences(of: #"\s*[\(\[][^\)\]]*[\)\]]"#, with: "", options: .regularExpression)
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? title : trimmed
    }

    /// Only trusts results by exactly this artist, preferring the same song. An artist credited alongside
    /// others counts only for the same song. Nil if the reply makes no sense.
    static func genre(in data: Data, for track: Track) -> String? {
        struct Reply: Decodable {
            struct Song: Decodable { var artistName: String?, trackName: String?, primaryGenreName: String? }
            var results: [Song]
        }
        guard let reply = try? JSONDecoder().decode(Reply.self, from: data) else { return nil }
        func simple(_ text: String) -> String { GardenIdentity.normalize(text).filter { $0.isLetter || $0.isNumber } }
        let artist = simple(track.artist), title = simple(plain(track.title))
        guard !artist.isEmpty else { return "" }
        func isSong(_ s: Reply.Song) -> Bool { !title.isEmpty && simple(plain(s.trackName ?? "")) == title }
        func credits(_ s: Reply.Song) -> [String] {
            (s.artistName ?? "").replacingOccurrences(of: #"(?i)\s*(,|&|\b(feat|ft|featuring|with|and|x)\b\.?)\s*"#, with: "\n", options: .regularExpression)
                .components(separatedBy: "\n").map(simple)
        }
        let same = reply.results.filter { simple($0.artistName ?? "") == artist }
        let match = same.first(where: isSong) ?? reply.results.first { isSong($0) && credits($0).contains(artist) } ?? same.first
        return match?.primaryGenreName ?? ""
    }

    /// Keeps no cookies or cache.
    private static func download(_ url: URL, then reply: @escaping (Data?) -> Void) {
        var request = URLRequest(url: url, timeoutInterval: 6)
        request.setValue("Visualizer", forHTTPHeaderField: "User-Agent")   // instead of the app and system versions
        let session = URLSession(configuration: .ephemeral)
        session.dataTask(with: request) { data, response, _ in
            reply((response as? HTTPURLResponse)?.statusCode == 200 ? data : nil)
        }.resume()
        session.finishTasksAndInvalidate()
    }
}
