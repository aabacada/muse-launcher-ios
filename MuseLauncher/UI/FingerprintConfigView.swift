import SwiftUI

/// Per-account browser fingerprint configurator aligned with https://ip.cx/claude's 10 detection signals,
/// featuring 7 built-in regional presets (US/JP/KR/SG/HK/CN/GB), proxy-region auto-match,
/// 2-button language switching (Region Default / Simplified Chinese), and live risk score preview.
public struct FingerprintConfigView: View {
    @EnvironmentObject private var state: AppState
    @Environment(\.dismiss) private var dismiss

    public let account: Account
    public let onSave: (AccountFingerprint, Bool) -> Void

    @State private var draft: AccountFingerprint

    public init(account: Account, initial: AccountFingerprint? = nil, onSave: @escaping (AccountFingerprint, Bool) -> Void) {
        self.account = account
        self.onSave = onSave
        let base = initial ?? account.fingerprint ?? .disabled
        _draft = State(initialValue: base)
    }

    public var body: some View {
        let p = state.palette
        let zh = Strings.isZh(state.languagePref)
        let assessment = draft.evaluateRisk()
        let inferredProxyRegion = AccountFingerprint.inferRegion(fromProxy: account.proxy)
        let tierColor: Color = {
            switch assessment.tier {
            case .low: return p.green
            case .medium: return .orange
            case .high: return .red
            }
        }()

        NavigationStack {
            Form {
                // Master switch & smart helpers
                Section(
                    header: Text(zh ? "账号：\(account.name)" : "Account: \(account.name)"),
                    footer: Text(zh
                        ? "默认关闭（跟随真实设备）。开启后将在文档起始阶段按当前账号隔离注入时区、语言、Intl、字体探测与 WebRTC 设置，保存后自动重载当前网页生效。"
                        : "Off by default (real device). When enabled, injects isolated timezone, language, Intl, font isolation, and WebRTC rules at document start and reloads.")
                ) {
                    Toggle(zh ? "启用独立指纹伪装" : "Enable Fingerprint Spoofing", isOn: Binding(
                        get: { draft.enabled },
                        set: { newVal in
                            if newVal && draft.presetKey == "off" {
                                draft = .preset(for: inferredProxyRegion ?? .us)
                            } else {
                                draft.enabled = newVal
                            }
                        }
                    ))
                    .tint(p.green)

                    if let proxyRegion = inferredProxyRegion {
                        Button {
                            draft.applyRegionPreset(proxyRegion)
                        } label: {
                            Label(
                                zh
                                    ? "一键按代理节点地区匹配（\(proxyRegion.flag) \(proxyRegion.name(zh: true))）"
                                    : "Match Proxy Region (\(proxyRegion.flag) \(proxyRegion.name(zh: false)))",
                                systemImage: "bolt.shield.fill"
                            )
                            .font(.subheadline.weight(.medium))
                        }
                    }

                    Button {
                        onSave(draft, true)
                        dismiss()
                    } label: {
                        Label(zh ? "保存并前往 ip.cx/claude 实测" : "Save & Test on ip.cx/claude", systemImage: "checkmark.shield")
                            .font(.subheadline.weight(.medium))
                    }
                }

                // Live risk score preview
                Section(header: Text(zh ? "预估 ip.cx/claude 风险分" : "Estimated ip.cx/claude Risk")) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("\(assessment.totalScore) / 100 · \(assessment.tier.label(zh: zh))")
                                .font(.subheadline.weight(.bold))
                                .foregroundColor(tierColor)
                            Spacer()
                            Text(zh ? "命中 \(assessment.hits.count) / 10 项" : "\(assessment.hits.count) / 10 hits")
                                .font(.system(size: 11, design: .monospaced))
                                .foregroundColor(p.textMuted)
                        }
                        ProgressView(value: Double(assessment.totalScore), total: 100)
                            .tint(tierColor)
                        if assessment.hits.isEmpty {
                            Text(zh ? "10 项检测信号全部安全，未命中高风险特征。" : "All 10 signals look clean.")
                                .font(.caption)
                                .foregroundColor(p.textMuted)
                        } else {
                            let summary = assessment.hits.map { "\($0.title(zh: zh)) (+\($0.score))" }.joined(separator: "、")
                            Text(zh ? "命中：\(summary)" : "Hits: \(summary)")
                                .font(.caption)
                                .foregroundColor(p.textMuted)
                        }
                    }
                    .padding(.vertical, 2)
                }

