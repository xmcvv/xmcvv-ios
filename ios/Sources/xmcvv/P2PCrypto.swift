import CryptoKit
import Foundation

/// 协议层的密钥与签名工具。
/// key = SHA256("p2pcmd-v1:" + password)，服务器模式 password 为空字符串。
enum P2PCrypto {
    static let password = ""

    static var key: Data {
        let material = Data(("p2pcmd-v1:" + password).utf8)
        return Data(SHA256.hash(data: material))
    }

    /// HMAC-SHA256，输出小写 hex（协议要求）。
    static func hmacHex(_ text: String) -> String {
        let code = HMAC<SHA256>.authenticationCode(
            for: Data(text.utf8),
            using: SymmetricKey(data: key)
        )
        return code.map { String(format: "%02x", $0) }.joined()
    }

    /// 生成 `chars` 个小写 hex 字符（= chars/2 个随机字节）。
    static func randomHex(_ chars: Int) -> String {
        let byteCount = max(1, chars / 2)
        var bytes = [UInt8](repeating: 0, count: byteCount)
        for index in 0..<byteCount {
            bytes[index] = UInt8.random(in: 0...255)
        }
        return bytes.map { String(format: "%02x", $0) }.joined()
    }

    static func constantTimeEquals(_ left: String, _ right: String) -> Bool {
        let a = Array(left.utf8)
        let b = Array(right.utf8)
        guard a.count == b.count else { return false }
        var diff: UInt8 = 0
        for index in 0..<a.count {
            diff |= a[index] ^ b[index]
        }
        return diff == 0
    }
}
