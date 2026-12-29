import SwiftUI

/// Full-screen lock overlay shown when App Password Lock is enabled.
public struct AppLockOverlayView: View {
    @EnvironmentObject private var state: AppState
    @State private var passwordInput: String = ""
    @State private var showPlaintext: Bool = false
    @State private var errorMessage: String?
    @FocusState private var isFocused: Bool

    public init() {}

    public var body: some View {
        let p = state.palette
        let zh = Strings.isZh(state.languagePref)

        ZStack {
            p.bg.ignoresSafeArea()

            VStack(spacing: 18) {
                Image(systemName: "lock.shield.fill")
                    .font(.system(size: p.style == .classicDefault ? 52 : 34))
                    .foregroundColor(p.blue)
                    .frame(width: p.style == .classicDefault ? 58 : 74, height: p.style == .classicDefault ? 58 : 74)
                    .background {
                        if p.style != .classicDefault {
                            RoundedRectangle(cornerRadius: 22, style: .continuous)
                                .fill(p.rowActive)
                        }
                    }

                VStack(spacing: 6) {
                    Text(zh ? "网页多开" : "网页多开")
                        .font(.system(size: 22, weight: .bold))
                        .foregroundColor(p.textPrimary)
                    Text(zh ? "请输入应用密码以解锁" : "Enter passcode to unlock")
                        .font(.system(size: 14))
                        .foregroundColor(p.textMuted)
                }

                HStack(spacing: 8) {
                    Group {
                        if showPlaintext {
                            TextField(zh ? "应用密码" : "Passcode", text: $passwordInput)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                        } else {
                            SecureField(zh ? "应用密码" : "Passcode", text: $passwordInput)
                        }
                    }
                    .font(.system(size: 16))
                    .foregroundColor(p.textPrimary)
                    .submitLabel(.done)
                    .focused($isFocused)
                    .onSubmit {
                        attemptUnlock(zh: zh)
                    }

                    Button {
                        showPlaintext.toggle()
                    } label: {
                        Image(systemName: showPlaintext ? "eye.slash" : "eye")
                            .font(.system(size: 15))
                            .foregroundColor(p.iconGray)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .background(
                    RoundedRectangle(cornerRadius: p.controlRadius, style: .continuous)
                        .fill(p.style == .classicDefault ? p.inputBg : p.groupedBg)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: p.controlRadius, style: .continuous)
                        .stroke(errorMessage != nil ? Color.red : p.line, lineWidth: errorMessage != nil ? 1 : p.cardStrokeWidth)
                )
                .frame(maxWidth: 320)

                if !state.appLockHint.isEmpty {
                    HStack(spacing: 6) {
                        Image(systemName: "lightbulb.fill")
                            .font(.system(size: 12))
                            .foregroundColor(.orange)
                        Text(zh ? "密码提示：\(state.appLockHint)" : "Hint: \(state.appLockHint)")
                            .font(.system(size: 13))
                            .foregroundColor(p.textMuted)
                    }
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background(Capsule().fill(p.style == .classicDefault ? p.cardBg : p.fillTertiary))
                    .overlay(
                        Capsule().stroke(p.line, lineWidth: p.cardStrokeWidth > 0 ? 0.6 : 0)
                    )
                }

                if let errorMessage {
                    Text(errorMessage)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(.red)
                }

                Button {
                    attemptUnlock(zh: zh)
                } label: {
                    Text(zh ? "解锁" : "Unlock")
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(p.accentText)
                        .frame(maxWidth: 320)
                        .padding(.vertical, 12)
                        .background(RoundedRectangle(cornerRadius: p.controlRadius, style: .continuous).fill(p.blue))
                }
                .buttonStyle(ApplePressButtonStyle())
                .disabled(passwordInput.isEmpty)
            }
            .padding(.horizontal, 28)
        }
        .onAppear {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                isFocused = true
            }
        }
    }

    private func attemptUnlock(zh: Bool) {
        if state.unlockApp(with: passwordInput) {
            errorMessage = nil
            passwordInput = ""
            isFocused = false
            if !state.isBlankStartScreen {
                state.webViewPool.checkLoginStatus(accountId: state.currentAccountId)
            }
        } else {
            errorMessage = zh ? "密码错误，请重试" : "Incorrect passcode, please try again"
            passwordInput = ""
            isFocused = true
        }
    }
}

