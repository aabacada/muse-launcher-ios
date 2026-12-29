import Foundation
import Photos
import UIKit

/// Streamed download manager supporting native `WKDownload`, `blob:`, `data:`, and `http(s):` downloads.
/// Provides confirmation prompts, smoothed real-time transfer speed, multi-task active tracking,
/// and local directory browsing/sharing/deletion.
public final class MediaDownloadManager: ObservableObject {
    public struct PendingDownloadRequest: Identifiable, Equatable {
        public let id: String
        public let fileName: String
        public let totalBytes: Int64
        public let sourceHost: String
        public let sourceURL: URL?

        public init(
            id: String,
            fileName: String,
            totalBytes: Int64,
            sourceHost: String,
            sourceURL: URL?
        ) {
            self.id = id
            self.fileName = fileName
            self.totalBytes = totalBytes
            self.sourceHost = sourceHost
            self.sourceURL = sourceURL
        }
    }

    public struct LocalDownloadedFile: Identifiable, Equatable {
        public let id: String
        public let url: URL
        public let fileName: String
        public let fileSize: Int64
        public let modifiedAt: Date

        public init(
            id: String,
            url: URL,
            fileName: String,
            fileSize: Int64,
            modifiedAt: Date
        ) {
            self.id = id
            self.url = url
            self.fileName = fileName
            self.fileSize = fileSize
            self.modifiedAt = modifiedAt
        }
    }

    public struct ActiveDownload: Equatable, Identifiable {
        public let id: String
        public var fileName: String
        public var downloadedBytes: Int64
        public var totalBytes: Int64
        public var isFinished: Bool
        public var isSavedToPhotos: Bool
        public var savedFileURL: URL?
        public var errorMessage: String?
        public var sourceHost: String
        public var bytesPerSecond: Double
        public var startedAt: Date

        public init(
            id: String,
            fileName: String,
            downloadedBytes: Int64,
            totalBytes: Int64,
            isFinished: Bool,
            isSavedToPhotos: Bool,
            savedFileURL: URL? = nil,
            errorMessage: String?,
            sourceHost: String = "",
            bytesPerSecond: Double = 0,
            startedAt: Date = Date()
        ) {
            self.id = id
            self.fileName = fileName
            self.downloadedBytes = downloadedBytes
            self.totalBytes = totalBytes
            self.isFinished = isFinished
            self.isSavedToPhotos = isSavedToPhotos
            self.savedFileURL = savedFileURL
            self.errorMessage = errorMessage
            self.sourceHost = sourceHost
            self.bytesPerSecond = bytesPerSecond
            self.startedAt = startedAt
        }

        public var progress: Double {
            guard totalBytes > 0 else { return 0 }
            return min(1.0, Double(downloadedBytes) / Double(totalBytes))
        }
    }

    private final class Session {
        let token: String
        var fileName: String
        var mimeType: String
        var totalBytes: Int64 = 0
        var downloadedBytes: Int64 = 0
        var tempURL: URL
        var handle: FileHandle?
        var cancelled = false

        init(token: String, fileName: String, mimeType: String, tempURL: URL) {
            self.token = token
            self.fileName = fileName
            self.mimeType = mimeType
            self.tempURL = tempURL
        }
    }

    @Published public var bannerDownload: ActiveDownload?
    @Published public var activeDownloads: [ActiveDownload] = []
    @Published public var completedFiles: [LocalDownloadedFile] = []
    @Published public var pendingConfirmation: PendingDownloadRequest?

    private var sessions: [String: Session] = [:]
    private var speedSamples: [String: (timestamp: TimeInterval, bytes: Int64, smoothedBps: Double)] = [:]
    private var pendingQueue: [(request: PendingDownloadRequest, decision: (Bool) -> Void)] = []
    private let queue = DispatchQueue(label: "com.aabacada.muselauncher.download")
    private let fm = FileManager.default
    private var dismissWorkItem: DispatchWorkItem?
    public var onCancelToken: ((String) -> Void)?

