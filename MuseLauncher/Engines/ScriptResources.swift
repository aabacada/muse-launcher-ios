import Foundation

/// Loads bundled JavaScript templates extracted verbatim from upstream Android `muse-launcher`.
public enum ScriptResources {
    private static var cache: [String: String] = [:]
    private static let lock = NSLock()

    public static func load(_ name: String) -> String? {
        lock.lock()
        if let hit = cache[name] {
            lock.unlock()
            return hit
        }
        lock.unlock()

        let url = Bundle.main.url(forResource: name, withExtension: "js")
            ?? Bundle.main.url(forResource: name, withExtension: "js", subdirectory: "Scripts")
        guard let url, let text = try? String(contentsOf: url, encoding: .utf8) else {
            return nil
        }

        lock.lock()
        cache[name] = text
        lock.unlock()
        return text
    }

    public static func jsonQuote(_ value: String) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: [value], options: []),
              let arr = String(data: data, encoding: .utf8),
              arr.count >= 2 else {
            return "\"\""
        }
        return String(arr.dropFirst().dropLast())
    }
}
