import Foundation

/// 一台被控主机。字段按「可缺失」解析：信令服务器 /v1/devices 只保证给出 id。
struct DeviceInfo: Identifiable, Hashable {
    var id: String
    var name: String = ""
    var os: String = ""
    var arch: String = ""
    var version: String = ""
    var hostKind: String = ""
    var build: String = ""
    var screen: String = ""
    var session: String = ""
    var uptimeRaw: String = ""
    var lastSeenRaw: String = ""
    var bodyPID: Int? = nil
    var elevated: Bool? = nil
    var failCount: Int? = nil
    var lastOKRaw: String = ""
    var online: Bool = true

    var displayName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? "未命名设备" : trimmed
    }

    var osLabel: String {
        var parts: [String] = []
        if !os.isEmpty { parts.append(os) }
        if !arch.isEmpty { parts.append(arch) }
        return parts.isEmpty ? "系统未知" : parts.joined(separator: " · ")
    }

    var versionLabel: String {
        version.isEmpty ? "版本未知" : "v" + version
    }

    var hostKindLabel: String { hostKind.isEmpty ? "—" : hostKind }
    var buildLabel: String { build.isEmpty ? "—" : build }
    var screenLabel: String { screen.isEmpty ? "—" : screen }
    var sessionLabel: String { session.isEmpty ? "—" : session }
    var pidLabel: String { bodyPID.map { String($0) } ?? "—" }
    var uptimeLabel: String { uptimeRaw.isEmpty ? "—" : uptimeRaw }
    var failCountLabel: String { failCount.map { String($0) } ?? "—" }
    var elevatedLabel: String {
        guard let e = elevated else { return "—" }
        return e ? "已提权" : "普通权限"
    }
    var lastSeenLabel: String { lastSeenRaw.isEmpty ? "—" : lastSeenRaw }
    var lastOKLabel: String { lastOKRaw.isEmpty ? "—" : lastOKRaw }

    static func parse(_ json: [String: Any]) -> DeviceInfo? {
        let rawID = JSONValue.text(json["id"])
            ?? JSONValue.text(json["device_id"])
            ?? JSONValue.text(json["name"])
        guard let id = rawID, !id.isEmpty else { return nil }

        var device = DeviceInfo(id: id)
        device.name = JSONValue.text(json["name"]) ?? ""
        device.os = JSONValue.text(json["os"]) ?? ""
        device.arch = JSONValue.text(json["arch"]) ?? ""
        device.version = JSONValue.text(json["version"]) ?? ""
        device.hostKind = JSONValue.text(json["host_kind"]) ?? ""
        device.build = JSONValue.text(json["build"]) ?? ""
        device.screen = JSONValue.text(json["screen"]) ?? ""
        device.session = JSONValue.text(json["session"]) ?? ""
        device.uptimeRaw = JSONValue.timeText(json["uptime"])
        device.lastSeenRaw = JSONValue.timeText(json["last_seen"])
        device.lastOKRaw = JSONValue.timeText(json["last_ok"])
        device.bodyPID = JSONValue.integer(json["body_pid"])
        device.elevated = JSONValue.flag(json["elevated"])
        device.failCount = JSONValue.integer(json["fail_count"])
        // /v1/devices 只返回在线主机，字段缺失时按「在线」理解。
        device.online = JSONValue.flag(json["online"]) ?? true
        return device
    }
}

/// JSON 值宽松解析：服务器字段类型可能随版本变化（数字 / 字符串 / 布尔都接受）。
enum JSONValue {
    static func text(_ value: Any?) -> String? {
        guard let value = value else { return nil }
        if let string = value as? String {
            let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
        if let number = value as? NSNumber {
            return number.stringValue
        }
        return nil
    }

    static func number(_ value: Any?) -> Double? {
        guard let value = value else { return nil }
        if let double = value as? Double { return double }
        if let int = value as? Int { return Double(int) }
        if let number = value as? NSNumber { return number.doubleValue }
        if let string = value as? String {
            let trimmed = string.trimmingCharacters(in: .whitespaces)
            return Double(trimmed)
        }
        return nil
    }

    static func integer(_ value: Any?) -> Int? {
        guard let value = value else { return nil }
        if let int = value as? Int { return int }
        if let double = value as? Double { return Int(double) }
        if let number = value as? NSNumber { return number.intValue }
        if let string = value as? String {
            let trimmed = string.trimmingCharacters(in: .whitespaces)
            return Int(trimmed)
        }
        return nil
    }

    static func flag(_ value: Any?) -> Bool? {
        guard let value = value else { return nil }
        if let bool = value as? Bool { return bool }
        if let number = value as? NSNumber { return number.boolValue }
        if let string = value as? String {
            switch string.trimmingCharacters(in: .whitespaces).lowercased() {
            case "true", "1", "yes", "on", "online": return true
            case "false", "0", "no", "off", "offline": return false
            default: return nil
            }
        }
        return nil
    }

    /// 时间字段可能是 RFC3339 字符串、Unix 秒或毫秒；统一输出成本地时间文本。
    static func timeText(_ value: Any?) -> String {
        guard let value = value else { return "" }
        if let string = value as? String {
            let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.isEmpty { return "" }
            return epoch(trimmed).map { Format.stamp($0) } ?? trimmed
        }
        if let raw = number(value), raw > 0 {
            return Format.stamp(raw)
        }
        return ""
    }

    static func epoch(_ string: String) -> Double? {
        if let seconds = Double(string) { return seconds }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: string) {
            return date.timeIntervalSince1970
        }
        formatter.formatOptions = [.withInternetDateTime]
        if let date = formatter.date(from: string) {
            return date.timeIntervalSince1970
        }
        return nil
    }
}

/// 时间 / 时长格式化。
enum Format {
    static func stamp(_ epoch: Double) -> String {
        let normalized = epoch > 100_000_000_000 ? epoch / 1000 : epoch
        guard normalized > 0 else { return "—" }
        let date = Date(timeIntervalSince1970: normalized)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "MM-dd HH:mm"
        return formatter.string(from: date)
    }

    static func clock(_ date: Date?) -> String {
        guard let date = date else { return "尚未刷新" }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateFormat = "HH:mm:ss"
        return formatter.string(from: date)
    }

    static func duration(seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded()))
        let days = total / 86400
        let hours = (total % 86400) / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        if days > 0 { return "\(days) 天 \(hours) 小时" }
        if hours > 0 { return "\(hours) 小时 \(minutes) 分" }
        if minutes > 0 { return "\(minutes) 分 \(secs) 秒" }
        return "\(secs) 秒"
    }
}

/// App 版本信息（设置页、失败卡片、User-Agent 共用），
/// 避免像 1.3 那样把 "xmcvv 1.0" 硬编码在关于页里导致装错版本也看不出来。
enum AppVersion {
    static var short: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String) ?? "—"
    }

    static var build: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String) ?? "—"
    }

    static var text: String { "xmcvv \(short) (\(build))" }

    static var userAgent: String { "xmcvv-ios/\(short)" }
}
