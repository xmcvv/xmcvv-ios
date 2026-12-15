import SwiftUI

/// 登录页：深色卡片式，填写服务器 / Token / 可选访问密码。
struct LoginView: View {
    @ObservedObject var model: AppModel
    @State private var server = ""
    @State private var token = ""
    @State private var password = ""
    @State private var revealToken = false
    @FocusState private var focused: Field?

    enum Field: Hashable {
        case server
        case token
        case password
    }

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()

            ScrollView {
                VStack(spacing: 18) {
                    header
                    formCard
                    submitButton
                    footer
                }
                .padding(.horizontal, 20)
                .padding(.top, 54)
                .padding(.bottom, 40)
            }
            .scrollDismissesKeyboard(.interactively)
        }
        .onAppear {
            if server.isEmpty { server = model.server }
            if token.isEmpty { token = model.token }
        }
    }

    private var header: some View {
        VStack(spacing: 14) {
            BrandMark(size: 76)
            VStack(spacing: 5) {
                Text("xmcvv")
                    .font(.system(size: 30, weight: .bold, design: .rounded))
                    .foregroundColor(Theme.textPrimary)
                Text("设备状态 · 远程连接入口")
                    .font(.system(size: 12.5))
                    .foregroundColor(Theme.textSecondary)
            }
        }
        .padding(.bottom, 6)
    }

    private var formCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            fieldLabel("服务器地址", systemImage: "server.rack")
            TextField("http://192.3.86.37:18090", text: $server)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled(true)
                .submitLabel(.next)
                .focused($focused, equals: .server)
                .onSubmit { focused = .token }
                .fieldBox()

            fieldLabel("Token", systemImage: "key.fill")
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
                .submitLabel(.next)
                .focused($focused, equals: .token)
                .onSubmit { focused = .password }

                Button {
                    revealToken.toggle()
                } label: {
                    Image(systemName: revealToken ? "eye.slash.fill" : "eye.fill")
                        .font(.system(size: 13))
                        .foregroundColor(Theme.textTertiary)
                }
                .buttonStyle(.plain)
            }
            .fieldBox()

            fieldLabel("访问密码（可选）", systemImage: "lock.fill")
            SecureField(model.hasPassword ? "本机已设置访问密码" : "留空则不启用", text: $password)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled(true)
                .submitLabel(.go)
                .focused($focused, equals: .password)
                .onSubmit { submit() }
                .fieldBox()

            Text(model.hasPassword
                 ? "已在本机保存访问密码哈希，进入时需输入；忘记可在设置中清除。"
                 : "填写后即在本机启用访问密码门禁（只保存 SHA256，不上传服务器）。")
                .font(.system(size: 11))
                .foregroundColor(Theme.textTertiary)
                .fixedSize(horizontal: false, vertical: true)

            if let notice = model.notice {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 11))
                    Text(notice)
                        .font(.system(size: 12))
                }
                .foregroundColor(Theme.bad)
            }
        }
        .padding(18)
        .card(radius: 22)
    }

    private var submitButton: some View {
        Button(action: submit) {
            HStack(spacing: 8) {
                Image(systemName: "arrow.right.circle.fill")
                    .font(.system(size: 16, weight: .semibold))
                Text("进入")
                    .font(.system(size: 16, weight: .semibold))
            }
            .foregroundColor(Color(red: 0.03, green: 0.10, blue: 0.14))
            .frame(maxWidth: .infinity)
            .frame(height: 52)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Theme.accent, Theme.accent.opacity(0.72)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
            )
            .shadow(color: Theme.accent.opacity(0.35), radius: 18, y: 6)
        }
        .buttonStyle(.plain)
    }

    private var footer: some View {
        VStack(spacing: 6) {
            Text("连接信息只保存在本机，可在设置中随时修改")
                .font(.system(size: 11))
                .foregroundColor(Theme.textTertiary)
            Text("xmcvv 1.0 · iOS")
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundColor(Theme.textTertiary.opacity(0.7))
        }
        .padding(.top, 8)
    }

    private func fieldLabel(_ text: String, systemImage: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: systemImage)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundColor(Theme.accent.opacity(0.9))
            Text(text)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(Theme.textSecondary)
        }
    }

    private func submit() {
        let accepted = model.enter(server: server, token: token, password: password)
        guard accepted else { return }
        focused = nil
        Task { await model.refresh() }
    }
}

/// 本机访问密码门禁页。
struct GateView: View {
    @ObservedObject var model: AppModel
    @State private var password = ""
    @FocusState private var focused: Bool

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()

            VStack(spacing: 22) {
                Spacer(minLength: 20)

                ZStack {
                    Circle()
                        .fill(Theme.accent.opacity(0.12))
                        .frame(width: 92, height: 92)
                    Image(systemName: "lock.shield.fill")
                        .font(.system(size: 36, weight: .medium))
                        .foregroundColor(Theme.accent)
                }

                VStack(spacing: 6) {
                    Text("xmcvv 已锁定")
                        .font(.system(size: 22, weight: .bold, design: .rounded))
                        .foregroundColor(Theme.textPrimary)
                    Text("输入本机访问密码继续")
                        .font(.system(size: 12.5))
                        .foregroundColor(Theme.textSecondary)
                }

                VStack(spacing: 12) {
                    SecureField("访问密码", text: $password)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled(true)
                        .submitLabel(.go)
                        .focused($focused)
                        .onSubmit { unlock() }
                        .fieldBox()

                    if let error = model.gateError {
                        Text(error)
                            .font(.system(size: 12))
                            .foregroundColor(Theme.bad)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }

                    Button(action: unlock) {
                        Text("解锁")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundColor(Color(red: 0.03, green: 0.10, blue: 0.14))
                            .frame(maxWidth: .infinity)
                            .frame(height: 48)
                            .background(
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(Theme.accent)
                            )
                    }
                    .buttonStyle(.plain)
                }
                .padding(18)
                .card(radius: 22)

                Button("切换服务器 / Token") {
                    model.gateError = nil
                    model.phase = .login
                }
                .font(.system(size: 12.5))
                .foregroundColor(Theme.textTertiary)

                Spacer()
            }
            .padding(.horizontal, 24)
        }
        .onAppear {
            focused = true
        }
    }

    private func unlock() {
        guard !password.isEmpty else {
            model.gateError = "请输入访问密码"
            return
        }
        if model.unlock(password) {
            password = ""
            focused = false
            Task { await model.refresh() }
        }
    }
}

extension View {
    /// 深色输入框外观。
    func fieldBox(monospaced: Bool = true) -> some View {
        self
            .font(.system(size: 14, weight: .medium, design: monospaced ? .monospaced : .default))
            .foregroundColor(Theme.textPrimary)
            .padding(.horizontal, 12)
            .padding(.vertical, 12)
            .background(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.black.opacity(0.35))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .stroke(Theme.stroke, lineWidth: 1)
            )
    }
}
