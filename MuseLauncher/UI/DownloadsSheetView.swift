import SwiftUI
import UIKit
import QuickLook

/// Full built-in Downloads Center sheet with dual-engine active transfers (live speed & capacity),
/// subfolder navigation, search & category filters, new URL download, new folder,
/// QuickLook in-app preview, rename, delete, and system share / Open in Files export.
public struct DownloadsSheetView: View {
    @EnvironmentObject private var state: AppState

    public init() {}

    public var body: some View {
        DownloadsSheetContent(dm: state.downloadManager)
            .environmentObject(state)
    }
}

private struct DownloadsSheetContent: View {
    private enum FileCategory: String, CaseIterable, Identifiable {
        case all, package, archive, doc, media
        var id: String { rawValue }

        func label(zh: Bool) -> String {
            switch self {
            case .all: return zh ? "全部" : "All"
            case .package: return zh ? "安装包" : "Packages"
            case .archive: return zh ? "压缩包" : "Archives"
            case .doc: return zh ? "文档" : "Docs"
            case .media: return zh ? "媒体" : "Media"
            }
        }
    }

    @EnvironmentObject private var state: AppState
    @ObservedObject var dm: MediaDownloadManager
    @Environment(\.dismiss) private var dismiss

    @State private var searchText: String = ""
    @State private var selectedCategory: FileCategory = .all
    @State private var previewURL: URL?
    @State private var shareURL: URL?

