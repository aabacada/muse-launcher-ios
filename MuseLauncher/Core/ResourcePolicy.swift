import Foundation

/// Memory-aware WebView capacity & cache cleanup policy matching upstream `ResourcePolicy.java`.
public enum ResourcePolicy {
    public static let gb: UInt64 = 1024 * 1024 * 1024
    /// Delay before evicting inactive WebViews when app enters background (3 minutes).
    public static let backgroundEvictDelaySeconds: TimeInterval = 3 * 60
    /// Max age for temporary camera/capture upload files (1 hour).
    public static let captureCacheMaxAgeSeconds: TimeInterval = 60 * 60

    public static func recommendedWebViewCapacity(
        totalMemoryBytes: UInt64 = ProcessInfo.processInfo.physicalMemory,
        lowPowerOrLowMemory: Bool = ProcessInfo.processInfo.isLowPowerModeEnabled
    ) -> Int {
        if lowPowerOrLowMemory || totalMemoryBytes == 0 || totalMemoryBytes < 6 * gb {
            return 2
        }
        return 3
    }

    @discardableResult
    public static func cleanupStaleCacheFiles(
        in dir: URL,
        now: Date = Date(),
        maxAgeSeconds: TimeInterval
    ) -> Int {
        guard maxAgeSeconds >= 0 else { return 0 }
        let fm = FileManager.default
        guard let urls = try? fm.contentsOfDirectory(
            at: dir,
            includingPropertiesForKeys: [.isRegularFileKey, .contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else {
            return 0
        }
        var deleted = 0
        for url in urls {
            guard let vals = try? url.resourceValues(forKeys: [.isRegularFileKey, .contentModificationDateKey]),
                  vals.isRegularFile == true,
                  let modDate = vals.contentModificationDate else {
                continue
            }
            if now.timeIntervalSince(modDate) >= maxAgeSeconds {
                if (try? fm.removeItem(at: url)) != nil {
                    deleted += 1
                }
            }
        }
        return deleted
    }
}
