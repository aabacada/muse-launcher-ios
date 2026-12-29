import SwiftUI

/// Global bookmarks sheet shared across all accounts.
public struct BookmarksSheetView: View {
    @EnvironmentObject private var state: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var quickTitle: String = ""
    @State private var showAddEditor = false
    @State private var editingBookmark: Bookmark?

    public init() {}

    public var body: some View {
        let zh = Strings.isZh(state.languagePref)
        let currentValidURL = (!state.isBlankStartScreen ? MuseUrlHelper.normalizeUserInputURL(state.currentURL) : nil)
        let isBookmarked = state.isCurrentURLBookmarked()

        NavigationStack {
            List {
                if let urlStr = currentValidURL {
                    Section(header: Text(zh ? "当前页面" : "Current Page")) {
                        if isBookmarked {
                            HStack(spacing: 8) {
                                Image(systemName: "bookmark.fill")
                                    .foregroundColor(.green)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(zh ? "当前网页已在书签中" : "Current page is bookmarked")
                                        .font(.subheadline.weight(.medium))
                                    Text(urlStr)
                                        .font(.caption2)
                                        .foregroundColor(.secondary)
                                        .lineLimit(1)
                                }
                            }
                        } else {
                            VStack(alignment: .leading, spacing: 8) {
                                TextField(zh ? "书签名称" : "Bookmark Title", text: $quickTitle)
                                    .font(.subheadline)
                                Text(urlStr)
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                                    .lineLimit(1)
                                Button {
                                    if state.addBookmark(title: quickTitle, url: urlStr) != nil {
                                        state.showToast(zh ? "已收藏到全局书签" : "Saved to global bookmarks")
                                    }
                                } label: {
                                    Label(zh ? "收藏当前网页" : "Bookmark Current Page", systemImage: "bookmark.fill")
                                        .font(.subheadline.weight(.semibold))
                                        .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.borderedProminent)
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }

                Section(header: Text(zh ? "全部书签（全账号通用）" : "All Bookmarks (Shared Across Accounts)")) {
                    if state.bookmarks.isEmpty {
                        VStack(spacing: 6) {
                            Image(systemName: "bookmark.slash")
                                .font(.system(size: 24))
                                .foregroundColor(.secondary)
                            Text(zh ? "暂无收藏书签" : "No bookmarks yet")
                                .font(.subheadline)
                                .foregroundColor(.secondary)
                            Text(zh ? "可一键收藏当前网页，或点击右上角 + 手动添加" : "Bookmark the current page or tap + to add one")
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 20)
                    } else {
                        ForEach(state.bookmarks) { bm in
                            HStack(spacing: 10) {
                                Image(systemName: "bookmark.fill")
                                    .font(.system(size: 14))
                                    .foregroundColor(state.palette.blue)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(bm.title)
                                        .font(.subheadline.weight(.medium))
                                        .foregroundColor(.primary)
                                        .lineLimit(1)
                                    Text(bm.url)
                                        .font(.caption2)
                                        .foregroundColor(.secondary)
                                        .lineLimit(1)
                                }
                                Spacer()
                                Menu {
                                    Button {
                                        editingBookmark = bm
                                    } label: {
                                        Label(zh ? "编辑" : "Edit", systemImage: "pencil")
                                    }
                                    Button(role: .destructive) {
                                        state.deleteBookmark(id: bm.id)
                                    } label: {
                                        Label(zh ? "删除" : "Delete", systemImage: "trash")
                                    }
                                } label: {
                                    Image(systemName: "ellipsis.circle")
                                        .font(.system(size: 16))
                                        .foregroundColor(.secondary)
                                        .padding(4)
                                }
                                .buttonStyle(.borderless)
                            }
                            .contentShape(Rectangle())
                            .onTapGesture {
                                state.openBookmark(bm)
                            }
                        }
                        .onMove { source, destination in
                            state.moveBookmarks(fromOffsets: source, toOffset: destination)
                        }
                        .onDelete { offsets in
                            let targets = offsets.map { state.bookmarks[$0].id }
                            for id in targets {
                                state.deleteBookmark(id: id)
                            }
                        }
                    }
                }
            }
            .appleFormSurface(palette: state.palette)
            .navigationTitle(zh ? "全局书签" : "Bookmarks")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        showAddEditor = true
                    } label: {
                        Image(systemName: "plus")
                    }
                    .accessibilityLabel(zh ? "添加书签" : "Add Bookmark")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(zh ? "完成" : "Done") { dismiss() }
                }
            }
            .onAppear {
                let rawTitle = state.currentPageTitle.trimmingCharacters(in: .whitespacesAndNewlines)
                if !rawTitle.isEmpty {
                    quickTitle = rawTitle
                } else {
                    quickTitle = MuseUrlHelper.shortSiteLabel(for: state.currentURL)
                }
            }
            .sheet(isPresented: $showAddEditor) {
                BookmarkEditorSheet(existing: nil)
                    .environmentObject(state)
                    .appleSheetChrome(palette: state.palette)
            }
            .sheet(item: $editingBookmark) { bm in
                BookmarkEditorSheet(existing: bm)
                    .environmentObject(state)
                    .appleSheetChrome(palette: state.palette)
            }
        }
        .presentationDetents([.medium, .large])
    }
}

private struct BookmarkEditorSheet: View {
    @EnvironmentObject private var state: AppState
    @Environment(\.dismiss) private var dismiss

    let existing: Bookmark?
    @State private var title: String
    @State private var url: String
    @State private var errorMessage: String?

    init(existing: Bookmark?) {
        self.existing = existing
        _title = State(initialValue: existing?.title ?? "")
        _url = State(initialValue: existing?.url ?? "")
    }

    var body: some View {
        let zh = Strings.isZh(state.languagePref)
        NavigationStack {
            Form {
                Section {
                    TextField(zh ? "书签名称（留空使用域名）" : "Title (defaults to host)", text: $title)
                    TextField("https://example.com/", text: $url)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .font(.system(.subheadline, design: .monospaced))
                }
                if let errorMessage {
                    Section {
                        Text(errorMessage)
                            .font(.caption)
                            .foregroundColor(.red)
                    }
                }
            }
            .appleFormSurface(palette: state.palette)
            .navigationTitle(existing == nil ? (zh ? "新建书签" : "New Bookmark") : (zh ? "编辑书签" : "Edit Bookmark"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(zh ? "取消" : "Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(zh ? "保存" : "Save") {
                        guard let normalized = MuseUrlHelper.normalizeUserInputURL(url) else {
                            errorMessage = zh ? "请输入有效的网址（如 x.com 或 https://...）" : "Please enter a valid URL"
                            return
                        }
                        if var bm = existing {
                            bm.title = title
                            bm.url = normalized
                            _ = state.updateBookmark(bm)
                        } else {
                            _ = state.addBookmark(title: title, url: normalized)
                        }
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
        .presentationDetents([.medium])
    }
}