/// Configuration sheet for enabling, changing, or disabling the app password lock.
public struct AppPasswordConfigSheet: View {
    public enum Mode: Identifiable {
        case setup
        case change
        case disable

        public var id: String {
            switch self {
            case .setup: return "setup"
            case .change: return "change"
            case .disable: return "disable"
            }
        }
    }

    @EnvironmentObject private var state: AppState
    @Environment(\.dismiss) private var dismiss

    public let mode: Mode

    @State private var oldPassword: String = ""
    @State private var newPassword: String = ""
    @State private var confirmPassword: String = ""
    @State private var hintText: String = ""
    @State private var errorMessage: String?

    public init(mode: Mode) {
        self.mode = mode
    }

    public var body: some View {
        let zh = Strings.isZh(state.languagePref)

        NavigationStack {
            Form {
                if mode == .change || mode == .disable {
                    Section(header: Text(zh ? "验证原密码" : "Current Passcode")) {
                        SecureField(zh ? "输入当前应用密码" : "Enter current passcode", text: $oldPassword)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }
                }

                if mode == .setup || mode == .change {
                    Section(
                        header: Text(zh ? "设置新密码" : "New Passcode"),
                        footer: Text(zh ? "密码仅以加盐哈希形式保存，不会存储明文。" : "Passcodes are stored as salted SHA-256 hashes, never plaintext.")
                    ) {
                        SecureField(zh ? "输入新密码" : "Enter new passcode", text: $newPassword)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        SecureField(zh ? "再次输入确认密码" : "Confirm new passcode", text: $confirmPassword)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    }

                    Section(header: Text(zh ? "密码提示词（可选）" : "Passcode Hint (Optional)")) {
                        TextField(zh ? "例如：常用生日 / 暗号（切勿填写密码本身）" : "Optional hint to remind you", text: $hintText)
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
            .navigationTitle(titleText(zh: zh))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(zh ? "取消" : "Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(actionButtonText(zh: zh), role: mode == .disable ? .destructive : nil) {
                        submit(zh: zh)
                    }
                    .fontWeight(.semibold)
                }
            }
            .onAppear {
                if mode == .change {
                    hintText = state.appLockHint
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private func titleText(zh: Bool) -> String {
        switch mode {
        case .setup: return zh ? "设置应用密码" : "Set App Passcode"
        case .change: return zh ? "修改密码与提示词" : "Change Passcode"
        case .disable: return zh ? "关闭应用密码" : "Disable App Passcode"
        }
    }

    private func actionButtonText(zh: Bool) -> String {
        switch mode {
        case .setup: return zh ? "开启" : "Enable"
        case .change: return zh ? "保存" : "Save"
        case .disable: return zh ? "确认关闭" : "Disable"
        }
    }

    private func submit(zh: Bool) {
        errorMessage = nil
        switch mode {
        case .setup:
            guard !newPassword.isEmpty else {
                errorMessage = zh ? "请输入新密码" : "Please enter a passcode"
                return
            }
            guard newPassword == confirmPassword else {
                errorMessage = zh ? "两次输入的密码不一致" : "Passcodes do not match"
                return
            }
            if state.enableAppLock(password: newPassword, hint: hintText) {
                state.showToast(zh ? "应用密码已开启" : "App passcode enabled")
                dismiss()
            } else {
                errorMessage = zh ? "设置密码失败，请重试" : "Failed to set passcode"
            }

        case .change:
            guard !oldPassword.isEmpty else {
                errorMessage = zh ? "请输入原密码" : "Enter current passcode"
                return
            }
            guard !newPassword.isEmpty else {
                errorMessage = zh ? "请输入新密码" : "Enter new passcode"
                return
            }
            guard newPassword == confirmPassword else {
                errorMessage = zh ? "两次输入的新密码不一致" : "New passcodes do not match"
                return
            }
            if state.changeAppLock(oldPassword: oldPassword, newPassword: newPassword, hint: hintText) {
                state.showToast(zh ? "应用密码与提示词已更新" : "Passcode and hint updated")
                dismiss()
            } else {
                errorMessage = zh ? "原密码错误" : "Incorrect current passcode"
            }

        case .disable:
            if state.disableAppLock(oldPassword: oldPassword) {
                state.showToast(zh ? "已关闭应用密码" : "App passcode disabled")
                dismiss()
            } else {
                errorMessage = zh ? "原密码错误，无法关闭" : "Incorrect passcode"
            }
        }
    }
}
