import Foundation
import Photos
import UIKit

/// Streamed download manager supporting native `WKDownload`, `blob:`, `data:`, and `http(s):` downloads.
/// Images & videos are saved to Photos ("Muse" album); documents & release packages go to Documents/Muse or custom folder
/// with a shareable URL for quick handoff to Files / TrollStore / AirDrop.
public final class MediaDownloadManager: ObservableObject {
    public struct ActiveDownload: Equatable, Identifiable {
        public let id: String
        public var fileName: String
        public var downloadedBytes: Int64
        public var totalBytes: Int64
        public var isFinished: Bool
        public var isSavedToPhotos: Bool
        public var savedFileURL: URL?
        public var errorMessage: String?

        public init(
            id: String,
            fileName: String,
            downloadedBytes: Int64,
            totalBytes: Int64,
            isFinished: Bool,
            isSavedToPhotos: Bool,
            savedFileURL: URL? = nil,
            errorMessage: String?
        ) {
            self.id = id
            self.fileName = fileName
            self.downloadedBytes = downloadedBytes
            self.totalBytes = totalBytes
            self.isFinished = isFinished
            self.isSavedToPhotos = isSavedToPhotos
            self.savedFileURL = savedFileURL
            self.errorMessage = errorMessage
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
    private var sessions: [String: Session] = [:]
    private let queue = DispatchQueue(label: "com.aabacada.muselauncher.download")
    private let fm = FileManager.default
    private var dismissWorkItem: DispatchWorkItem?
    public var onCancelToken: ((String) -> Void)?

    public init() {}

    // MARK: - Download Policy Helpers (Pure & Unit-Testable)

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

    // MARK: - Native WKDownload Lifecycle

    public func beginNativeDownload(token: String, fileName: String, totalBytes: Int64) {
        DispatchQueue.main.async {
            self.cancelAutoDismiss()
            self.bannerDownload = ActiveDownload(
                id: token,
                fileName: fileName,
                downloadedBytes: 0,
                totalBytes: max(0, totalBytes),
                isFinished: false,
                isSavedToPhotos: false,
                savedFileURL: nil,
                errorMessage: nil
            )
        }
    }

    public func updateNativeDownloadProgress(token: String, downloadedBytes: Int64, totalBytes: Int64) {
        DispatchQueue.main.async {
            guard var cur = self.bannerDownload, cur.id == token, !cur.isFinished else { return }
            cur.downloadedBytes = max(cur.downloadedBytes, downloadedBytes)
            if totalBytes > 0 {
                cur.totalBytes = totalBytes
            }
            self.bannerDownload = cur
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
            self.cancelAutoDismiss()
            self.bannerDownload = ActiveDownload(
                id: token,
                fileName: fileName,
                downloadedBytes: self.bannerDownload?.id == token ? (self.bannerDownload?.downloadedBytes ?? 0) : 0,
                totalBytes: self.bannerDownload?.id == token ? (self.bannerDownload?.totalBytes ?? 0) : 0,
                isFinished: true,
                isSavedToPhotos: false,
                savedFileURL: nil,
                errorMessage: message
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
            self.bannerDownload = ActiveDownload(
                id: token, fileName: name, downloadedBytes: 0, totalBytes: s.totalBytes,
                isFinished: false, isSavedToPhotos: false, savedFileURL: nil, errorMessage: nil
            )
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
            let name = s.fileName
            DispatchQueue.main.async {
                if self.bannerDownload?.id == token {
                    self.bannerDownload = ActiveDownload(
                        id: token, fileName: name, downloadedBytes: downloaded, totalBytes: total,
                        isFinished: false, isSavedToPhotos: false, savedFileURL: nil, errorMessage: nil
                    )
                }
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
                if self.bannerDownload?.id == token {
                    self.bannerDownload = ActiveDownload(
                        id: token, fileName: s.fileName, downloadedBytes: s.downloadedBytes,
                        totalBytes: s.totalBytes, isFinished: true, isSavedToPhotos: false, savedFileURL: nil, errorMessage: message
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
            if self.bannerDownload?.id == token {
                self.cancelAutoDismiss()
                self.bannerDownload = nil
            }
        }
    }

    public func downloadDirectURL(_ url: URL, proxy: String?, accountId: Int64? = nil, customFolderBookmarkBase64: String?) {
        let token = UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(12).lowercased()
        let tokStr = String(token)
        let guessedName = url.lastPathComponent.isEmpty ? "muse_file" : url.lastPathComponent
        DispatchQueue.main.async {
            self.cancelAutoDismiss()
            self.bannerDownload = ActiveDownload(
                id: tokStr, fileName: guessedName, downloadedBytes: 0, totalBytes: 0,
                isFinished: false, isSavedToPhotos: false, savedFileURL: nil, errorMessage: nil
            )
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
                    self.bannerDownload = ActiveDownload(
                        id: tokStr, fileName: guessedName, downloadedBytes: 0, totalBytes: 0,
                        isFinished: true, isSavedToPhotos: false, savedFileURL: nil, errorMessage: error.localizedDescription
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

        if (isImage || isVideo) && (customBookmark == nil || customBookmark!.isEmpty) {
            saveToPhotosAlbum(fileURL: tempURL, isVideo: isVideo) { ok in
                try? self.fm.removeItem(at: tempURL)
                DispatchQueue.main.async {
                    self.bannerDownload = ActiveDownload(
                        id: token, fileName: fileName, downloadedBytes: 0, totalBytes: 0,
                        isFinished: true, isSavedToPhotos: ok, savedFileURL: nil, errorMessage: ok ? nil : "Photos permission denied"
                    )
                    self.scheduleAutoDismiss(token: token, delay: 3.5)
                }
            }
            return
        }

        // Save into custom security-scoped folder if configured, otherwise Documents/Muse.
        var targetDir = fm.urls(for: .documentDirectory, in: .userDomainMask).first!.appendingPathComponent("Muse", isDirectory: true)
        var accessing = false
        if let customBookmark, let bData = Data(base64Encoded: customBookmark) {
            var stale = false
            if let resolved = try? URL(resolvingBookmarkData: bData, bookmarkDataIsStale: &stale) {
                accessing = resolved.startAccessingSecurityScopedResource()
                targetDir = resolved
            }
        }
        defer { if accessing { targetDir.stopAccessingSecurityScopedResource() } }

        try? fm.createDirectory(at: targetDir, withIntermediateDirectories: true)
        var destURL = targetDir.appendingPathComponent(fileName)
        if fm.fileExists(atPath: destURL.path) {
            let base = destURL.deletingPathExtension().lastPathComponent
            let ext = destURL.pathExtension
            let stamped = "\(base)_\(Int(Date().timeIntervalSince1970))" + (ext.isEmpty ? "" : ".\(ext)")
            destURL = targetDir.appendingPathComponent(stamped)
        }
        do {
            try fm.moveItem(at: tempURL, to: destURL)
            // Keep a directly readable share URL even if destination was a security-scoped custom folder.
            var shareURL = destURL
            if accessing {
                let tempShare = fm.temporaryDirectory.appendingPathComponent("share_\(token)_\(destURL.lastPathComponent)")
                try? fm.removeItem(at: tempShare)
                if (try? fm.copyItem(at: destURL, to: tempShare)) != nil {
                    shareURL = tempShare
                }
            }
            DispatchQueue.main.async {
                self.bannerDownload = ActiveDownload(
                    id: token,
                    fileName: destURL.lastPathComponent,
                    downloadedBytes: 0,
                    totalBytes: 0,
                    isFinished: true,
                    isSavedToPhotos: false,
                    savedFileURL: shareURL,
                    errorMessage: nil
                )
                self.scheduleAutoDismiss(token: token, delay: 12.0)
            }
        } catch {
            try? fm.removeItem(at: tempURL)
            DispatchQueue.main.async {
                self.bannerDownload = ActiveDownload(
                    id: token, fileName: fileName, downloadedBytes: 0, totalBytes: 0,
                    isFinished: true, isSavedToPhotos: false, savedFileURL: nil, errorMessage: error.localizedDescription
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
