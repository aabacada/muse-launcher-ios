import SwiftUI
import UIKit

/// Local downloads manager sheet showing active transfers with live speed & capacity
/// and completed files stored in the configured download directory.
public struct DownloadsSheetView: View {
    @EnvironmentObject private var state: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var shareURL: URL?

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MM-dd HH:mm"
        return f
    }()

    public init() {}

    public var body: some View {
        let p = state.palette
        let zh = Strings.isZh(state.languagePref)
        let active = state.downloadManager.activeDownloads
        let files = state.downloadManager.completedFiles
        let totalSize = files.reduce(Int64(0)) { $0 + $1.fileSize }
        let folderName = state.store.downloadFolderName ?? (zh ? "文件 / 网页多开 (Muse)" : "Files / Muse")

        NavigationStack {
            List {
                Section {
                    HStack(spacing: 12) {
                        Image(systemName: "folder.fill")
                            .font(.system(size: 20))
                            .foregroundColor(p.blue)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(folderName)
                                .font(.subheadline.weight(.semibold))
                                .foregroundColor(p.textPrimary)
                                .lineLimit(1)
                            Text(zh
                                 ? "\(files.count) 个文件 · 共 \(MediaDownloadManager.formatByteCount(totalSize))"
                                 : "\(files.count) files · \(MediaDownloadManager.formatByteCount(totalSize))")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundColor(p.textMuted)
                        }
                        Spacer()
                    }
                    .padding(.vertical, 2)

                    Button {
                        if let filesURL = state.downloadManager.systemFilesAppURL(
                            customFolderBookmarkBase64: state.store.downloadFolderBookmarkBase64
                        ) {
                            UIApplication.shared.open(filesURL) { ok in
                                if !ok {
                                    state.showToast(zh ? "无法打开系统「文件」App" : "Unable to open Files app")
                                }
                            }
                        } else {
                            state.showToast(zh ? "无法解析下载目录路径" : "Unable to resolve folder path")
                        }
                    } label: {
                        Label(zh ? "在「文件」中打开" : "Open in Files", systemImage: "folder.badge.gearshape")
                            .font(.subheadline.weight(.medium))
                    }
                }

                if !active.isEmpty {
                    Section(header: Text(zh ? "正在下载 (\(active.count))" : "Downloading (\(active.count))")) {
                        ForEach(active) { dl in
                            activeRow(dl: dl, palette: p, zh: zh)
                        }
                    }
                }

                Section(header: Text(zh ? "已完成 (\(files.count))" : "Completed (\(files.count))")) {
                    if files.isEmpty && active.isEmpty {
                        HStack {
                            Spacer()
                            VStack(spacing: 8) {
                                Image(systemName: "arrow.down.doc")
                                    .font(.system(size: 28))
                                    .foregroundColor(p.textDim)
                                Text(zh ? "暂无下载内容" : "No downloads yet")
                                    .font(.subheadline)
                                    .foregroundColor(p.textMuted)
                                Text(zh ? "点击网页中的资源链接并确认后，可在此查看进度与已保存文件。" : "Tap downloadable links in web pages to see progress and saved files here.")
                                    .font(.caption)
                                    .foregroundColor(p.textDim)
                                    .multilineTextAlignment(.center)
                            }
                            .padding(.vertical, 28)
                            Spacer()
                        }
                        .listRowBackground(Color.clear)
                    } else if files.isEmpty {
                        Text(zh ? "本地目录暂无已完成文件" : "No completed files in this folder")
                            .font(.caption)
                            .foregroundColor(p.textMuted)
                            .padding(.vertical, 6)
                    } else {
                        ForEach(files) { file in
                            completedRow(file: file, palette: p, zh: zh)
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle(zh ? "下载" : "Downloads")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        state.downloadManager.refreshCompletedFiles(
                            customFolderBookmarkBase64: state.store.downloadFolderBookmarkBase64
                        )
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .accessibilityLabel(zh ? "刷新目录" : "Refresh")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(zh ? "完成" : "Done") {
                        dismiss()
                    }
                }
            }
            .onAppear {
                state.downloadManager.refreshCompletedFiles(
                    customFolderBookmarkBase64: state.store.downloadFolderBookmarkBase64
                )
            }
            .sheet(isPresented: Binding(
                get: { shareURL != nil },
                set: { if !$0 { shareURL = nil } }
            )) {
                if let url = shareURL {
                    ActivityShareSheet(items: [url])
                }
            }
        }
    }

    @ViewBuilder
    private func activeRow(dl: MediaDownloadManager.ActiveDownload, palette p: ThemePalette, zh: Bool) -> some View {
        HStack(alignment: .center, spacing: 10) {
            Image(systemName: iconName(for: dl.fileName))
                .font(.system(size: 18))
                .foregroundColor(p.blue)
                .frame(width: 28)

            VStack(alignment: .leading, spacing: 5) {
                Text(dl.fileName)
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(p.textPrimary)
                    .lineLimit(2)

                if !dl.sourceHost.isEmpty {
                    Text(dl.sourceHost)
                        .font(.caption2)
                        .foregroundColor(p.textDim)
                        .lineLimit(1)
                }

                if dl.totalBytes > 0 {
                    ProgressView(value: dl.progress)
                        .tint(p.blue)
                } else {
                    ProgressView()
                        .progressViewStyle(.linear)
                        .tint(p.blue)
                }

                HStack(spacing: 6) {
                    if dl.totalBytes > 0 {
                        Text("\(MediaDownloadManager.formatByteCount(dl.downloadedBytes)) / \(MediaDownloadManager.formatByteCount(dl.totalBytes)) (\(Int(dl.progress * 100))%)")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(p.textMuted)
                            .lineLimit(1)
                    } else {
                        Text("\(MediaDownloadManager.formatByteCount(dl.downloadedBytes)) / \(zh ? "大小未知" : "Unknown size")")
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundColor(p.textMuted)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                    Text(dl.bytesPerSecond > 0
                         ? MediaDownloadManager.formatSpeed(dl.bytesPerSecond)
                         : (zh ? "连接中…" : "Connecting…"))
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundColor(p.blue)
                        .lineLimit(1)
                }
            }

            Button {
                state.downloadManager.cancel(token: dl.id)
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 18))
                    .foregroundColor(p.iconGray)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(zh ? "取消下载" : "Cancel Download")
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private func completedRow(file: MediaDownloadManager.LocalDownloadedFile, palette p: ThemePalette, zh: Bool) -> some View {
        Button {
            if let prepared = state.downloadManager.prepareShareableURL(
                for: file,
                customFolderBookmarkBase64: state.store.downloadFolderBookmarkBase64
            ) {
                shareURL = prepared
            } else {
                state.showToast(zh ? "文件不存在或已被移除" : "File not found")
                state.downloadManager.refreshCompletedFiles(
                    customFolderBookmarkBase64: state.store.downloadFolderBookmarkBase64
                )
            }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: iconName(for: file.fileName))
                    .font(.system(size: 19))
                    .foregroundColor(iconColor(for: file.fileName, palette: p))
                    .frame(width: 28)

                VStack(alignment: .leading, spacing: 3) {
                    Text(file.fileName)
                        .font(.subheadline.weight(.medium))
                        .foregroundColor(p.textPrimary)
                        .lineLimit(2)
                        .multilineTextAlignment(.leading)

                    HStack(spacing: 6) {
                        Text(MediaDownloadManager.formatByteCount(file.fileSize))
                        Text("·")
                        Text(Self.dateFormatter.string(from: file.modifiedAt))
                    }
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundColor(p.textMuted)
                }

                Spacer(minLength: 4)

                Image(systemName: "square.and.arrow.up")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundColor(p.blue)
            }
            .padding(.vertical, 3)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button(role: .destructive) {
                let ok = state.downloadManager.deleteLocalFile(
                    file,
                    customFolderBookmarkBase64: state.store.downloadFolderBookmarkBase64
                )
                if !ok {
                    state.showToast(zh ? "删除文件失败" : "Failed to delete file")
                }
            } label: {
                Label(zh ? "删除" : "Delete", systemImage: "trash")
            }
        }
    }

    private func iconName(for fileName: String) -> String {
        let ext = URL(fileURLWithPath: fileName).pathExtension.lowercased()
        switch ext {
        case "ipa", "apk": return "app.badge.fill"
        case "zip", "tar", "gz", "tgz", "bz2", "xz", "7z", "rar": return "doc.zipper"
        case "pdf": return "doc.richtext"
        case "png", "jpg", "jpeg", "webp", "gif": return "photo"
        case "mp4", "mov", "webm": return "film"
        default: return "doc.fill"
        }
    }

    private func iconColor(for fileName: String, palette p: ThemePalette) -> Color {
        let ext = URL(fileURLWithPath: fileName).pathExtension.lowercased()
        switch ext {
        case "ipa", "apk": return p.blue
        case "zip", "tar", "gz", "tgz", "bz2", "xz", "7z", "rar": return .orange
        case "pdf": return .red
        case "png", "jpg", "jpeg", "webp", "gif", "mp4", "mov", "webm": return p.green
        default: return p.iconPrimary
        }
    }
}
