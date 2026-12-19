import Foundation
import Photos
import UIKit

/// Streamed download manager supporting `blob:`, `data:`, and `http(s):` downloads.
/// Images & videos are saved to Photos ("Muse" album); documents go to Documents/Muse or custom folder.
public final class MediaDownloadManager: ObservableObject {
    public struct ActiveDownload: Equatable, Identifiable {
        public let id: String
        public var fileName: String
        public var downloadedBytes: Int64
        public var totalBytes: Int64
        public var isFinished: Bool
        public var isSavedToPhotos: Bool
        public var errorMessage: String?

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
    public var onCancelToken: ((String) -> Void)?

    public init() {}

    public func beginWebDownload(token: String, suggestedName: String?, contentType: String, length: Int64) {
        let name = resolveFileName(suggested: suggestedName, mimeType: contentType)
        let tempURL = fm.temporaryDirectory.appendingPathComponent("dl_\(token)_\(name)")
        fm.createFile(atPath: tempURL.path, contents: nil)
        let s = Session(token: token, fileName: name, mimeType: contentType, tempURL: tempURL)
        s.totalBytes = max(0, length)
        s.handle = try? FileHandle(forWritingTo: tempURL)
        queue.sync { sessions[token] = s }
        DispatchQueue.main.async {
            self.bannerDownload = ActiveDownload(
                id: token, fileName: name, downloadedBytes: 0, totalBytes: s.totalBytes,
                isFinished: false, isSavedToPhotos: false, errorMessage: nil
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
                        isFinished: false, isSavedToPhotos: false, errorMessage: nil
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
                        totalBytes: s.totalBytes, isFinished: true, isSavedToPhotos: false, errorMessage: message
                    )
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
                self.bannerDownload = nil
            }
        }
    }

    public func downloadDirectURL(_ url: URL, proxy: String?, accountId: Int64? = nil, customFolderBookmarkBase64: String?) {
        let token = UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(12).lowercased()
        let tokStr = String(token)
        let guessedName = url.lastPathComponent.isEmpty ? "muse_file" : url.lastPathComponent
        DispatchQueue.main.async {
            self.bannerDownload = ActiveDownload(
                id: tokStr, fileName: guessedName, downloadedBytes: 0, totalBytes: 0,
                isFinished: false, isSavedToPhotos: false, errorMessage: nil
            )
        }
        Task {
            let session = ProxyHelper.makeURLSession(proxy: proxy, accountId: accountId, timeout: 60)
            defer { session.invalidateAndCancel() }
            do {
                let (temp, resp) = try await session.download(from: url)
                let mime = (resp as? HTTPURLResponse)?.mimeType ?? MergedPoolBridgeHelper.guessMime(fromName: guessedName)
                let name = self.resolveFileName(suggested: resp.suggestedFilename ?? guessedName, mimeType: mime)
                self.persistCompletedFile(tempURL: temp, fileName: name, mimeType: mime, token: tokStr, customBookmark: customFolderBookmarkBase64)
            } catch {
                DispatchQueue.main.async {
                    self.bannerDownload = ActiveDownload(
                        id: tokStr, fileName: guessedName, downloadedBytes: 0, totalBytes: 0,
                        isFinished: true, isSavedToPhotos: false, errorMessage: error.localizedDescription
                    )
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
                        isFinished: true, isSavedToPhotos: ok, errorMessage: ok ? nil : "Photos permission denied"
                    )
                    self.scheduleAutoDismiss(token: token)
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
            DispatchQueue.main.async {
                self.bannerDownload = ActiveDownload(
                    id: token, fileName: destURL.lastPathComponent, downloadedBytes: 0, totalBytes: 0,
                    isFinished: true, isSavedToPhotos: false, errorMessage: nil
                )
                self.scheduleAutoDismiss(token: token)
            }
        } catch {
            try? fm.removeItem(at: tempURL)
            DispatchQueue.main.async {
                self.bannerDownload = ActiveDownload(
                    id: token, fileName: fileName, downloadedBytes: 0, totalBytes: 0,
                    isFinished: true, isSavedToPhotos: false, errorMessage: error.localizedDescription
                )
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

    private func scheduleAutoDismiss(token: String) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.5) { [weak self] in
            if self?.bannerDownload?.id == token && self?.bannerDownload?.isFinished == true {
                self?.bannerDownload = nil
            }
        }
    }

    private func resolveFileName(suggested: String?, mimeType: String) -> String {
        let base = (suggested?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
            ? suggested!.trimmingCharacters(in: .whitespacesAndNewlines)
            : "muse_\(Int(Date().timeIntervalSince1970))"
        let clean = base.replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "\\", with: "_")
        if URL(fileURLWithPath: clean).pathExtension.isEmpty {
            let ext: String
            switch mimeType.lowercased() {
            case let m where m.contains("png"): ext = "png"
            case let m where m.contains("jpeg"), let m where m.contains("jpg"): ext = "jpg"
            case let m where m.contains("webp"): ext = "webp"
            case let m where m.contains("mp4"): ext = "mp4"
            case let m where m.contains("quicktime"): ext = "mov"
            case let m where m.contains("pdf"): ext = "pdf"
            default: ext = "bin"
            }
            return "\(clean).\(ext)"
        }
        return clean
    }
}
