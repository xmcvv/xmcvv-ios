import Foundation
import zlib

/// 信令上的 offer / answer 编码，严格对齐 Go 端 `internal/session/session.go` 的
/// `Encode` / `Decode`：
///
///     Encode(sdp) = base64url_nopad( gzip(level 9, sdp) )
///     Decode(blob) = gunzip( base64url_nopad_decode(blob) )
///
/// 服务器与对端只认这个 blob：直接把原始 SDP 放进 /v1/dial 的 `offer` 字段，
/// 对端 `Decode` 会失败（"bad offer"）并一直不回 answer。
///
/// 注意：必须用 `deflateInit2_` / `inflateInit2_` 的 windowBits 15+16（= 带 gzip
/// 容器的 deflate），不能用 `NSData.compressed(using: .zlib)`——那是 zlib 格式
/// （0x78 头），和 gzip 容器不兼容，Go 的 gzip.NewReader 读不了。
enum SDPCodec {
    // MARK: - 对外

    /// 原始 SDP → 单行 blob（gzip + base64url 无填充）。压缩失败返回 nil，
    /// 绝不退化成未压缩的原始 SDP——那会让对端 Decode 失败。
    static func encode(_ sdp: String) -> String? {
        let plain = Data(sdp.utf8)
        guard plain.isEmpty == false, let payload = gzip(plain) else { return nil }
        return base64URL(payload)
    }

    /// 单行 blob → 原始 SDP；不是合法 blob 时返回 nil。
    static func decode(_ blob: String) -> String? {
        let cleaned = stripWhitespace(blob)
        guard cleaned.isEmpty == false else { return nil }
        guard let raw = base64URLDecode(cleaned) else { return nil }
        guard let plain = gunzip(raw) else { return nil }
        return String(data: plain, encoding: .utf8)
    }

    // MARK: - base64url

    static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    static func base64URLDecode(_ text: String) -> Data? {
        var normalized = text
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let extra = normalized.count % 4
        if extra > 0 {
            normalized += String(repeating: "=", count: 4 - extra)
        }
        return Data(base64Encoded: normalized, options: [.ignoreUnknownCharacters])
    }

    /// 去掉所有空白（含换行）以及粘贴时可能带上的 BEGIN/END 分隔线。
    static func stripWhitespace(_ blob: String) -> String {
        var text = String(blob.filter { !$0.isWhitespace })
        if text.contains("BEGINP2PCMD") || text.contains("ENDP2PCMD") {
            text = text
                .replacingOccurrences(of: "---BEGINP2PCMD---", with: "")
                .replacingOccurrences(of: "---ENDP2PCMD---", with: "")
                .replacingOccurrences(of: "BEGINP2PCMD", with: "")
                .replacingOccurrences(of: "ENDP2PCMD", with: "")
        }
        return text
    }

    // MARK: - gzip（zlib 的 C 接口，windowBits = 15 + 16）

    private static let gzipWindowBits: Int32 = 15 + 16   // 16 = 追加 gzip 头
    private static let inflateWindowBits: Int32 = 15 + 32 // 32 = 自动识别 gzip/zlib
    private static let level: Int32 = 9                   // gzip.BestCompression
    private static let method: Int32 = 8                  // Z_DEFLATED
    private static let memLevel: Int32 = 8
    private static let strategy: Int32 = 0                // Z_DEFAULT_STRATEGY
    private static let chunk = 8192
    private static let zOk: Int32 = 0
    private static let zStreamEnd: Int32 = 1
    private static let zBufError: Int32 = -5
    private static let flushNone: Int32 = 0   // Z_NO_FLUSH
    private static let flushFinish: Int32 = 4 // Z_FINISH（注意不是 Z_PARTIAL_FLUSH=1）

    /// zlib 只校验版本号首字符（"1"），这里给一个正常的版本串即可。
    private static let versionString = "1.2.11"

    private static func gzip(_ input: Data) -> Data? {
        var stream = z_stream()
        let started = deflateInit2_(
            &stream, level, method, gzipWindowBits, memLevel, strategy,
            versionString, Int32(MemoryLayout<z_stream>.size)
        )
        guard started == zOk else { return nil }
        defer { deflateEnd(&stream) }

        var output = Data()
        var buffer = [UInt8](repeating: 0, count: chunk)
        var status: Int32 = zOk

        let finish: Int32 = input.withUnsafeBytes { (raw: UnsafeRawBufferPointer) -> Int32 in
            if let base = raw.bindMemory(to: UInt8.self).baseAddress {
                stream.next_in = UnsafeMutablePointer(mutating: base)
            }
            stream.avail_in = uInt(raw.count)
            while true {
                var produced = 0
                buffer.withUnsafeMutableBufferPointer { out in
                    stream.next_out = out.baseAddress
                    stream.avail_out = uInt(chunk)
                    status = deflate(&stream, flushFinish)
                    produced = chunk - Int(stream.avail_out)
                }
                if produced > 0 {
                    output.append(contentsOf: buffer[0..<produced])
                }
                if status == zStreamEnd { return zStreamEnd }
                if status != zOk { return status }
                if produced == 0 { return zBufError }
            }
        }

        guard finish == zStreamEnd else { return nil }
        return output
    }

    private static func gunzip(_ input: Data) -> Data? {
        var stream = z_stream()
        let started = inflateInit2_(
            &stream, inflateWindowBits, versionString,
            Int32(MemoryLayout<z_stream>.size)
        )
        guard started == zOk else { return nil }
        defer { inflateEnd(&stream) }

        var output = Data()
        var buffer = [UInt8](repeating: 0, count: chunk)
        var status: Int32 = zOk

        let finish: Int32 = input.withUnsafeBytes { (raw: UnsafeRawBufferPointer) -> Int32 in
            if let base = raw.bindMemory(to: UInt8.self).baseAddress {
                stream.next_in = UnsafeMutablePointer(mutating: base)
            }
            stream.avail_in = uInt(raw.count)
            while true {
                var produced = 0
                buffer.withUnsafeMutableBufferPointer { out in
                    stream.next_out = out.baseAddress
                    stream.avail_out = uInt(chunk)
                    status = inflate(&stream, flushNone)
                    produced = chunk - Int(stream.avail_out)
                }
                if produced > 0 {
                    output.append(contentsOf: buffer[0..<produced])
                }
                if status == zStreamEnd { return zStreamEnd }
                if status == zOk {
                    if produced == 0 && stream.avail_in == 0 { return zBufError }
                    continue
                }
                return status
            }
        }

        guard finish == zStreamEnd else { return nil }
        return output
    }
}
