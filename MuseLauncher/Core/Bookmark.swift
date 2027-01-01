import Foundation

/// Global bookmark shared across all isolated accounts.
public struct Bookmark: Identifiable, Codable, Equatable, Hashable {
    public let id: String
    public var title: String
    public var url: String
    public var createdAt: TimeInterval

    public var host: String {
        MuseUrlHelper.shortSiteLabel(for: url)
    }

    public init(
        id: String = UUID().uuidString,
        title: String,
        url: String,
        createdAt: TimeInterval = Date().timeIntervalSince1970
    ) {
        self.id = id
        self.title = title
        self.url = url
        self.createdAt = createdAt
    }
}

/// Persistent store for global bookmarks shared across all accounts.
public final class BookmarksStore {
    private static let keyBookmarks = "global.bookmarks.v1"

    private let kv: KeyValueStore
    public private(set) var bookmarks: [Bookmark] = []

    public init(store: KeyValueStore = UserDefaultsStore()) {
        self.kv = store
        load()
    }

    private func load() {
        guard let raw = kv.string(forKey: Self.keyBookmarks),
              let data = raw.data(using: .utf8),
              let decoded = try? JSONDecoder().decode([Bookmark].self, from: data) else {
            bookmarks = []
            return
        }
        bookmarks = decoded.compactMap { item in
            guard let normalized = MuseUrlHelper.normalizeUserInputURL(item.url) else {
                return nil
            }
            let trimmedTitle = item.title.trimmingCharacters(in: .whitespacesAndNewlines)
            return Bookmark(
                id: item.id,
                title: trimmedTitle.isEmpty ? MuseUrlHelper.shortSiteLabel(for: normalized) : trimmedTitle,
                url: normalized,
                createdAt: item.createdAt
            )
        }
    }

    private func save() {
        let arr: [[String: Any]] = bookmarks.map { bm in
            [
                "id": bm.id,
                "title": bm.title,
                "url": bm.url,
                "createdAt": bm.createdAt
            ]
        }
        guard let data = try? JSONSerialization.data(withJSONObject: arr, options: [.withoutEscapingSlashes]),
              let raw = String(data: data, encoding: .utf8) else {
            return
        }
        kv.set(raw, forKey: Self.keyBookmarks)
    }

    public func containsURL(_ rawURL: String?) -> Bool {
        guard let normalized = MuseUrlHelper.normalizeUserInputURL(rawURL) else {
            return false
        }
        return bookmarks.contains { $0.url == normalized }
    }

    @discardableResult
    public func add(title: String, url: String) -> Bookmark? {
        guard let normalized = MuseUrlHelper.normalizeUserInputURL(url) else {
            return nil
        }
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalTitle = trimmedTitle.isEmpty ? MuseUrlHelper.shortSiteLabel(for: normalized) : trimmedTitle

        if let existingIdx = bookmarks.firstIndex(where: { $0.url == normalized }) {
            bookmarks[existingIdx].title = finalTitle
            let updated = bookmarks[existingIdx]
            save()
            return updated
        }

        let created = Bookmark(title: finalTitle, url: normalized)
        bookmarks.insert(created, at: 0)
        save()
        return created
    }

    @discardableResult
    public func update(_ updated: Bookmark) -> Bool {
        guard let idx = bookmarks.firstIndex(where: { $0.id == updated.id }),
              let normalized = MuseUrlHelper.normalizeUserInputURL(updated.url) else {
            return false
        }
        let trimmedTitle = updated.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalTitle = trimmedTitle.isEmpty ? MuseUrlHelper.shortSiteLabel(for: normalized) : trimmedTitle
        bookmarks[idx] = Bookmark(
            id: updated.id,
            title: finalTitle,
            url: normalized,
            createdAt: updated.createdAt
        )
        save()
        return true
    }

    public func delete(id: String) {
        let before = bookmarks.count
        bookmarks.removeAll { $0.id == id }
        if bookmarks.count != before {
            save()
        }
    }

    public func replaceAll(_ items: [Bookmark]) {
        bookmarks = items.compactMap { item in
            guard let normalized = MuseUrlHelper.normalizeUserInputURL(item.url) else { return nil }
            let trimmedTitle = item.title.trimmingCharacters(in: .whitespacesAndNewlines)
            return Bookmark(
                id: item.id,
                title: trimmedTitle.isEmpty ? MuseUrlHelper.shortSiteLabel(for: normalized) : trimmedTitle,
                url: normalized,
                createdAt: item.createdAt
            )
        }
        save()
    }

    public func merge(_ items: [Bookmark]) {
        for item in items {
            guard let normalized = MuseUrlHelper.normalizeUserInputURL(item.url) else { continue }
            let trimmedTitle = item.title.trimmingCharacters(in: .whitespacesAndNewlines)
            let finalTitle = trimmedTitle.isEmpty ? MuseUrlHelper.shortSiteLabel(for: normalized) : trimmedTitle
            if let idx = bookmarks.firstIndex(where: { $0.id == item.id || $0.url == normalized }) {
                bookmarks[idx].title = finalTitle
                bookmarks[idx].url = normalized
            } else {
                bookmarks.append(Bookmark(id: item.id, title: finalTitle, url: normalized, createdAt: item.createdAt))
            }
        }
        save()
    }

    public func move(fromOffsets source: IndexSet, toOffset destination: Int) {
        var copy = bookmarks
        let moving = source.sorted().map { copy[$0] }
        for index in source.sorted(by: >) {
            copy.remove(at: index)
        }
        let adjusted = destination - source.filter { $0 < destination }.count
        let clamped = max(0, min(adjusted, copy.count))
        copy.insert(contentsOf: moving, at: clamped)
        bookmarks = copy
        save()
    }
}
