import Foundation

/// Generic LRU registry with bounded capacity matching upstream `LruAccountRegistry.java`.
public final class LruAccountRegistry<T> {
    public let maxAlive: Int
    private var entries: [Int64: T] = [:]
    private var order: [Int64] = [] // oldest at index 0, newest at end

    public init(maxAlive: Int) {
        self.maxAlive = max(1, maxAlive)
    }

    public func get(_ id: Int64) -> T? {
        guard let value = entries[id] else { return nil }
        moveToEnd(id)
        return value
    }

    public func peek(_ id: Int64) -> T? {
        entries[id]
    }

    public func put(_ id: Int64, _ value: T) {
        entries[id] = value
        moveToEnd(id)
    }

    @discardableResult
    public func remove(_ id: Int64) -> T? {
        order.removeAll { $0 == id }
        return entries.removeValue(forKey: id)
    }

    public func contains(_ id: Int64) -> Bool {
        entries[id] != nil
    }

    public var count: Int {
        entries.count
    }

    public func snapshot() -> [Int64: T] {
        entries
    }

    public func touchAndEvict(_ id: Int64, _ value: T) -> [Int64] {
        entries[id] = value
        moveToEnd(id)
        var evicted: [Int64] = []
        while entries.count > maxAlive, let eldest = order.first {
            if eldest == id { break }
            order.removeFirst()
            entries.removeValue(forKey: eldest)
            evicted.append(eldest)
        }
        return evicted
    }

    public func removeAll() -> [Int64: T] {
        let old = entries
        entries.removeAll()
        order.removeAll()
        return old
    }

    private func moveToEnd(_ id: Int64) {
        order.removeAll { $0 == id }
        order.append(id)
    }
}