    public init() {}

    // MARK: - Download Policy & Formatting Helpers (Pure & Unit-Testable)

    private static let downloadableMimeTypes: Set<String> = [
        "application/octet-stream",
        "application/zip",
        "application/x-zip-compressed",
        "application/gzip",
        "application/x-gzip",
        "application/x-tar",
        "application/x-7z-compressed",
        "application/vnd.rar",
        "application/x-rar-compressed",
        "application/x-apple-diskimage",
        "application/vnd.android.package-archive",
        "application/x-msdownload",
        "application/x-debian-package",
        "application/x-rpm"
    ]

    private static let downloadableFileExtensions: Set<String> = [
        "ipa", "apk", "zip", "tar", "gz", "tgz", "bz2", "xz", "7z", "rar",
        "dmg", "pkg", "exe", "msi", "deb", "rpm", "appimage", "iso", "bin",
        "pdf", "sha256", "sha512", "sig", "asc"
    ]

    public static func shouldDownloadNavigationAction(shouldPerformDownload: Bool, url: URL?) -> Bool {
        if shouldPerformDownload { return true }
        guard let url else { return false }
        let host = (url.host ?? "").lowercased()
        let path = url.path.lowercased()
        if host == "codeload.github.com"
            || host == "objects.githubusercontent.com"
            || host == "release-assets.githubusercontent.com" {
            return true
        }
        if (host == "github.com" || host.hasSuffix(".github.com"))
            && (path.contains("/releases/download/") || path.contains("/releases/latest/download/")) {
            return true
        }
        return false
    }

    public static func shouldDownloadNavigationResponse(
        canShowMIMEType: Bool,
        contentDisposition: String?,
        mimeType: String?,
        url: URL?
    ) -> Bool {
        if !canShowMIMEType { return true }
        if let cd = contentDisposition?.lowercased(), cd.contains("attachment") {
            return true
        }
        if let mime = mimeType?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
           downloadableMimeTypes.contains(mime) {
            return true
        }
        if shouldDownloadNavigationAction(shouldPerformDownload: false, url: url) {
            return true
        }
        return false
    }

    public static func isDownloadableLinkURL(_ url: URL) -> Bool {
        if shouldDownloadNavigationAction(shouldPerformDownload: false, url: url) {
            return true
        }
        let host = (url.host ?? "").lowercased()
        let path = url.path.lowercased()
        if (host == "github.com" || host.hasSuffix(".github.com")) && path.contains("/blob/") {
            return false
        }
        let ext = url.pathExtension.lowercased()
        return !ext.isEmpty && downloadableFileExtensions.contains(ext)
    }

