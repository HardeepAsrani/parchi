import Foundation

/// Picks which saved items to send with a question ("what's the plumber's
/// number?"). With few items, all of them go; with many, the ones sharing
/// words with the question, then the most recent.
public enum Retrieval {
    public static func relevantItems(for question: String, in items: [Item], limit: Int = 40) -> [Item] {
        let newestFirst = items.sorted { $0.createdAt > $1.createdAt }
        guard items.count > limit else { return newestFirst }

        let words = keywords(in: question)
        let scored = newestFirst.map { item in (item, score(item, words)) }
        let matches = scored.filter { $0.1 > 0 }.sorted { $0.1 > $1.1 }.map(\.0)
        let rest = newestFirst.filter { item in !matches.contains { $0.id == item.id } }
        return Array((matches + rest).prefix(limit))
    }

    /// Saved items related to this one, for drafting: the ones sharing a
    /// person, a place or a meaningful word, best match first. Done and
    /// archived items count too: an old capture is still useful context.
    public static func related(to item: Item, in items: [Item], limit: Int = 8) -> [Item] {
        let words = keywords(in: [item.title, item.details ?? ""].joined(separator: " ")).subtracting(actionWords)
        let people = Set(item.entities.people.flatMap { keywords(in: $0) })
        let places = Set(item.entities.places.flatMap { keywords(in: $0) })

        let scored: [(Item, Int)] = items.compactMap { other in
            guard other.id != item.id else { return nil }
            let text = ([other.title, other.details ?? "", other.label ?? ""] + other.entities.allValues).joined(separator: " ")
            let otherWords = keywords(in: text)
            // A shared person or place counts more than a shared word.
            let score = 3 * people.intersection(otherWords).count
                + 2 * places.intersection(otherWords).count
                + words.intersection(otherWords).count
            return score > 0 ? (other, score) : nil
        }
        return scored
            .sorted { $0.1 != $1.1 ? $0.1 > $1.1 : $0.0.createdAt > $1.0.createdAt }
            .prefix(limit)
            .map(\.0)
    }

    /// Verbs that say what to do, not what it's about: "invite" shouldn't
    /// match every other invitation.
    static let actionWords: Set<String> = [
        "invite", "remind", "reply", "ask", "call", "email", "message", "text", "tell", "follow", "thank",
        "send", "buy", "get", "pay", "book", "check", "find", "write",
    ]

    static func score(_ item: Item, _ words: Set<String>) -> Int {
        let text = ([item.title, item.details ?? "", item.label ?? "", item.type.rawValue] + item.entities.allValues)
            .joined(separator: " ")
        let itemWords = keywords(in: text)
        return words.reduce(0) { total, word in
            total + (itemWords.contains { $0 == word || $0.hasPrefix(word) || word.hasPrefix($0) } ? 1 : 0)
        }
    }

    /// Lowercased words of 3+ letters, minus common filler, with a trailing
    /// possessive or plural "s" removed ("plumber's" and "plumbers" → "plumber").
    static func keywords(in text: String) -> Set<String> {
        let words = text.lowercased()
            .replacingOccurrences(of: "’", with: "'")
            .components(separatedBy: CharacterSet.alphanumerics.inverted.subtracting(CharacterSet(charactersIn: "'")))
            .map { word -> String in
                var w = word.trimmingCharacters(in: CharacterSet(charactersIn: "'"))
                if w.hasSuffix("'s") { w.removeLast(2) }
                return w
            }
            .filter { $0.count >= 3 && !stopWords.contains($0) }
        return Set(words.map { $0.count > 3 && $0.hasSuffix("s") && !$0.hasSuffix("ss") ? String($0.dropLast()) : $0 })
    }

    static let stopWords: Set<String> = [
        "the", "and", "what", "whats", "what's", "was", "were", "that", "this", "for", "with", "did", "does",
        "need", "needed", "have", "has", "had", "who", "whose", "when", "where", "which", "how", "about",
        "from", "can", "you", "your", "his", "her", "their", "there", "is", "are", "again", "remind", "tell",
    ]
}
