import CryptoKit
import Foundation
import SwiftUI

/// 全局状态：登录 / 本机访问密码 / 设备列表 / 连通状态。
@MainActor
final class AppModel: ObservableObject {
    enum Phase: Equatable {
        case login
        case locked
        case ready
    }

    enum Conn: Equatable {
        case idle
        case checking
        case online(Int)
        case offline(String)

        var isOnline: Bool {
            if case .online = self { return true }
            return false
        }

        var text: String {
            switch self {
            case .idle: return "未连接"
            case .checking: return "连接中…"
            case .online(let ms): return "已连接 · \(ms) ms"
            case .offline: return "连接失败"
            }
        }
    }

    static let defaultServer = "http://192.3.86.37:18090"
    static let defaultToken = "2611c50ace453c1c1ee54a18b5b53cc432350b4b57ca0256440dc5e218f4c53a"

    @Published var phase: Phase = .login
    @Published var server: String = AppModel.defaultServer
    @Published var token: String = AppModel.defaultToken
    @Published var hasPassword: Bool = false
    @Published var devices: [DeviceInfo] = []
    @Published var conn: Conn = .idle
    @Published var isLoading: Bool = false
    @Published var lastUpdate: Date? = nil
    @Published var notice: String? = nil
    @Published var gateError: String? = nil
    @Published var showSettings: Bool = false

    private let defaults = UserDefaults.standard

    private enum Key {
        static let server = "xmcvv.server"
        static let token = "xmcvv.token"
        static let passHash = "xmcvv.pass.sha256"
    }

    init() {
        let savedServer = defaults.string(forKey: Key.server) ?? ""
        let savedToken = defaults.string(forKey: Key.token) ?? ""
        let savedHash = defaults.string(forKey: Key.passHash) ?? ""

        server = savedServer.isEmpty ? AppModel.defaultServer : savedServer
        token = savedToken.isEmpty ? AppModel.defaultToken : savedToken
        hasPassword = !savedHash.isEmpty

        if savedServer.isEmpty && savedToken.isEmpty {
            phase = .login
        } else {
            phase = savedHash.isEmpty ? .ready : .locked
        }
    }

    var serverHostText: String {
        if let url = try? SignalClient(server: server, token: token).baseURL() {
            return url.absoluteString
        }
        return server
    }

    var onlineCount: Int {
        devices.filter { $0.online }.count
    }

    // MARK: - 登录 / 门禁

    /// 登录页提交：校验输入、写盘、按访问密码设置切换 phase。
    func enter(server rawServer: String, token rawToken: String, password: String) -> Bool {
        let cleanServer = rawServer.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanToken = rawToken.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !cleanServer.isEmpty else {
            notice = "请填写服务器地址"
            return false
        }
        guard !cleanToken.isEmpty else {
            notice = "请填写 Token"
            return false
        }
        do {
            _ = try SignalClient(server: cleanServer, token: cleanToken).baseURL()
        } catch {
            notice = "服务器地址格式不正确"
            return false
        }

        server = cleanServer
        token = cleanToken
        persist()

        if hasPassword {
            if !password.isEmpty && !verify(password) {
                notice = "访问密码不正确"
                return false
            }
            notice = nil
            phase = password.isEmpty ? .locked : .ready
        } else {
            if !password.isEmpty {
                setPassword(password)
            }
            notice = nil
            phase = .ready
        }
        gateError = nil
        return true
    }

    func unlock(_ password: String) -> Bool {
        guard verify(password) else {
            gateError = "访问密码不正确"
            return false
        }
        gateError = nil
        phase = .ready
        return true
    }

    func setPassword(_ password: String) {
        let hash = AppModel.sha256(password)
        defaults.set(hash, forKey: Key.passHash)
        hasPassword = true
    }

    func clearPassword() {
        defaults.removeObject(forKey: Key.passHash)
        hasPassword = false
    }

    func verify(_ password: String) -> Bool {
        guard hasPassword, let stored = defaults.string(forKey: Key.passHash) else { return false }
        return AppModel.sha256(password) == stored
    }

    static func sha256(_ text: String) -> String {
        let digest = SHA256.hash(data: Data(text.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    // MARK: - 设置

    /// 设置页保存。返回 nil 表示成功，否则返回给用户看的错误文案。
    func updateSettings(
        server rawServer: String,
        token rawToken: String,
        newPassword: String,
        removeGate: Bool
    ) async -> String? {
        let cleanServer = rawServer.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanToken = rawToken.trimmingCharacters(in: .whitespacesAndNewlines)

        if cleanServer.isEmpty { return "服务器地址不能为空" }
        if cleanToken.isEmpty { return "Token 不能为空" }
        do {
            _ = try SignalClient(server: cleanServer, token: cleanToken).baseURL()
        } catch {
            return "服务器地址格式不正确"
        }

        server = cleanServer
        token = cleanToken
        persist()

        if removeGate {
            clearPassword()
        } else if !newPassword.isEmpty {
            setPassword(newPassword)
        }

        await refresh()
        return nil
    }

    func logout() {
        token = ""
        devices = []
        conn = .idle
        lastUpdate = nil
        notice = nil
        gateError = nil
        defaults.set("", forKey: Key.token)
        showSettings = false
        phase = .login
    }

    private func persist() {
        defaults.set(server, forKey: Key.server)
        defaults.set(token, forKey: Key.token)
    }

    // MARK: - 刷新

    func refresh() async {
        guard phase == .ready else { return }
        guard !isLoading else { return }

        let currentServer = server
        let currentToken = token
        isLoading = true
        conn = .checking
        defer { isLoading = false }

        let client = SignalClient(server: currentServer, token: currentToken)
        do {
            let latency = try await client.ping()
            conn = .online(latency)
            var list = try await client.devices()
            list.sort { left, right in
                if left.online != right.online { return left.online && !right.online }
                return left.displayName.localizedCompare(right.displayName) == .orderedAscending
            }
            devices = list
            lastUpdate = Date()
            notice = nil
        } catch {
            conn = .offline(SignalClient.message(for: error))
        }
    }
}
