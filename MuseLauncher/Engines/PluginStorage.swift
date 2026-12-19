import Foundation

/// Per-plugin isolated KV storage matching upstream `PluginStorage.java`.
public final class PluginStorage {
    public static let maxStoreBytes = 512 * 1024
    public static let maxKeyLength = 128

    private let fileURL: URL
    private let lock = NSLock()
    private var map: [String: String] = [:]

    public init(dataDir: URL) {
        try? FileManager.default.createDirectory(at: dataDir, withIntermediateDirectories: true)
        self.fileURL = dataDir.appendingPathComponent("storage.json")
        load()
    }

    public func get(_ key: String) -> String? {
        lock.lock()
        defer { lock.unlock() }
        return map[key]
    }

    @discardableResult
    public func set(_ key: String, _ value: String) -> Bool {
        guard !key.isEmpty, key.count <= Self.maxKeyLength else { return false }
        lock.lock()
        defer { lock.unlock() }
        let old = map[key]
        map[key] = value
        if let data = try? JSONSerialization.data(withJSONObject: map, options: []),
           data.count <= Self.maxStoreBytes {
            try? data.write(to: fileURL, options: .atomic)
            return true
        }
        if let old { map[key] = old } else { map.removeValue(forKey: key) }
        return false
    }

    @discardableResult
    public func remove(_ key: String) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard map.removeValue(forKey: key) != nil else { return false }
        persistLocked()
        return true
    }

    @discardableResult
    public func clear() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        map.removeAll()
        persistLocked()
        return true
    }

    public func snapshot() -> [String: String] {
        lock.lock()
        defer { lock.unlock() }
        return map
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return
        }
        var parsed: [String: String] = [:]
        for (k, v) in obj {
            if let s = v as? String { parsed[k] = s }
            else { parsed[k] = String(describing: v) }
        }
        map = parsed
    }

    private func persistLocked() {
        guard let data = try? JSONSerialization.data(withJSONObject: map, options: []) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}
