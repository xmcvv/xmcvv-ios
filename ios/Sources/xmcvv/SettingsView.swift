import SwiftUI

/// 设置：服务器 / Token / 访问密码 / 退出登录。
struct SettingsView: View {
    @ObservedObject var model: AppModel
    @Environment(\.dismiss) private var dismiss

    @State private var server = ""
    @State private var token = ""
    @State private var password = ""
    @State private var removeGate = false
    @State private var revealToken = false
    @State private var saving = false
    @State private var errorText: String?
    @State private var confirmLogout = false

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.background.ignoresSafeArea()

                ScrollView {
                    VStack(spacing: 16) {
                        connectionSection
                        gateSection
                        if let errorText = errorText {
                            Text(errorText)
                                .font(.system(size: 12))
                                .foregroundColor(Theme.bad)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, 4)
                        }
                        accountSection
                        aboutSection
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 10)
                    .padding(.bottom, 30)
                }
                .scrollDismissesKeyboard(.interactively)
            }
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarColorScheme(.dark, for: .navigationBar)
            .toolbarBackground(Theme.bgTop, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                        .foregroundColor(Theme.accent)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(saving ? "保存中…" : "保存") { save() }
                        .foregroundColor(Theme.accent)
                        .disabled(saving)
                }
            }
        }
        .onAppear {
            server = model.server
            token = model.token
        }
        .alert("退出登录？", isPresented: $confirmLogout) {
            Button("取消", role: .cancel) {}
            Button("退出", role: .destructive) {
                model.logout()
                dismiss()
            }
        } message: {
            Text("会清除本机保存的 Token，服务器地址保留。")
        }
    }

    // MARK: - 分区

    private var connectionSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionHeader("服务器连接", systemImage: "server.rack")

            VStack(alignment: .leading, spacing: 6) {
                Text("服务器地址")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundColor(Theme.textTertiary)
                TextField("http://host:port", text: $server)
                    .keyboardType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled(true)
                    .fieldBox()
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("Token")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundColor(Theme.textTertiary)
                HStack(spacing: 8) {
                    Group {
                        if revealToken {
                            TextField("Bearer Token", text: $token)
                        } else {
                            SecureField("Bearer Token", text: $token)
                        }
                    }
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled(true)
                    .fieldBox()

                    Button {
                        revealToken.toggle()
                    } label: {
                        Image(systemName: revealToken ? "eye.slash.fill" : "eye.fill")
                            .font(.system(size: 14))
                            .foregroundColor(Theme.textTertiary)
                            .frame(width: 32, height: 44)
                    }
                    .buttonStyle(.plain)
                }
            }

            Text("修改后保存会立刻用新地址重新拉取设备列表。")
                .font(.system(size: 11))
                .foregroundColor(Theme.textTertiary)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(radius: 20)
    }

    private var gateSection: some View {
        VStack(alignment: .leading, spacing: 14) {
            sectionHeader("本机访问密码", systemImage: "lock.fill")

            if model.hasPassword {
                Text("已启用访问密码（仅保存 SHA256 哈希）。留空下面输入框表示不修改。")
                    .font(.system(size: 11.5))
                    .foregroundColor(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)

                Toggle(isOn: $removeGate) {
                    Text("清除访问密码")
                        .font(.system(size: 13))
                        .foregroundColor(Theme.textPrimary)
                }
                .tint(Theme.accent)
            } else {
                Text("未启用。设置后每次启动 App 需要先输入本机访问密码。")
                    .font(.system(size: 11.5))
                    .foregroundColor(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            if !removeGate {
                SecureField("新访问密码（可选）", text: $password)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled(true)
                    .fieldBox()
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(radius: 20)
    }

    private var accountSection: some View {
        VStack(spacing: 0) {
            Button {
                confirmLogout = true
            } label: {
                HStack(spacing: 9) {
                    Image(systemName: "rectangle.portrait.and.arrow.right")
                        .font(.system(size: 14, weight: .semibold))
                    Text("退出登录")
                        .font(.system(size: 14, weight: .semibold))
                    Spacer()
                }
                .foregroundColor(Theme.bad)
                .padding(.horizontal, 16)
                .padding(.vertical, 15)
            }
            .buttonStyle(.plain)
        }
        .card(radius: 18)
    }

    private var aboutSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            sectionHeader("关于", systemImage: "info.circle")
            Text(AppVersion.text + " · iOS 16+ · iPhone")
                .font(.system(size: 12, design: .monospaced))
                .foregroundColor(Theme.textSecondary)
            Text("连接信息仅保存在本机 UserDefaults；未签名版本通过侧载安装。")
                .font(.system(size: 11))
                .foregroundColor(Theme.textTertiary)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(radius: 18)
    }

    private func sectionHeader(_ text: String, systemImage: String) -> some View {
        HStack(spacing: 7) {
            Image(systemName: systemImage)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(Theme.accent.opacity(0.9))
            Text(text)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(Theme.textSecondary)
        }
    }

    private func save() {
        guard !saving else { return }
        errorText = nil
        saving = true

        Task {
            let failure = await model.updateSettings(
                server: server,
                token: token,
                newPassword: password,
                removeGate: removeGate
            )
            saving = false
            if let failure = failure {
                errorText = failure
            } else {
                password = ""
                removeGate = false
                dismiss()
            }
        }
    }
}
