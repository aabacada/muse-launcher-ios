import SwiftUI

/// Lightweight sheet for creating a new isolated account with site presets
/// (Muse / X / Antigravity) or any custom URL.
public struct AddAccountSheetView: View {
    @EnvironmentObject private var state: AppState
    @Environment(\.dismiss) private var dismiss

    private enum SelectionKind: String, Hashable {
        case muse, x, antigravity, github, custom
    }

    @State private var selection: SelectionKind = .muse
    @State private var urlText: String = MuseUrlHelper.startURL
    @State private var nameText: String = ""
    @State private var avatarText: String = "m"
    @State private var tagsText: String = ""
    @State private var selectedGroupId: String = ""
    @State private var inheritProxy: Bool = true
    @State private var nameEditedManually: Bool = false
    @State private var avatarEditedManually: Bool = false
    @State private var errorMessage: String?

    public init() {}

    public var body: some View {
        let zh = Strings.isZh(state.languagePref)
        let currentProxy = state.currentAccount?.proxy.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        NavigationStack {
            Form {
                Section(header: Text(zh ? "选择站点" : "Choose Site")) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            presetChip(kind: .muse, label: "Muse", icon: "sparkles")
                            presetChip(kind: .x, label: "X", icon: "at")
                            presetChip(kind: .antigravity, label: "Antigravity", icon: "paperplane.fill")
                            presetChip(kind: .github, label: "GitHub", icon: "chevron.left.forwardslash.chevron.right")
                            presetChip(kind: .custom, label: zh ? "自定义网址" : "Custom URL", icon: "globe")
                        }
                        .padding(.vertical, 2)
                    }
                    .listRowInsets(EdgeInsets(top: 8, leading: 12, bottom: 8, trailing: 12))

                    VStack(alignment: .leading, spacing: 4) {
                        Text(zh ? "目标网址" : "Target URL")
                            .font(.caption)
                            .foregroundColor(.secondary)
                        TextField("https://example.com/", text: $urlText)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .font(.system(.subheadline, design: .monospaced))
                            .onChange(of: urlText) { _, newVal in
                                errorMessage = nil
                                if selection != .custom {
                                    let trimmed = newVal.trimmingCharacters(in: .whitespacesAndNewlines)
                                    if trimmed != presetURL(for: selection) {
                                        selection = .custom
                                    }
                                }
                                if !avatarEditedManually, let norm = MuseUrlHelper.normalizeUserInputURL(newVal) {
                                    avatarText = MuseUrlHelper.defaultAvatar(for: norm)
                                }
                            }
                    }

                    if selection == .antigravity {
                        HStack(spacing: 6) {
                            Image(systemName: "character.book.closed")
                                .font(.caption)
                                .foregroundColor(state.palette.blue)
                            Text(zh ? "将自动应用 Antigravity-Hans 简体中文汉化（可在设置或地址栏「⋮」菜单切换）" : "Antigravity-Hans Chinese translation applies automatically (toggle in settings or the address bar ⋮ menu).")
                                .font(.caption2)
                                .foregroundColor(.secondary)
                        }
                    } else if selection == .github {
                        HStack(spacing: 6) {
                            Image(systemName: "character.book.closed")
                                .font(.caption)
                                .foregroundColor(state.palette.blue)
                            Text(zh ? "将自动应用 GitHub 完整简体中文汉化（避开代码区与 README，可在地址栏「⋮」菜单切换）" : "Full GitHub Chinese translation applies automatically (skips code and README; toggle in the address bar ⋮ menu).")
                                .font(.caption2)
                                .foregroundColor(.secondary)
                        }
                    }
                }

                Section(header: Text(zh ? "账号信息（可选）" : "Account Details (Optional)")) {
                    TextField(
                        zh ? "名称（留空自动命名）" : "Name (auto if blank)",
                        text: $nameText
                    )
                    .onChange(of: nameText) { _, newVal in
                        if !newVal.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            nameEditedManually = true
                        }
                    }

                    TextField(
                        zh ? "文字头像（1-2 字符或 Emoji）" : "Text avatar (1-2 chars/Emoji)",
                        text: $avatarText
                    )
                    .onChange(of: avatarText) { _, _ in
                        avatarEditedManually = true
                    }

                    TextField(zh ? "标签（逗号分隔）" : "Tags (comma-separated)", text: $tagsText)

                    if !state.accountGroups.isEmpty {
                        Picker(zh ? "所属分组" : "Group", selection: $selectedGroupId) {
                            Text(zh ? "不分组（独立显示）" : "None (Ungrouped)").tag("")
                            ForEach(state.accountGroups) { g in
                                Text(g.name).tag(g.id)
                            }
                        }
                    }

                    if !currentProxy.isEmpty {
                        Toggle(zh ? "继承当前账号的代理配置" : "Inherit current account proxy", isOn: $inheritProxy)
                            .tint(state.palette.green)
                    }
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
            .navigationTitle(zh ? "新建多开账号" : "New Account")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(zh ? "取消" : "Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(zh ? "创建" : "Create") {
                        createAccount(zh: zh, currentProxy: currentProxy)
                    }
                    .fontWeight(.semibold)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func presetChip(kind: SelectionKind, label: String, icon: String) -> some View {
        let selected = selection == kind
        return Button {
            selection = kind
            errorMessage = nil
            if kind == .custom {
                if MuseUrlHelper.SitePreset.presets.contains(where: { $0.url == urlText }) {
                    urlText = ""
                }
                if !avatarEditedManually { avatarText = "W" }
                if !nameEditedManually { nameText = "" }
            } else {
                let target = presetURL(for: kind)
                urlText = target
                if !avatarEditedManually {
                    avatarText = MuseUrlHelper.defaultAvatar(for: target)
                }
                if !nameEditedManually {
                    nameText = ""
                }
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .semibold))
                Text(label)
                    .font(.system(size: 13, weight: .medium))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .foregroundColor(selected ? state.palette.accentText : state.palette.textPrimary)
            .background(
                Capsule().fill(selected ? state.palette.blue : state.palette.fillTertiary)
            )
        }
        .buttonStyle(.plain)
    }

    private func presetURL(for kind: SelectionKind) -> String {
        switch kind {
        case .muse: return MuseUrlHelper.startURL
        case .x: return MuseUrlHelper.xURL
        case .antigravity: return MuseUrlHelper.antigravityURL
        case .github: return MuseUrlHelper.githubURL
        case .custom: return urlText
        }
    }

    private func createAccount(zh: Bool, currentProxy: String) {
        let raw = urlText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let normalizedURL = MuseUrlHelper.normalizeUserInputURL(raw) else {
            errorMessage = zh ? "请输入有效的网址（如 x.com 或 https://example.com）" : "Please enter a valid URL (e.g. x.com or https://example.com)."
            return
        }
        let tags = tagsText
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let chosenProxy = (!currentProxy.isEmpty && inheritProxy) ? currentProxy : ""
        let trimmedName = nameText.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedAvatar = avatarText.trimmingCharacters(in: .whitespacesAndNewlines)

        _ = state.addAccount(
            name: trimmedName.isEmpty ? nil : trimmedName,
            avatar: trimmedAvatar,
            proxy: chosenProxy,
            tags: tags,
            homeURL: normalizedURL,
            groupId: selectedGroupId.isEmpty ? nil : selectedGroupId
        )
        dismiss()
    }
}