    @State private var showNewURLAlert = false
    @State private var newURLInput = ""
    @State private var showNewFolderAlert = false
    @State private var newFolderInput = ""
    @State private var renameTarget: MediaDownloadManager.LocalDownloadedFile?
    @State private var renameInput = ""

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "MM-dd HH:mm"
        return f
    }()

    var body: some View {
        let p = state.palette
        let zh = Strings.isZh(state.languagePref)
        let bookmark = state.store.downloadFolderBookmarkBase64
        let active = dm.activeDownloads
        let sub = dm.currentRelativeSubpath
        let folderDisplay = state.store.downloadFolderName ?? (zh ? "内部目录 / Muse" : "Internal / Muse")
        let totalSize = dm.completedFiles.reduce(Int64(0)) { $0 + $1.fileSize }

        let visibleFolders: [MediaDownloadManager.LocalFolder] = {
            if !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || selectedCategory != .all {
                return []
            }
            return dm.completedFolders
        }()

        let visibleFiles: [MediaDownloadManager.LocalDownloadedFile] = {
            let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            return dm.completedFiles.filter { file in
                if !q.isEmpty && !file.fileName.lowercased().contains(q) { return false }
                if selectedCategory != .all && category(for: file.fileName) != selectedCategory { return false }
                return true
            }
        }()

        NavigationStack {
            List {
                // Storage header & quick actions
                Section {
                    HStack(spacing: 12) {
                        Image(systemName: "folder.fill")
                            .font(.system(size: 20))
                            .foregroundColor(p.blue)
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 4) {
                                Text(folderDisplay)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundColor(sub.isEmpty ? p.textPrimary : p.blue)
                                    .lineLimit(1)
                                    .onTapGesture {
                                        if !sub.isEmpty {
                                            dm.refreshDirectory(relativeSubpath: "", customFolderBookmarkBase64: bookmark)
                                        }
                                    }
                                if !sub.isEmpty {
                                    Text("/")
                                        .font(.caption)
                                        .foregroundColor(p.textDim)
                                    Text(sub)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundColor(p.textPrimary)
                                        .lineLimit(1)
                                }
                            }
                            Text(zh
                                 ? "\(dm.completedFiles.count) 个文件 · \(dm.completedFolders.count) 个文件夹 · 共 \(MediaDownloadManager.formatByteCount(totalSize))"
                                 : "\(dm.completedFiles.count) files · \(dm.completedFolders.count) folders · \(MediaDownloadManager.formatByteCount(totalSize))")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundColor(p.textMuted)
                        }
                        Spacer()
                        if !sub.isEmpty {
                            Button {
                                let parent = sub.split(separator: "/").dropLast().joined(separator: "/")
                                dm.refreshDirectory(relativeSubpath: parent, customFolderBookmarkBase64: bookmark)
                            } label: {
                                Text(zh ? "返回上级" : "Up")
                                    .font(.caption.weight(.semibold))
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    }
                    .padding(.vertical, 2)

                    HStack(spacing: 10) {
                        Button {
                            if let clip = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines),
                               clip.lowercased().hasPrefix("http://") || clip.lowercased().hasPrefix("https://") {
                                newURLInput = clip
                            } else {
                                newURLInput = ""
                            }
                            showNewURLAlert = true
                        } label: {
                            Label(zh ? "新建链接下载" : "New URL", systemImage: "plus.circle.fill")
                                .font(.caption.weight(.semibold))
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)

                        Button {
                            newFolderInput = ""
                            showNewFolderAlert = true
                        } label: {
                            Label(zh ? "新建文件夹" : "New Folder", systemImage: "folder.badge.plus")
                                .font(.caption.weight(.semibold))
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                    .listRowInsets(EdgeInsets(top: 6, leading: 14, bottom: 6, trailing: 14))

                    Button {
                        if let filesURL = dm.systemFilesAppURL(customFolderBookmarkBase64: bookmark) {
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

                // Active downloads
                if !active.isEmpty {
                    Section(header: Text(zh ? "正在下载 (\(active.count))" : "Downloading (\(active.count))")) {
                        ForEach(active) { dl in
                            activeRow(dl: dl, palette: p, zh: zh)
                        }
                    }
                }

                // Category filter chips
                Section {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(FileCategory.allCases) { cat in
                                let selected = selectedCategory == cat
                                Button {
                                    selectedCategory = cat
                                } label: {
                                    Text(cat.label(zh: zh))
                                        .font(.caption.weight(.semibold))
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 5)
                                        .foregroundColor(selected ? p.accentText : p.textPrimary)
                                        .background(Capsule().fill(selected ? p.blue : p.fillTertiary))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 2)
                    }
                    .listRowInsets(EdgeInsets(top: 4, leading: 12, bottom: 4, trailing: 12))
                }

                // Local folders & files
                Section(header: Text(zh ? "本地目录内容 (\(visibleFolders.count + visibleFiles.count))" : "Local Directory (\(visibleFolders.count + visibleFiles.count))")) {
                    if visibleFolders.isEmpty && visibleFiles.isEmpty && active.isEmpty {
                        HStack {
                            Spacer()
                            VStack(spacing: 8) {
                                Image(systemName: "arrow.down.doc")
                                    .font(.system(size: 28))
                                    .foregroundColor(p.textDim)
                                Text(zh ? "当前目录暂无文件" : "No files in this folder")
                                    .font(.subheadline)
                                    .foregroundColor(p.textMuted)
                                Text(zh ? "点击网页中的资源链接并确认，或点击「新建链接下载」。" : "Tap downloadable links in web pages or tap New URL.")
                                    .font(.caption)
                                    .foregroundColor(p.textDim)
                                    .multilineTextAlignment(.center)
                            }
                            .padding(.vertical, 24)
                            Spacer()
                        }
                        .listRowBackground(Color.clear)
                    } else {
                        ForEach(visibleFolders) { folder in
                            Button {
                                let nextSub = sub.isEmpty ? folder.name : "\(sub)/\(folder.name)"
                                dm.refreshDirectory(relativeSubpath: nextSub, customFolderBookmarkBase64: bookmark)
                            } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: "folder.fill")
                                        .font(.system(size: 20))
                                        .foregroundColor(.orange)
                                        .frame(width: 28)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(folder.name)
                                            .font(.subheadline.weight(.medium))
                                            .foregroundColor(p.textPrimary)
                                            .lineLimit(1)
                                        Text(zh ? "\(folder.fileCount) 项 · \(Self.dateFormatter.string(from: folder.modifiedAt))" : "\(folder.fileCount) items · \(Self.dateFormatter.string(from: folder.modifiedAt))")
                                            .font(.system(size: 11, design: .monospaced))
                                            .foregroundColor(p.textMuted)
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.caption.weight(.semibold))
                                        .foregroundColor(p.textDim)
                                }
                                .padding(.vertical, 2)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                Button(role: .destructive) {
                                    if !dm.deleteLocalFolder(folder, customFolderBookmarkBase64: bookmark) {
                                        state.showToast(zh ? "删除文件夹失败" : "Failed to delete folder")
                                    }
                                } label: {
                                    Label(zh ? "删除" : "Delete", systemImage: "trash")
                                }
                            }
                        }

                        ForEach(visibleFiles) { file in
                            completedRow(file: file, bookmark: bookmark, palette: p, zh: zh)
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .searchable(text: $searchText, prompt: zh ? "搜索文件名" : "Search file name")
            .navigationTitle(zh ? "内置下载中心" : "Downloads")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        dm.refreshDirectory(relativeSubpath: nil, customFolderBookmarkBase64: bookmark)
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
                dm.refreshDirectory(relativeSubpath: nil, customFolderBookmarkBase64: bookmark)
            }
            .sheet(isPresented: Binding(
                get: { previewURL != nil },
                set: { if !$0 { previewURL = nil } }
            )) {
                if let url = previewURL {
                    QuickLookPreviewSheet(url: url)
                }
            }
            .sheet(isPresented: Binding(
                get: { shareURL != nil },
                set: { if !$0 { shareURL = nil } }
            )) {
                if let url = shareURL {
                    ActivityShareSheet(items: [url])
                }
            }
            .background(
                Color.clear
                    .alert(zh ? "新建链接下载" : "New URL Download", isPresented: $showNewURLAlert) {
                        TextField("https://...", text: $newURLInput)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        Button(zh ? "开始下载" : "Download") {
                            let trimmed = newURLInput.trimmingCharacters(in: .whitespacesAndNewlines)
                            guard let url = URL(string: trimmed),
                                  let scheme = url.scheme?.lowercased(),
                                  scheme == "http" || scheme == "https" else {
                                state.showToast(zh ? "请输入有效的 http/https 下载链接" : "Invalid download URL")
                                return
                            }
                            let acct = state.currentAccount
                            dm.downloadDirectURL(
                                url,
                                targetRelativeSubpath: dm.currentRelativeSubpath,
                                proxy: acct?.proxy,
                                accountId: acct?.id,
                                customFolderBookmarkBase64: bookmark
                            )
                        }
                        Button(zh ? "取消" : "Cancel", role: .cancel) {}
                    } message: {
                        Text(zh ? "将通过 URLSession 引擎（自动跟随当前账号代理）下载到当前目录。" : "Downloads via URLSession using the current account proxy.")
                    }
            )
            .background(
                Color.clear
                    .alert(zh ? "新建文件夹" : "New Folder", isPresented: $showNewFolderAlert) {
                        TextField(zh ? "文件夹名称" : "Folder Name", text: $newFolderInput)
                        Button(zh ? "创建" : "Create") {
                            if !dm.createSubfolder(
                                named: newFolderInput,
                                inRelativeSubpath: dm.currentRelativeSubpath,
                                customFolderBookmarkBase64: bookmark
                            ) {
                                state.showToast(zh ? "创建文件夹失败" : "Failed to create folder")
                            }
                        }
                        Button(zh ? "取消" : "Cancel", role: .cancel) {}
                    }
            )
            .background(
                Color.clear
                    .alert(
                        zh ? "重命名文件" : "Rename File",
                        isPresented: Binding(
                            get: { renameTarget != nil },
                            set: { if !$0 { renameTarget = nil } }
                        ),
                        presenting: renameTarget
                    ) { file in
                        TextField(zh ? "新文件名" : "New File Name", text: $renameInput)
                        Button(zh ? "确定" : "Rename") {
                            if !dm.renameLocalFile(file, to: renameInput, customFolderBookmarkBase64: bookmark) {
                                state.showToast(zh ? "重命名失败（可能已存在同名文件）" : "Rename failed")
                            }
                            renameTarget = nil
                        }
                        Button(zh ? "取消" : "Cancel", role: .cancel) {
                            renameTarget = nil
                        }
                    }
            )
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

                Text(dl.sourceHost.isEmpty ? dl.engineLabel : "\(dl.engineLabel) · \(dl.sourceHost)")
                    .font(.caption2)
                    .foregroundColor(p.textDim)
                    .lineLimit(1)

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
                dm.cancel(token: dl.id)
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
    private func completedRow(
        file: MediaDownloadManager.LocalDownloadedFile,
        bookmark: String?,
        palette p: ThemePalette,
        zh: Bool
    ) -> some View {
        HStack(spacing: 12) {
            Button {
                if let prepared = dm.prepareShareableURL(for: file, customFolderBookmarkBase64: bookmark) {
                    previewURL = prepared
                } else {
                    state.showToast(zh ? "文件不存在或已被移除" : "File not found")
                    dm.refreshCompletedFiles(customFolderBookmarkBase64: bookmark)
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
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button {
                if let prepared = dm.prepareShareableURL(for: file, customFolderBookmarkBase64: bookmark) {
                    shareURL = prepared
                }
            } label: {
                Image(systemName: "square.and.arrow.up")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundColor(p.blue)
                    .frame(width: 30, height: 30)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(zh ? "分享 / 打开" : "Share / Open")
        }
        .padding(.vertical, 3)
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(role: .destructive) {
                if !dm.deleteLocalFile(file, customFolderBookmarkBase64: bookmark) {
                    state.showToast(zh ? "删除文件失败" : "Failed to delete file")
                }
            } label: {
                Label(zh ? "删除" : "Delete", systemImage: "trash")
            }

            Button {
                renameInput = file.fileName
                renameTarget = file
            } label: {
                Label(zh ? "重命名" : "Rename", systemImage: "pencil")
            }
            .tint(.orange)
        }
    }

    private func category(for fileName: String) -> FileCategory {
        let ext = URL(fileURLWithPath: fileName).pathExtension.lowercased()
        switch ext {
        case "ipa", "apk", "dmg", "pkg", "exe", "msi", "deb", "rpm", "appimage":
            return .package
        case "zip", "tar", "gz", "tgz", "bz2", "xz", "7z", "rar", "iso":
            return .archive
        case "pdf", "txt", "md", "json", "csv", "doc", "docx", "xls", "xlsx", "sha256", "sha512", "sig", "asc":
            return .doc
        case "png", "jpg", "jpeg", "webp", "gif", "mp4", "mov", "webm":
            return .media
        default:
            return .doc
        }
    }

    private func iconName(for fileName: String) -> String {
        switch category(for: fileName) {
        case .package: return "app.badge.fill"
        case .archive: return "doc.zipper"
        case .media:
            let ext = URL(fileURLWithPath: fileName).pathExtension.lowercased()
            return ["mp4", "mov", "webm"].contains(ext) ? "film" : "photo"
        case .doc, .all:
            return URL(fileURLWithPath: fileName).pathExtension.lowercased() == "pdf" ? "doc.richtext" : "doc.fill"
        }
    }

    private func iconColor(for fileName: String, palette p: ThemePalette) -> Color {
        switch category(for: fileName) {
        case .package: return p.blue
        case .archive: return .orange
        case .media: return p.green
        case .doc, .all:
            return URL(fileURLWithPath: fileName).pathExtension.lowercased() == "pdf" ? .red : p.iconPrimary
        }
    }
}

private struct QuickLookPreviewSheet: UIViewControllerRepresentable {
    let url: URL

    func makeCoordinator() -> Coordinator {
        Coordinator(url: url)
    }

    func makeUIViewController(context: Context) -> UINavigationController {
        let controller = QLPreviewController()
        controller.dataSource = context.coordinator
        return UINavigationController(rootViewController: controller)
    }

    func updateUIViewController(_ uiViewController: UINavigationController, context: Context) {
        context.coordinator.url = url
        if let ql = uiViewController.viewControllers.first as? QLPreviewController {
            ql.reloadData()
        }
    }

    final class Coordinator: NSObject, QLPreviewControllerDataSource {
        var url: URL
        init(url: URL) { self.url = url }
        func numberOfPreviewItems(in controller: QLPreviewController) -> Int { 1 }
        func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> QLPreviewItem {
            url as NSURL
        }
    }
}
