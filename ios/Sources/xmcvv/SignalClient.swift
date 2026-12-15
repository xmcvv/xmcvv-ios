import Foundation

/// 信令服务器接口错误。文案直接面向用户。
enum SignalError: LocalizedError {
    case badServer
    case unauthorized
    case forbidden
    case http(Int)
    case badPayload
    case transport(String)
    case offline

    var errorDescription: String? {
        switch self {
        case .badServer:
            return "服务器地址格式不正确"
        case .unauthorized:
            return "Token 无效或已失效（401）"
        case .forbidden:
            return "服务器拒绝访问（403）"
        case .http(let code):
            return "服务器返回 HTTP \(code)"
        case .badPayload:
            return "返回内容不是预期的 JSON"
        case .transport(let message):
            return message
        case .offline:
            return "服务器未响应"
        }
    }
}

/// 只依赖 URLSession 的信令客户端：/v1/health 与 /v1/devices。
struct SignalClient {
    let server: String
    let token: String

    /// 规范化地址：补 scheme、去尾部斜杠。
    func baseURL() throws -> URL {
        var text = server.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty { throw SignalError.badServer }
        let lowercased = text.lowercased()
        if !lowercased.hasPrefix("http://") && !lowercased.hasPrefix("https://") {
            text = "http://" + text
        }
        while text.hasSuffix("/") {
            text.removeLast()
        }
        guard let url = URL(string: text), url.host != nil else {
            throw SignalError.badServer
        }
        return url
    }

    private func request(path: String) throws -> URLRequest {
        let base = try baseURL()
        guard let url = URL(string: base.absoluteString + path) else {
            throw SignalError.badServer
        }
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 8
        request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue(AppVersion.userAgent, forHTTPHeaderField: "User-Agent")
        return request
    }

    private static func makeSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 8
        configuration.timeoutIntervalForResource = 12
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.waitsForConnectivity = false
        configuration.allowsCellularAccess = true
        return URLSession(configuration: configuration)
    }

    /// GET /v1/health → 毫秒延迟。任何非 2xx/3xx 视为失败。
    func ping() async throws -> Int {
        let request = try self.request(path: "/v1/health")
        let started = Date()
        do {
            let (_, response) = try await SignalClient.makeSession().data(for: request)
            guard let http = response as? HTTPURLResponse else { throw SignalError.badPayload }
            guard (200..<400).contains(http.statusCode) else {
                if http.statusCode == 401 { throw SignalError.unauthorized }
                throw SignalError.http(http.statusCode)
            }
            return Int(Date().timeIntervalSince(started) * 1000)
        } catch let error as SignalError {
            throw error
        } catch {
            throw SignalError.transport(SignalClient.message(for: error))
        }
    }

    /// GET /v1/devices → 设备列表。字段缺失按可选处理。
    func devices() async throws -> [DeviceInfo] {
        let request = try self.request(path: "/v1/devices")
        do {
            let (data, response) = try await SignalClient.makeSession().data(for: request)
            guard let http = response as? HTTPURLResponse else { throw SignalError.badPayload }
            if http.statusCode == 401 { throw SignalError.unauthorized }
            if http.statusCode == 403 { throw SignalError.forbidden }
            guard (200..<300).contains(http.statusCode) else {
                throw SignalError.http(http.statusCode)
            }
            return try SignalClient.decodeDevices(data)
        } catch let error as SignalError {
            throw error
        } catch {
            throw SignalError.transport(SignalClient.message(for: error))
        }
    }

    /// 看门狗以 "<设备ID>-W" 注册、host_kind=watchdog，只发心跳、不能连接/观看，
    /// 出现在设备列表里只会误导人，解析后直接过滤掉。
    static func isWatchdog(_ device: DeviceInfo) -> Bool {
        if device.hostKind.lowercased() == "watchdog" { return true }
        if device.id.uppercased().hasSuffix("-W") { return true }
        // 老版本被控端可能不带 host_kind，但名字固定是 watchdog，兜底过滤。
        let name = device.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return name == "watchdog" || name.hasSuffix(" watchdog")
    }

    static func decodeDevices(_ data: Data) throws -> [DeviceInfo] {
        let root = try? JSONSerialization.jsonObject(with: data, options: [])
        var parsed: [DeviceInfo] = []
        if let object = root as? [String: Any] {
            if let list = object["devices"] as? [[String: Any]] {
                parsed = list.compactMap(DeviceInfo.parse)
            } else if let list = object["items"] as? [[String: Any]] {
                parsed = list.compactMap(DeviceInfo.parse)
            } else {
                throw SignalError.badPayload
            }
        } else if let list = root as? [[String: Any]] {
            parsed = list.compactMap(DeviceInfo.parse)
        } else {
            throw SignalError.badPayload
        }
        return parsed.filter { !isWatchdog($0) }
    }

    static func message(for error: Error) -> String {
        if let signal = error as? SignalError {
            return signal.errorDescription ?? "请求失败"
        }
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain {
            switch nsError.code {
            case NSURLErrorCannotConnectToHost, NSURLErrorCannotFindHost:
                return "无法连接到服务器"
            case NSURLErrorTimedOut:
                return "连接超时"
            case NSURLErrorNotConnectedToInternet:
                return "手机网络不可用"
            case NSURLErrorNetworkConnectionLost:
                return "网络连接中断"
            case NSURLErrorAppTransportSecurityRequiresSecureConnection:
                return "被系统安全策略拦截（ATS）"
            default:
                return "网络错误（\(nsError.code)）"
            }
        }
        return error.localizedDescription
    }
}