                // 7 Built-in Region Presets + Custom
                Section(header: Text(zh ? "一键切换区域预设（7 个内置地区）" : "Region Presets")) {
                    let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 4)
                    LazyVGrid(columns: columns, spacing: 8) {
                        ForEach(FingerprintRegion.allCases) { region in
                            let selected = draft.enabled && draft.presetKey == region.rawValue
                            Button {
                                draft.applyRegionPreset(region)
                            } label: {
                                VStack(spacing: 3) {
                                    Text(region.flag)
                                        .font(.system(size: 18))
                                    Text(region.name(zh: zh))
                                        .font(.system(size: 11, weight: .semibold))
                                        .lineLimit(1)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 7)
                                .foregroundColor(selected ? p.accentText : p.textPrimary)
                                .background(
                                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                                        .fill(selected ? p.blue : p.fillTertiary)
                                )
                            }
                            .buttonStyle(.plain)
                        }

                        let customSelected = draft.enabled && draft.presetKey == "custom"
                        Button {
                            draft.enabled = true
                            draft.presetKey = "custom"
                        } label: {
                            VStack(spacing: 3) {
                                Text("🎛️")
                                    .font(.system(size: 18))
                                Text(zh ? "自定义" : "Custom")
                                    .font(.system(size: 11, weight: .semibold))
                                    .lineLimit(1)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 7)
                            .foregroundColor(customSelected ? p.accentText : p.textPrimary)
                            .background(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .fill(customSelected ? p.blue : p.fillTertiary)
                            )
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.vertical, 4)
                }

