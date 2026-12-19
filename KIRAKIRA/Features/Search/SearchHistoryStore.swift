import Foundation

@MainActor
final class SearchHistoryStore {
    private static let limit = 30

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func entries(owner: String) -> [SearchHistoryEntry] {
        let key = storageKey(owner: owner)
        guard let data = defaults.data(forKey: key) else { return [] }
        guard let decoded = try? JSONDecoder().decode([SearchHistoryEntry].self, from: data) else {
            defaults.removeObject(forKey: key)
            return []
        }
        let entries = Array(normalize(decoded).prefix(Self.limit))
        if decoded.count > Self.limit {
            save(entries, owner: owner)
        }
        return entries
    }

    @discardableResult
    func record(_ entry: SearchHistoryEntry, owner: String, replacing previousID: String? = nil) -> [SearchHistoryEntry]
    {
        var entries = entries(owner: owner)
        guard let normalized = normalize([entry]).first else { return entries }
        if let previousID, entries.first?.id == previousID { entries.removeFirst() }
        entries.removeAll { $0.id == normalized.id }
        entries.insert(normalized, at: 0)
        if entries.count > Self.limit {
            entries = Array(entries.prefix(Self.limit))
        }
        save(entries, owner: owner)
        return entries
    }

    @discardableResult
    func remove(id: String, owner: String) -> [SearchHistoryEntry] {
        var entries = entries(owner: owner)
        entries.removeAll { $0.id == id }
        save(entries, owner: owner)
        return entries
    }

    func clear(owner: String) {
        defaults.removeObject(forKey: storageKey(owner: owner))
    }

    private func storageKey(owner: String) -> String {
        "searchHistory.\(owner)"
    }

    private func normalize(_ entries: [SearchHistoryEntry]) -> [SearchHistoryEntry] {
        entries.compactMap { entry in
            if let keyword = entry.keyword {
                let trimmed = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { return nil }
                return SearchHistoryEntry(keyword: trimmed, tags: [])
            }
            var seen = Set<Int>()
            let tags = entry.tags.filter { $0.tagId > 0 && seen.insert($0.tagId).inserted }
            guard !tags.isEmpty else { return nil }
            return SearchHistoryEntry(keyword: nil, tags: tags)
        }
    }

    private func save(_ entries: [SearchHistoryEntry], owner: String) {
        let key = storageKey(owner: owner)
        guard let data = try? JSONEncoder().encode(entries) else {
            defaults.removeObject(forKey: key)
            return
        }
        defaults.set(data, forKey: key)
    }
}
