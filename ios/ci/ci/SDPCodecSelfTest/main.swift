// SDPCodec 的跨实现自测：只在 macOS runner 上用 swiftc 编译运行（不进 App target）。
//
// 覆盖：
//   1. encode → decode 往返一致，且输出是纯 base64url（无 + / =、单行）
//   2. Swift 生成的字节交给系统 gunzip（独立实现）解开后与原始 SDP 完全一致
//   3. decode 能解开 Python/Go 侧生成的 blob（跨语言固定样本）
//   4. decode 容忍折行 / 空白
//   5. 非 blob 输入返回 nil
//
// 另外写出 /tmp/xmcvv_sdp_blob.txt 与 /tmp/xmcvv_sdp_plain.txt，
// 供 CI 再用 python gzip.decompress 交叉验证。
import Foundation

func fail(_ msg: String) -> Never {
    FileHandle.standardError.write(Data(("SELFTEST FAIL: " + msg + "\n").utf8))
    exit(1)
}

func check(_ name: String, _ ok: Bool) {
    if ok {
        print("PASS \(name)")
    } else {
        fail(name)
    }
}

func run(_ tool: String, _ args: [String]) -> (Int32, Data) {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: tool)
    p.arguments = args
    let pipe = Pipe()
    p.standardOutput = pipe
    p.standardError = FileHandle.nullDevice
    do { try p.run() } catch { return (-1, Data()) }
    let data = pipe.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    return (p.terminationStatus, data)
}

let sampleLines = [
    "v=0",
    "o=- 4611731400430051336 2 IN IP4 127.0.0.1",
    "s=-",
    "t=0 0",
    "a=group:BUNDLE 0",
    "a=extmap-allow-mixed",
    "a=msid-semantic: WMS",
    "m=application 9 UDP/DTLS/SCTP webrtc-datachannel",
    "c=IN IP4 0.0.0.0",
    "a=ice-ufrag:KZ1f",
    "a=ice-pwd:8s0Yq0m2T3vT9Yq2v9Xb1c",
    "a=ice-options:trickle",
    "a=fingerprint:sha-256 3B:4D:9A:1C:2F:66:AA:11:22:33:44:55:66:77:88:99:AA:BB:CC:DD:EE:FF:00:11:22:33:44:55:66:77:88:99",
    "a=setup:active",
    "a=mid:0",
    "a=sctp-port:5000",
    "a=max-message-size:262144",
]
let sample = sampleLines.joined(separator: "\r\n") + "\r\n"

// Python 侧（gzip.compress(level=9) + base64url 去填充）生成的固定样本。
let pythonBlob = "H4sIAAAAAAAC_32QTW7CMBCF95FyB1_AxXacQEbKAghIqBQhEdTSnXEMWI0TE5sf9fQladlWsxl980bvzVwzEgZNhhFPKB1GlBPCI0JiGkUJYmixQos1R5QNX8ijaBi4DIeBzwh67Ins2DYXC5PtKl_Ofom6eyMsFlXV3LDRd1V21DhdYqeMqL2WgN7fNmFgMmFtpaXwuqlRirb5epAXy81gMy3W6Kb2rZe4FF7Ik6hrVYWBzP7ykD5N76elwpdDK47w-kkPT2JvJYwc2Z2JYUV0LdLdmV3Tjz2VT0VjO1sHvtXyq1IdPuj6qFrb6tqDOwnM4gRFE-A5pGOgU2BzSBIYP3oKjEEUAecQxx0cDmE0gjTtppMJTKeQ5zCbwXwOhPyj72yd8o8fCun1tY9hdAn9aU56i23TeogJ6YkRd2yUc-KosNPfCljCKOdh8AOMgyF-xwEAAA"

guard let blob = SDPCodec.encode(sample), blob.isEmpty == false else {
    fail("encode 返回空（gzip 失败）")
}
check("blob 非空", blob.isEmpty == false)
check("blob 单行无空白", blob.rangeOfCharacter(from: .whitespacesAndNewlines) == nil)
check("blob 是 base64url", !blob.contains("+") && !blob.contains("/") && !blob.contains("="))
check("encode→decode 往返", SDPCodec.decode(blob) == sample)

// 独立实现（系统 gunzip）解开 Swift 生成的字节
let dir = "/tmp"
let gzPath = dir + "/xmcvv_sdp.swift.gz"
let blobPath = dir + "/xmcvv_sdp_blob.txt"
let plainPath = dir + "/xmcvv_sdp_plain.txt"
guard let raw = SDPCodec.base64URLDecode(blob) else { fail("blob 无法 base64url 解码") }
try? raw.write(to: URL(fileURLWithPath: gzPath))
let (gzStatus, gzOut) = run("/usr/bin/gunzip", ["-c", gzPath])
check("gunzip 退出码 0", gzStatus == 0)
check("gunzip 内容一致", gzOut == Data(sample.utf8))

// 跨语言：解开 Python 生成的 blob
check("decode python blob", SDPCodec.decode(pythonBlob) == sample)
// 折行容忍
let wrapped = "--- BEGIN P2PCMD ---\n" + stride(from: 0, to: blob.count, by: 60).map {
    let start = blob.index(blob.startIndex, offsetBy: $0)
    let end = blob.index(start, offsetBy: min(60, blob.count - $0))
    return String(blob[start..<end])
}.joined(separator: "\r\n") + "\n--- END P2PCMD ---\n"
check("decode 折行 blob", SDPCodec.decode(wrapped) == sample)
// 非 blob
check("decode 拒绝原始 SDP", SDPCodec.decode(sample) == nil)
check("decode 拒绝乱码", SDPCodec.decode("!!!!not-a-blob!!!!") == nil)

// 留给 CI 的 python 交叉验证
try? Data((blob + "\n").utf8).write(to: URL(fileURLWithPath: blobPath))
try? Data(sample.utf8).write(to: URL(fileURLWithPath: plainPath))

print("BLOB_LEN \(blob.count)  SDP_LEN \(sample.count)")
print("SELFTEST OK")
