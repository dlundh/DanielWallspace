import Foundation
import NaturalLanguage

/// Finds wallpapers by title, description, or related meaning ("storm" finds rain). Runs entirely on this Mac.
enum Search {
    private static let embedding = NLEmbedding.wordEmbedding(for: .english)

    static func run(_ query: String, in items: [Item]) -> [Item] {
        let wanted = words(query)
        guard !wanted.isEmpty else { return items }
        return items.enumerated().compactMap { i, item -> (Int, Double, Item)? in
            var text = item.name + " " + (item.details ?? "")
            if case .scene(let s) = item.source, Scenes.all.indices.contains(s) { text += " " + Scenes.all[s].name + " " + Scenes.all[s].keywords }
            let have = words(text)
            var total = 0.0
            for w in wanted {
                guard let best = have.map({ score(w, $0) }).max(), best > 0 else { return nil }   // every word must match
                total += best
            }
            return (i, total, item)
        }
        .sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0 < $1.0 }
        .map(\.2)
    }

    private static func score(_ query: String, _ word: String) -> Double {
        if word == query { return 3 }
        if word.hasPrefix(query) { return 2 }
        guard query.count > 2, word.count > 2, let embedding, embedding.contains(query), embedding.contains(word) else { return 0 }
        let d = embedding.distance(between: query, and: word)
        return d < 0.85 ? 1 - d / 2 : 0
    }

    private static let skip: Set<String> = ["a", "an", "the", "of", "with", "and", "in", "on", "at", "for", "its"]
    private static func words(_ s: String) -> [String] {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty && !skip.contains($0) }
    }
}