                // 10 ip.cx/claude signal controls
                Section(header: Text(zh ? "ip.cx/claude 检测信号明细（共 10 项）" : "Detection Signals (10 Items)")) {
                    // 1. System Timezone (24)
                    VStack(alignment: .leading, spacing: 6) {
                        signalHeader(title: zh ? "1. 系统时区" : "1. System Timezone", weight: 24, score: assessment.signals[0].score, palette: p)
                        Picker(zh ? "常用时区" : "Common Timezones", selection: Binding(
                            get: { AccountFingerprint.commonTimezones.contains(draft.timezone) ? draft.timezone : "" },
                            set: { val in
                                guard !val.isEmpty else { return }
                                draft.timezone = val
                                draft.markCustomIfNeeded()
                            }
                        )) {
                            ForEach(AccountFingerprint.commonTimezones, id: \.self) { tz in
                                Text(tz).tag(tz)
                            }
                            Text(zh ? "自定义" : "Custom").tag("")
                        }
                        .labelsHidden()
                        TextField("America/Los_Angeles", text: Binding(
                            get: { draft.timezone },
                            set: {
                                draft.timezone = $0
                                draft.markCustomIfNeeded()
                            }
                        ))
                        .font(.system(.footnote, design: .monospaced))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    }
                    .padding(.vertical, 2)

                    // 2. Browser Language (18) — EXACTLY 2 quick buttons: Region Default & Simplified Chinese
                    VStack(alignment: .leading, spacing: 8) {
                        signalHeader(title: zh ? "2. 浏览器语言" : "2. Browser Language", weight: 18, score: assessment.signals[1].score, palette: p)
                        let baseRegion = draft.baseRegion
                        let isRegionActive = draft.isUsingRegionDefaultLanguage
                        let isCnActive = draft.isUsingSimplifiedChineseLanguage && !isRegionActive
                        HStack(spacing: 8) {
                            Button {
                                draft.applyRegionDefaultLanguage()
                            } label: {
                                Text(zh ? "区域默认 (\(baseRegion.defaultPrimaryLanguage))" : "Region (\(baseRegion.defaultPrimaryLanguage))")
                                    .font(.caption.weight(.semibold))
                                    .lineLimit(1)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 7)
                                    .foregroundColor(isRegionActive ? p.accentText : p.textPrimary)
                                    .background(
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .fill(isRegionActive ? p.blue : p.fillTertiary)
                                    )
                            }
                            .buttonStyle(.plain)

                            Button {
                                draft.applySimplifiedChineseLanguage()
                            } label: {
                                Text(zh ? "简中 zh-CN" : "zh-CN")
                                    .font(.caption.weight(.semibold))
                                    .lineLimit(1)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 7)
                                    .foregroundColor(isCnActive || (draft.baseRegion == .cn && draft.isUsingSimplifiedChineseLanguage) ? p.accentText : p.textPrimary)
                                    .background(
                                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                                            .fill(isCnActive || (draft.baseRegion == .cn && draft.isUsingSimplifiedChineseLanguage) ? p.blue : p.fillTertiary)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                        TextField("en-US, en", text: Binding(
                            get: { draft.languages },
                            set: {
                                draft.languages = $0
                                draft.markCustomIfNeeded()
                            }
                        ))
                        .font(.system(.footnote, design: .monospaced))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        Text(zh
                             ? "在 \(baseRegion.flag) \(baseRegion.name(zh: true)) 预设基础上切换语言，保留时区/字体/WebRTC 等其余 9 项配置。"
                             : "Switches language on top of \(baseRegion.flag) \(baseRegion.name(zh: false)) preset while keeping the other 9 signals.")
                            .font(.caption2)
                            .foregroundColor(p.textDim)
                    }
                    .padding(.vertical, 2)

                    // 3. Installed Chinese Fonts (14)
                    Toggle(isOn: Binding(
                        get: { draft.isolateChineseFonts },
                        set: {
                            draft.isolateChineseFonts = $0
                            draft.markCustomIfNeeded()
                        }
                    )) {
                        signalHeader(title: zh ? "3. 隔离已安装中文字体" : "3. Isolate Chinese Fonts", weight: 14, score: assessment.signals[2].score, palette: p)
                    }
                    .tint(p.green)

                    // 4. Vendor Fonts (10)
                    Toggle(isOn: Binding(
                        get: { draft.isolateVendorFonts },
                        set: {
                            draft.isolateVendorFonts = $0
                            draft.markCustomIfNeeded()
                        }
                    )) {
                        signalHeader(title: zh ? "4. 隔离国产厂商字体" : "4. Isolate Vendor Fonts", weight: 10, score: assessment.signals[3].score, palette: p)
                    }
                    .tint(p.green)

                    // 5. WebRTC (10)
                    Toggle(isOn: Binding(
                        get: { draft.blockWebRTC },
                        set: {
                            draft.blockWebRTC = $0
                            draft.markCustomIfNeeded()
                        }
                    )) {
                        signalHeader(title: zh ? "5. 阻断 WebRTC IP 泄露" : "5. Block WebRTC Leak", weight: 10, score: assessment.signals[4].score, palette: p)
                    }
                    .tint(p.green)

                    // 6. Browser / UA (8)
                    VStack(alignment: .leading, spacing: 6) {
                        signalHeader(title: zh ? "6. 浏览器 / UA 标识" : "6. Browser / UA", weight: 8, score: assessment.signals[5].score, palette: p)
                        Picker(zh ? "浏览器配置" : "Browser Profile", selection: Binding(
                            get: { draft.browserProfile },
                            set: {
                                draft.browserProfile = $0
                                draft.markCustomIfNeeded()
                            }
                        )) {
                            ForEach(FingerprintBrowserProfile.allCases) { profile in
                                Text(profile.displayName(zh: zh)).tag(profile)
                            }
                        }
                        .labelsHidden()
                        if draft.browserProfile == .custom {
                            TextField("Mozilla/5.0 ...", text: Binding(
                                get: { draft.customUserAgent },
                                set: {
                                    draft.customUserAgent = $0
                                    draft.markCustomIfNeeded()
                                }
                            ), axis: .vertical)
                            .lineLimit(2...4)
                            .font(.system(.caption, design: .monospaced))
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        }
                    }
                    .padding(.vertical, 2)

                    // 7. Device Brand (6)
                    VStack(alignment: .leading, spacing: 6) {
                        signalHeader(title: zh ? "7. 设备品牌型号" : "7. Device Brand", weight: 6, score: assessment.signals[6].score, palette: p)
                        Picker(zh ? "设备品牌" : "Device Brand", selection: Binding(
                            get: { draft.deviceBrand },
                            set: {
                                draft.deviceBrand = $0
                                draft.markCustomIfNeeded()
                            }
                        )) {
                            ForEach(FingerprintDeviceBrand.allCases) { brand in
                                Text(brand.displayName(zh: zh)).tag(brand)
                            }
                        }
                        .labelsHidden()
                    }
                    .padding(.vertical, 2)

                    // 8. Intl Locale (4)
                    VStack(alignment: .leading, spacing: 6) {
                        signalHeader(title: zh ? "8. Intl 区域设置" : "8. Intl Locale", weight: 4, score: assessment.signals[7].score, palette: p)
                        TextField("en-US", text: Binding(
                            get: { draft.intlLocale },
                            set: {
                                draft.intlLocale = $0
                                draft.markCustomIfNeeded()
                            }
                        ))
                        .font(.system(.footnote, design: .monospaced))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    }
                    .padding(.vertical, 2)

                    // 9. Timezone Offset (3)
                    VStack(alignment: .leading, spacing: 6) {
                        signalHeader(title: zh ? "9. 时区偏移" : "9. Timezone Offset", weight: 3, score: assessment.signals[8].score, palette: p)
                        Toggle(zh ? "跟随系统时区" : "Auto-sync with Timezone", isOn: Binding(
                            get: { draft.autoSyncOffset },
                            set: {
                                draft.autoSyncOffset = $0
                                if $0 {
                                    draft.utcOffsetHours = AccountFingerprint.utcOffsetHours(forTimezone: draft.timezone, fallback: draft.utcOffsetHours)
                                }
                                draft.markCustomIfNeeded()
                            }
                        ))
                        .tint(p.green)
                        Picker(zh ? "UTC 偏移" : "UTC Offset", selection: Binding(
                            get: { draft.resolvedUTCOffsetHours },
                            set: {
                                draft.autoSyncOffset = false
                                draft.utcOffsetHours = $0
                                draft.markCustomIfNeeded()
                            }
                        )) {
                            ForEach([-8, -5, 0, 1, 6, 8, 9, 11], id: \.self) { h in
                                Text(AccountFingerprint.formatUTCOffset(h)).tag(h)
                            }
                        }
                        .disabled(draft.autoSyncOffset)
                    }
                    .padding(.vertical, 2)

                    // 10. Emoji Style (3)
                    VStack(alignment: .leading, spacing: 6) {
                        signalHeader(title: zh ? "10. Emoji 渲染风格" : "10. Emoji Style", weight: 3, score: assessment.signals[9].score, palette: p)
                        Picker(zh ? "Emoji 风格" : "Emoji Style", selection: Binding(
                            get: { draft.emojiStyle },
                            set: {
                                draft.emojiStyle = $0
                                draft.markCustomIfNeeded()
                            }
                        )) {
                            ForEach(FingerprintEmojiStyle.allCases) { style in
                                Text(style.displayName(zh: zh)).tag(style)
                            }
                        }
                        .labelsHidden()
                    }
                    .padding(.vertical, 2)
                }
                .opacity(draft.enabled ? 1.0 : 0.65)
            }
            .navigationTitle(zh ? "浏览器指纹伪装" : "Fingerprint")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(zh ? "取消" : "Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(zh ? "保存" : "Save") {
                        onSave(draft, false)
                        dismiss()
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func signalHeader(title: String, weight: Int, score: Int, palette p: ThemePalette) -> some View {
        HStack(spacing: 6) {
            Text(title)
                .font(.subheadline.weight(.medium))
                .foregroundColor(p.textPrimary)
            Text("\(weight)")
                .font(.system(size: 10, weight: .semibold, design: .monospaced))
                .foregroundColor(p.textMuted)
                .padding(.horizontal, 5)
                .padding(.vertical, 1)
                .background(Capsule().fill(p.fillTertiary))
            Spacer()
            Text("+\(score)")
                .font(.system(size: 11, weight: .bold, design: .monospaced))
                .foregroundColor(score == 0 ? p.green : (Double(score) >= Double(weight) * 0.6 ? .red : .orange))
        }
    }
}