    public static func formatByteCount(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: max(0, bytes), countStyle: .file)
    }

    public static func formatSpeed(_ bytesPerSecond: Double) -> String {
        guard bytesPerSecond > 0, bytesPerSecond.isFinite else { return "--" }
        return "\(ByteCountFormatter.string(fromByteCount: Int64(bytesPerSecond.rounded()), countStyle: .file))/s"
    }

    public static func calculateSmoothedSpeed(previousBps: Double, deltaBytes: Int64, deltaSeconds: TimeInterval) -> Double {
        guard deltaSeconds > 0, deltaBytes >= 0 else { return max(0, previousBps) }
        let instant = Double(deltaBytes) / deltaSeconds
        guard instant.isFinite else { return max(0, previousBps) }
        if previousBps > 0 {
            return previousBps * 0.65 + instant * 0.35
        }
        return instant
    }

    public static func scanFiles(in directory: URL) -> [LocalDownloadedFile] {
        let fm = FileManager.default
        let keys: [URLResourceKey] = [.isRegularFileKey, .isHiddenKey, .fileSizeKey, .contentModificationDateKey]
        guard let urls = try? fm.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: keys,
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }
        var result: [LocalDownloadedFile] = []
        result.reserveCapacity(urls.count)
        for url in urls {
            guard let values = try? url.resourceValues(forKeys: Set(keys)),
                  values.isRegularFile == true,
                  values.isHidden != true else {
                continue
            }
            let size = Int64(values.fileSize ?? 0)
            let modified = values.contentModificationDate ?? Date.distantPast
            result.append(LocalDownloadedFile(
                id: url.path,
                url: url,
                fileName: url.lastPathComponent,
                fileSize: max(0, size),
                modifiedAt: modified
            ))
        }
        return result.sorted { lhs, rhs in
            if lhs.modifiedAt != rhs.modifiedAt {
                return lhs.modifiedAt > rhs.modifiedAt
            }
            return lhs.fileName.localizedCaseInsensitiveCompare(rhs.fileName) == .orderedAscending
        }
    }

    // MARK: - Download Confirmation Queue (Main Thread)

    public func requestConfirmation(
        token: String,
        fileName: String,
        totalBytes: Int64,
        sourceURL: URL?,
        decision: @escaping (Bool) -> Void
    ) {
        let work = {
            let host = sourceURL?.host ?? ""
            let req = PendingDownloadRequest(
                id: token,
                fileName: fileName,
                totalBytes: max(0, totalBytes),
                sourceHost: host,
                sourceURL: sourceURL
            )
            self.pendingQueue.append((req, decision))
            if self.pendingConfirmation == nil {
                self.pendingConfirmation = self.pendingQueue.first?.request
            }
        }
        if Thread.isMainThread {
            work()
        } else {
            DispatchQueue.main.async(execute: work)
        }
    }

    public func confirmPendingDownload(id: String) {
        resolvePending(id: id, approved: true)
    }

    public func cancelPendingDownload(id: String) {
        resolvePending(id: id, approved: false)
    }

    public func dropPendingConfirmation(id: String) {
        let work = {
            guard let idx = self.pendingQueue.firstIndex(where: { $0.request.id == id }) else { return }
            self.pendingQueue.remove(at: idx)
            self.pendingConfirmation = self.pendingQueue.first?.request
        }
        if Thread.isMainThread {
            work()
        } else {
            DispatchQueue.main.async(execute: work)
        }
    }

    private func resolvePending(id: String, approved: Bool) {
        let work = {
            guard let idx = self.pendingQueue.firstIndex(where: { $0.request.id == id }) else { return }
            let entry = self.pendingQueue.remove(at: idx)
            self.pendingConfirmation = self.pendingQueue.first?.request
            entry.decision(approved)
        }
        if Thread.isMainThread {
            work()
        } else {
            DispatchQueue.main.async(execute: work)
        }
    }

    // MARK: - Speed & Active List Helpers (Main Thread)

    private func upsertActiveDownloadOnMain(_ dl: ActiveDownload) {
        if let idx = activeDownloads.firstIndex(where: { $0.id == dl.id }) {
            activeDownloads[idx] = dl
        } else {
            activeDownloads.insert(dl, at: 0)
        }
    }

    private func removeActiveDownloadOnMain(token: String) {
        activeDownloads.removeAll { $0.id == token }
        speedSamples.removeValue(forKey: token)
    }

    private func recordProgressOnMain(token: String, downloadedBytes: Int64, totalBytes: Int64) {
        let now = ProcessInfo.processInfo.systemUptime
        let existingIdx = activeDownloads.firstIndex(where: { $0.id == token })
        guard existingIdx != nil || bannerDownload?.id == token else { return }

        let currentBytes = max(
            downloadedBytes,
            existingIdx.map { activeDownloads[$0].downloadedBytes } ?? (bannerDownload?.downloadedBytes ?? 0)
        )
        var sample = speedSamples[token] ?? (timestamp: now, bytes: currentBytes, smoothedBps: 0)
        let dt = now - sample.timestamp
        if dt >= 0.25 && currentBytes >= sample.bytes {
            let newSpeed = Self.calculateSmoothedSpeed(
                previousBps: sample.smoothedBps,
                deltaBytes: currentBytes - sample.bytes,
                deltaSeconds: dt
            )
            sample = (timestamp: now, bytes: currentBytes, smoothedBps: newSpeed)
            speedSamples[token] = sample
        } else if speedSamples[token] == nil {
            speedSamples[token] = sample
        }

        if let idx = existingIdx {
            var item = activeDownloads[idx]
            item.downloadedBytes = currentBytes
            if totalBytes > 0 { item.totalBytes = totalBytes }
            item.bytesPerSecond = sample.smoothedBps
            activeDownloads[idx] = item
        }

        if var cur = bannerDownload, cur.id == token, !cur.isFinished {
            cur.downloadedBytes = currentBytes
            if totalBytes > 0 { cur.totalBytes = totalBytes }
            cur.bytesPerSecond = sample.smoothedBps
            bannerDownload = cur
        }
    }

    // MARK: - Native WKDownload Lifecycle

    public func beginNativeDownload(token: String, fileName: String, totalBytes: Int64, sourceHost: String = "") {
        DispatchQueue.main.async {
            self.cancelAutoDismiss()
            let now = ProcessInfo.processInfo.systemUptime
            self.speedSamples[token] = (timestamp: now, bytes: 0, smoothedBps: 0)
            let dl = ActiveDownload(
                id: token,
                fileName: fileName,
                downloadedBytes: 0,
                totalBytes: max(0, totalBytes),
                isFinished: false,
                isSavedToPhotos: false,
                savedFileURL: nil,
                errorMessage: nil,
                sourceHost: sourceHost,
                bytesPerSecond: 0,
                startedAt: Date()
            )
            self.upsertActiveDownloadOnMain(dl)
            self.bannerDownload = dl
        }
    }

    public func updateNativeDownloadProgress(token: String, downloadedBytes: Int64, totalBytes: Int64) {
        DispatchQueue.main.async {
            self.recordProgressOnMain(token: token, downloadedBytes: downloadedBytes, totalBytes: totalBytes)
        }
    }

    public func completeNativeDownload(
        token: String,
        tempURL: URL,
        fileName: String,
        mimeType: String,
        customFolderBookmarkBase64: String?
    ) {
        queue.async {
            self.persistCompletedFile(
                tempURL: tempURL,
                fileName: fileName,
                mimeType: mimeType,
                token: token,
                customBookmark: customFolderBookmarkBase64
            )
        }
    }

    public func failNativeDownload(token: String, fileName: String, message: String) {
        DispatchQueue.main.async {
            let prev = self.activeDownloads.first(where: { $0.id == token }) ?? (self.bannerDownload?.id == token ? self.bannerDownload : nil)
            self.removeActiveDownloadOnMain(token: token)
            self.cancelAutoDismiss()
            self.bannerDownload = ActiveDownload(
                id: token,
                fileName: fileName,
                downloadedBytes: prev?.downloadedBytes ?? 0,
                totalBytes: prev?.totalBytes ?? 0,
                isFinished: true,
                isSavedToPhotos: false,
                savedFileURL: nil,
                errorMessage: message,
                sourceHost: prev?.sourceHost ?? "",
                bytesPerSecond: 0,
                startedAt: prev?.startedAt ?? Date()
            )
            self.scheduleAutoDismiss(token: token, delay: 6.0)
        }
    }

    public func dismissBanner() {
        DispatchQueue.main.async {
            self.cancelAutoDismiss()
            self.bannerDownload = nil
        }
    }

    public func cancelAutoDismiss() {
        if Thread.isMainThread {
            dismissWorkItem?.cancel()
            dismissWorkItem = nil
        } else {
            DispatchQueue.main.async {
                self.dismissWorkItem?.cancel()
                self.dismissWorkItem = nil
            }
        }
    }

    // MARK: - Local Directory Browsing, Sharing & Deletion

    public func defaultDownloadsDirectory() -> URL {
        let dir = fm.urls(for: .documentDirectory, in: .userDomainMask).first!
            .appendingPathComponent("Muse", isDirectory: true)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func withResolvedDirectory<T>(customFolderBookmarkBase64: String?, body: (URL, Bool) -> T) -> T {
        var targetDir = defaultDownloadsDirectory()
        var accessing = false
        if let customFolderBookmarkBase64,
           let bData = Data(base64Encoded: customFolderBookmarkBase64) {
            var stale = false
            if let resolved = try? URL(resolvingBookmarkData: bData, bookmarkDataIsStale: &stale) {
                accessing = resolved.startAccessingSecurityScopedResource()
                targetDir = resolved
            }
        }
        defer {
            if accessing {
                targetDir.stopAccessingSecurityScopedResource()
            }
        }
        try? fm.createDirectory(at: targetDir, withIntermediateDirectories: true)
        return body(targetDir, accessing)
    }

    public func refreshCompletedFiles(customFolderBookmarkBase64: String?) {
        queue.async {
            let files = self.withResolvedDirectory(customFolderBookmarkBase64: customFolderBookmarkBase64) { dir, _ in
                Self.scanFiles(in: dir)
            }
            DispatchQueue.main.async {
                self.completedFiles = files
            }
        }
    }

    @discardableResult
    public func deleteLocalFile(_ file: LocalDownloadedFile, customFolderBookmarkBase64: String?) -> Bool {
        var deleted = false
        withResolvedDirectory(customFolderBookmarkBase64: customFolderBookmarkBase64) { _, _ in
            if fm.fileExists(atPath: file.url.path) {
                do {
                    try fm.removeItem(at: file.url)
                    deleted = true
                } catch {
                    deleted = false
                }
            }
        }
        if deleted {
            DispatchQueue.main.async {
                self.completedFiles.removeAll { $0.id == file.id }
            }
            refreshCompletedFiles(customFolderBookmarkBase64: customFolderBookmarkBase64)
        }
        return deleted
    }

    public func prepareShareableURL(for file: LocalDownloadedFile, customFolderBookmarkBase64: String?) -> URL? {
        return withResolvedDirectory(customFolderBookmarkBase64: customFolderBookmarkBase64) { _, accessing in
            guard fm.fileExists(atPath: file.url.path) else { return nil }
            if accessing {
                let tempShare = fm.temporaryDirectory.appendingPathComponent("share_\(file.fileName)")
                try? fm.removeItem(at: tempShare)
                if (try? fm.copyItem(at: file.url, to: tempShare)) != nil {
                    return tempShare
                }
            }
            return file.url
        }
    }

    public func systemFilesAppURL(customFolderBookmarkBase64: String?) -> URL? {
        let dirURL: URL = withResolvedDirectory(customFolderBookmarkBase64: customFolderBookmarkBase64) { dir, _ in
            dir
        }
        var comps = URLComponents(url: dirURL, resolvingAgainstBaseURL: false)
        comps?.scheme = "shareddocuments"
        return comps?.url
    }

    // MARK: - JS Bridge Streamed Downloads (blob:/data:)

    public func beginWebDownload(token: String, suggestedName: String?, contentType: String, length: Int64) {
        let name = Self.resolveFileName(suggested: suggestedName, mimeType: contentType)
        let tempURL = fm.temporaryDirectory.appendingPathComponent("dl_\(token)_\(name)")
        fm.createFile(atPath: tempURL.path, contents: nil)
        let s = Session(token: token, fileName: name, mimeType: contentType, tempURL: tempURL)
        s.totalBytes = max(0, length)
        s.handle = try? FileHandle(forWritingTo: tempURL)
        queue.sync { sessions[token] = s }
        DispatchQueue.main.async {
            self.cancelAutoDismiss()
            self.speedSamples[token] = (timestamp: ProcessInfo.processInfo.systemUptime, bytes: 0, smoothedBps: 0)
            let dl = ActiveDownload(
                id: token,
                fileName: name,
                downloadedBytes: 0,
                totalBytes: s.totalBytes,
                isFinished: false,
                isSavedToPhotos: false,
                savedFileURL: nil,
                errorMessage: nil,
                startedAt: Date()
            )
            self.upsertActiveDownloadOnMain(dl)
            self.bannerDownload = dl
        }
    }

    public func appendChunk(token: String, base64: String) {
        queue.async {
            guard let s = self.sessions[token], !s.cancelled,
                  let data = Data(base64Encoded: base64, options: .ignoreUnknownCharacters) else {
                return
            }
            s.handle?.write(data)
            s.downloadedBytes += Int64(data.count)
            let downloaded = s.downloadedBytes
            let total = s.totalBytes
            DispatchQueue.main.async {
                self.recordProgressOnMain(token: token, downloadedBytes: downloaded, totalBytes: total)
            }
        }
    }

    public func finishDownload(token: String, customFolderBookmarkBase64: String?) {
        queue.async {
            guard let s = self.sessions.removeValue(forKey: token), !s.cancelled else { return }
            try? s.handle?.close()
            s.handle = nil
            self.persistCompletedFile(tempURL: s.tempURL, fileName: s.fileName, mimeType: s.mimeType, token: token, customBookmark: customFolderBookmarkBase64)
        }
    }

    public func failDownload(token: String, message: String) {
        queue.async {
            guard let s = self.sessions.removeValue(forKey: token) else { return }
            try? s.handle?.close()
            try? self.fm.removeItem(at: s.tempURL)
            DispatchQueue.main.async {
                self.removeActiveDownloadOnMain(token: token)
                if self.bannerDownload?.id == token {
                    self.bannerDownload = ActiveDownload(
                        id: token,
                        fileName: s.fileName,
                        downloadedBytes: s.downloadedBytes,
                        totalBytes: s.totalBytes,
                        isFinished: true,
                        isSavedToPhotos: false,
                        savedFileURL: nil,
                        errorMessage: message
                    )
                    self.scheduleAutoDismiss(token: token, delay: 6.0)
                }
            }
        }
    }

    public func cancel(token: String) {
        queue.sync {
            if let s = sessions.removeValue(forKey: token) {
                s.cancelled = true
                try? s.handle?.close()
                try? fm.removeItem(at: s.tempURL)
            }
        }
        onCancelToken?(token)
        DispatchQueue.main.async {
            self.removeActiveDownloadOnMain(token: token)
            if self.bannerDownload?.id == token {
                self.cancelAutoDismiss()
                self.bannerDownload = self.activeDownloads.first
            }
        }
    }

    public func downloadDirectURL(_ url: URL, proxy: String?, accountId: Int64? = nil, customFolderBookmarkBase64: String?) {
        let token = UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(12).lowercased()
        let tokStr = String(token)
        let guessedName = url.lastPathComponent.isEmpty ? "muse_file" : url.lastPathComponent
        let host = url.host ?? ""
        DispatchQueue.main.async {
            self.cancelAutoDismiss()
            self.speedSamples[tokStr] = (timestamp: ProcessInfo.processInfo.systemUptime, bytes: 0, smoothedBps: 0)
            let dl = ActiveDownload(
                id: tokStr,
                fileName: guessedName,
                downloadedBytes: 0,
                totalBytes: 0,
                isFinished: false,
                isSavedToPhotos: false,
                savedFileURL: nil,
                errorMessage: nil,
                sourceHost: host,
                bytesPerSecond: 0,
                startedAt: Date()
            )
            self.upsertActiveDownloadOnMain(dl)
            self.bannerDownload = dl
        }
        Task {
            let session = ProxyHelper.makeURLSession(proxy: proxy, accountId: accountId, timeout: 60)
            defer { session.invalidateAndCancel() }
            do {
                let (temp, resp) = try await session.download(from: url)
                let mime = (resp as? HTTPURLResponse)?.mimeType ?? MergedPoolBridgeHelper.guessMime(fromName: guessedName)
                let name = Self.resolveFileName(suggested: resp.suggestedFilename ?? guessedName, mimeType: mime)
                self.persistCompletedFile(tempURL: temp, fileName: name, mimeType: mime, token: tokStr, customBookmark: customFolderBookmarkBase64)
            } catch {
                DispatchQueue.main.async {
                    self.removeActiveDownloadOnMain(token: tokStr)
                    self.bannerDownload = ActiveDownload(
                        id: tokStr,
                        fileName: guessedName,
                        downloadedBytes: 0,
                        totalBytes: 0,
                        isFinished: true,
                        isSavedToPhotos: false,
                        savedFileURL: nil,
                        errorMessage: error.localizedDescription,
                        sourceHost: host
                    )
                    self.scheduleAutoDismiss(token: tokStr, delay: 6.0)
                }
            }
        }
    }

    public func saveImageFromURL(_ url: URL, proxy: String?) {
        downloadDirectURL(url, proxy: proxy, customFolderBookmarkBase64: nil)
    }

    private func persistCompletedFile(tempURL: URL, fileName: String, mimeType: String, token: String, customBookmark: String?) {
        let isImage = mimeType.lowercased().hasPrefix("image/") || ["png","jpg","jpeg","webp","gif"].contains(URL(fileURLWithPath: fileName).pathExtension.lowercased())
        let isVideo = mimeType.lowercased().hasPrefix("video/") || ["mp4","mov","webm"].contains(URL(fileURLWithPath: fileName).pathExtension.lowercased())
        let tempSize = ((try? fm.attributesOfItem(atPath: tempURL.path)[.size]) as? NSNumber)?.int64Value ?? 0

        if (isImage || isVideo) && (customBookmark == nil || customBookmark!.isEmpty) {
            saveToPhotosAlbum(fileURL: tempURL, isVideo: isVideo) { ok in
                try? self.fm.removeItem(at: tempURL)
                DispatchQueue.main.async {
                    self.removeActiveDownloadOnMain(token: token)
                    self.bannerDownload = ActiveDownload(
                        id: token,
                        fileName: fileName,
                        downloadedBytes: tempSize,
                        totalBytes: tempSize,
                        isFinished: true,
                        isSavedToPhotos: ok,
                        savedFileURL: nil,
                        errorMessage: ok ? nil : "Photos permission denied"
                    )
                    self.scheduleAutoDismiss(token: token, delay: 3.5)
                }
            }
            return
        }

        // Save into custom security-scoped folder if configured, otherwise Documents/Muse.
        var savedResult: (destName: String, shareURL: URL, fileSize: Int64)?
        var saveError: String?

        withResolvedDirectory(customFolderBookmarkBase64: customBookmark) { targetDir, accessing in
            var destURL = targetDir.appendingPathComponent(fileName)
            if fm.fileExists(atPath: destURL.path) {
                let base = destURL.deletingPathExtension().lastPathComponent
                let ext = destURL.pathExtension
                let stamped = "\(base)_\(Int(Date().timeIntervalSince1970))" + (ext.isEmpty ? "" : ".\(ext)")
                destURL = targetDir.appendingPathComponent(stamped)
            }
            do {
                try fm.moveItem(at: tempURL, to: destURL)
                let finalSize = ((try? fm.attributesOfItem(atPath: destURL.path)[.size]) as? NSNumber)?.int64Value ?? tempSize
                var shareURL = destURL
                if accessing {
                    let tempShare = fm.temporaryDirectory.appendingPathComponent("share_\(token)_\(destURL.lastPathComponent)")
                    try? fm.removeItem(at: tempShare)
                    if (try? fm.copyItem(at: destURL, to: tempShare)) != nil {
                        shareURL = tempShare
                    }
                }
                savedResult = (destURL.lastPathComponent, shareURL, finalSize)
            } catch {
                try? fm.removeItem(at: tempURL)
                saveError = error.localizedDescription
            }
        }

        if let saved = savedResult {
            refreshCompletedFiles(customFolderBookmarkBase64: customBookmark)
            DispatchQueue.main.async {
                self.removeActiveDownloadOnMain(token: token)
                self.bannerDownload = ActiveDownload(
                    id: token,
                    fileName: saved.destName,
                    downloadedBytes: saved.fileSize,
                    totalBytes: saved.fileSize,
                    isFinished: true,
                    isSavedToPhotos: false,
                    savedFileURL: saved.shareURL,
                    errorMessage: nil
                )
                self.scheduleAutoDismiss(token: token, delay: 12.0)
            }
        } else {
            DispatchQueue.main.async {
                self.removeActiveDownloadOnMain(token: token)
                self.bannerDownload = ActiveDownload(
                    id: token,
                    fileName: fileName,
                    downloadedBytes: 0,
                    totalBytes: 0,
                    isFinished: true,
                    isSavedToPhotos: false,
                    savedFileURL: nil,
                    errorMessage: saveError ?? "Save failed"
                )
                self.scheduleAutoDismiss(token: token, delay: 6.0)
            }
        }
    }

    private func saveToPhotosAlbum(fileURL: URL, isVideo: Bool, completion: @escaping (Bool) -> Void) {
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
            guard status == .authorized || status == .limited else {
                completion(false)
                return
            }
            PHPhotoLibrary.shared().performChanges({
                if isVideo {
                    PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: fileURL)
                } else {
                    PHAssetChangeRequest.creationRequestForAssetFromImage(atFileURL: fileURL)
                }
            }) { ok, _ in
                completion(ok)
            }
        }
    }

    private func scheduleAutoDismiss(token: String, delay: TimeInterval = 3.5) {
        cancelAutoDismiss()
        let item = DispatchWorkItem { [weak self] in
            if self?.bannerDownload?.id == token && self?.bannerDownload?.isFinished == true {
                self?.bannerDownload = nil
            }
        }
        dismissWorkItem = item
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: item)
    }

    public static func resolveFileName(suggested: String?, mimeType: String) -> String {
        let rawBase = (suggested?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
            ? suggested!.trimmingCharacters(in: .whitespacesAndNewlines)
            : "muse_\(Int(Date().timeIntervalSince1970))"
        let withoutQuery = rawBase.split(separator: "?", maxSplits: 1).first.map(String.init) ?? rawBase
        let clean = withoutQuery
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "\\", with: "_")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let safe = clean.isEmpty ? "muse_\(Int(Date().timeIntervalSince1970))" : clean
        if URL(fileURLWithPath: safe).pathExtension.isEmpty {
            let ext: String
            switch mimeType.lowercased() {
            case let m where m.contains("png"): ext = "png"
            case let m where m.contains("jpeg"), let m where m.contains("jpg"): ext = "jpg"
            case let m where m.contains("webp"): ext = "webp"
            case let m where m.contains("mp4"): ext = "mp4"
            case let m where m.contains("quicktime"): ext = "mov"
            case let m where m.contains("pdf"): ext = "pdf"
            case let m where m.contains("zip"): ext = "zip"
            case let m where m.contains("gzip"): ext = "gz"
            case let m where m.contains("json"): ext = "json"
            case let m where m.contains("text/plain"): ext = "txt"
            default: ext = "bin"
            }
            return "\(safe).\(ext)"
        }
        return safe
    }
}
