import Combine
import Foundation
import UIKit
import WebRTC

/// 会话阶段（只用于展示）。
enum ScreenPhase: Equatable {
    case idle
    case connecting
    case connected
    case stopped

    var text: String {
        switch self {
        case .idle: return "准备中"
        case .connecting: return "连接中…"
        case .connected: return "已连接"
        case .stopped: return "已断开"
        }
    }
}

/// 只看画面、不发输入的会话：WebRTC data channel + capture 瓦片帧。
/// 所有 WebRTC / 帧请求逻辑跑在内部串行队列上，UI 状态统一在主线程发布。
final class ScreenEngine: NSObject, ObservableObject {
    // MARK: - 对外状态

    @Published var phase: ScreenPhase = .idle
    @Published var image: UIImage?
    @Published var fps: Double = 0
    @Published var resolution: String = "—"
    @Published var statusDetail: String = "正在建立通道…"
    @Published var failure: String?
    @Published var frameAge: String = "—"

    // MARK: - 常量

    private static let typeHeader: UInt8 = 0
    private static let typeChunk: UInt8 = 1
    private static let typeTrailer: UInt8 = 2
    private static let typeChunkErr: UInt8 = 3
    private static let typeControl: UInt8 = 4

    private static let frameTimeout: TimeInterval = 7
    private static let connectTimeout: TimeInterval = 60
    private static let frameInterval: TimeInterval = 0.15

    // MARK: - 依赖

    private let device: DeviceInfo
    private let server: String
    private let token: String
    private let sessionID: String

    private let queue = DispatchQueue(label: "com.xmcvv.screen.engine")
    private let renderer = TileRenderer()

    private var factory: RTCPeerConnectionFactory?
    private var peer: RTCPeerConnection?
    /// offer 之前先建的 setup 通道：SDP 里必须有 m=application 段对端（pion）才接受。
    private var setupChannel: RTCDataChannel?

    private static let setupLabel = "p2pcmd/v1/setup/0"
    private static let heartbeatPrefix = "p2pcmd/v1/hb/"


    private struct Pending {
        var label: String
        var nonce: String
        var channel: RTCDataChannel
        var header: Data
        var full: Bool
        var isDrop: Bool
        var began: Date
        var chunks: [Data] = []
        var sent: Bool = false
    }

    private var pending: Pending?
    private var started = false
    private var running = false
    private var stopped = false
    private var needFull = true
    private var frameStamps: [Date] = []

    // MARK: - 生命周期

    init(device: DeviceInfo, server: String, token: String) {
        self.device = device
        self.server = server
        self.token = token
        self.sessionID = device.id
        super.init()
    }

    func start() {
        queue.async { self.prepare() }
    }

    func restart() {
        queue.async {
            self.stopped = false
            self.running = false
            self.started = false
            self.needFull = true
            self.frameStamps = []
            self.pending = nil
            self.renderer.reset()
            self.teardownPeer()
            self.publish {
                self.image = nil
                self.failure = nil
                self.fps = 0
                self.resolution = "—"
                self.frameAge = "—"
                self.phase = .idle
                self.statusDetail = "正在重新连接…"
            }
            self.queue.asyncAfter(deadline: .now() + 0.15) { self.prepare() }
        }
    }

    /// 释放会话：先发一个 drop 请求让被控端回收缓存，再关闭 PeerConnection。
    func shutdown() {
        queue.async {
            guard !self.stopped else { return }
            self.stopped = true
            self.running = false
            if let request = self.pending {
                request.channel.close()
                self.pending = nil
            }
            self.sendDrop()
        }
    }

    // MARK: - 建链

    private func prepare() {
        guard !started else { return }
        started = true
        setPhase(.connecting, detail: "正在生成 offer…")

        let factory = RTCPeerConnectionFactory()
        self.factory = factory

        let configuration = RTCConfiguration()
        configuration.iceServers = ScreenEngine.iceServers()
        configuration.sdpSemantics = .unifiedPlan

        let constraints = RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil)
        guard let peer = factory.peerConnection(with: configuration, constraints: constraints, delegate: self) else {
            fail("无法创建 PeerConnection")
            return
        }
        self.peer = peer

        // 在 CreateOffer 之前建 setup 通道：SDP 才会带上 m=application 段，
        // 否则 pion 侧的 SetRemoteDescription 会直接拒绝（"bad offer"）。
        if let setup = peer.dataChannel(forLabel: ScreenEngine.setupLabel, configuration: RTCDataChannelConfiguration()) {
            setup.delegate = self
            self.setupChannel = setup
        } else {
            fail("无法创建 setup data channel")
            return
        }

        peer.offer(for: constraints) { description, error in
            self.queue.async {
                if let error = error {
                    self.fail("创建 offer 失败：\(error.localizedDescription)")
                    return
                }
                guard let description = description else {
                    self.fail("创建 offer 失败：没有返回 SDP")
                    return
                }
                peer.setLocalDescription(description) { error in
                    self.queue.async {
                        if let error = error {
                            self.fail("设置本地描述失败：\(error.localizedDescription)")
                            return
                        }
                        self.setStatus("正在等待 ICE 候选…")
                        self.waitGathering(deadline: Date().addingTimeInterval(4))
                    }
                }
            }
        }
    }

    private func waitGathering(deadline: Date) {
        guard let peer = peer else { return }
        if peer.iceGatheringState == .complete || Date() >= deadline {
            let offer = peer.localDescription?.sdp ?? ""
            sendDial(offer: offer)
            return
        }
        queue.asyncAfter(deadline: .now() + 0.15) { self.waitGathering(deadline: deadline) }
    }

    private func sendDial(offer: String) {
        guard offer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false else {
            fail("offer 为空，无法拨号")
            return
        }
        guard stopped == false else { return }
        setStatus("正在拨号…")

        // 信令上传的是 gzip + base64url 的 blob（不是原始 SDP），
        // proof 也必须对编码后的 blob 计算，否则对端验签不过。
        guard let blob = SDPCodec.encode(offer), blob.isEmpty == false else {
            fail("offer 编码失败（gzip/base64url）")
            return
        }
        let proof = P2PCrypto.hmacHex("signal-dial:" + device.id + ":" + blob)
        let base: URL
        do {
            base = try SignalClient(server: server, token: token).baseURL()
        } catch {
            fail("服务器地址格式不正确")
            return
        }
        guard let url = URL(string: base.absoluteString + "/v1/dial") else {
            fail("无法构造 /v1/dial 地址")
            return
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 35
        request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("xmcvv-ios/1.2", forHTTPHeaderField: "User-Agent")
        let payload: [String: Any] = ["device": device.id, "offer": blob, "proof": proof]
        guard let body = try? JSONSerialization.data(withJSONObject: payload) else {
            fail("拨号请求编码失败")
            return
        }
        request.httpBody = body

        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 35
        configuration.timeoutIntervalForResource = 40
        configuration.waitsForConnectivity = false
        let session = URLSession(configuration: configuration)

        session.dataTask(with: request) { data, response, error in
            session.invalidateAndCancel()
            let parsed: (String?, String?) = ScreenEngine.parseDial(data: data, response: response, error: error)
            self.queue.async {
                guard !self.stopped else { return }
                if let answer = parsed.0, !answer.isEmpty {
                    self.applyAnswer(answer)
                } else {
                    self.fail(parsed.1 ?? "拨号失败：服务器没有返回 answer")
                }
            }
        }
        .resume()
    }

    private static func parseDial(data: Data?, response: URLResponse?, error: Error?) -> (String?, String?) {
        if let error = error {
            return (nil, "拨号失败：\(SignalClient.message(for: error))")
        }
        guard let http = response as? HTTPURLResponse else {
            return (nil, "拨号失败：没有收到 HTTP 响应")
        }
        let root = (data.flatMap { try? JSONSerialization.jsonObject(with: $0) }) as? [String: Any]
        if let answer = root?["answer"] as? String, !answer.isEmpty {
            return (answer, nil)
        }
        let serverError = (root?["error"] as? String) ?? ""
        if !serverError.isEmpty {
            if http.statusCode == 409 || http.statusCode == 503 || serverError.lowercased().contains("busy") {
                return (nil, "被控端正忙或离线（\(serverError)），请稍后重试")
            }
            return (nil, "拨号被拒绝：\(serverError)")
        }
        if http.statusCode == 401 { return (nil, "Token 无效或已失效（401）") }
        return (nil, "拨号失败：HTTP \(http.statusCode)")
    }

    private func applyAnswer(_ answer: String) {
        guard let peer = peer else { return }
        // 服务端回的是 blob：先 base64url 解码 + gunzip 拿回原始 SDP。
        guard let raw = SDPCodec.decode(answer) else {
            fail("answer 解码失败（对端返回的不是 p2pcmd blob）")
            return
        }
        let description = RTCSessionDescription(type: .answer, sdp: raw)
        peer.setRemoteDescription(description) { error in
            self.queue.async {
                if let error = error {
                    self.fail("设置远端描述失败：\(error.localizedDescription)")
                    return
                }
                self.setStatus("正在打洞（最长 60 秒）…")
                self.waitConnected(deadline: Date().addingTimeInterval(ScreenEngine.connectTimeout))
            }
        }
    }

    private func waitConnected(deadline: Date) {
        guard !stopped else { return }
        guard let peer = peer else { return }
        switch peer.iceConnectionState {
        case .connected, .completed:
            beginStreaming()
        case .failed:
            fail("连接失败：网络不通或被控端未响应")
        case .closed:
            fail("连接已关闭")
        default:
            if Date() >= deadline {
                fail("连接超时（60 秒内未建立通道）")
                return
            }
            queue.asyncAfter(deadline: .now() + 0.2) { self.waitConnected(deadline: deadline) }
        }
    }

    private func beginStreaming() {
        guard !stopped else { return }
        running = true
        needFull = true
        setPhase(.connected, detail: "请求第一帧…")
        scheduleNextFrame(delay: 0)
    }

    // MARK: - 帧循环

    private func scheduleNextFrame(delay: TimeInterval) {
        guard running, !stopped else { return }
        queue.asyncAfter(deadline: .now() + delay) { self.nextFrame() }
    }

    private func nextFrame() {
        guard running, !stopped, pending == nil else { return }
        let full = needFull
        needFull = false
        beginRequest(full: full, isDrop: false)
    }

    private func beginRequest(full: Bool, isDrop: Bool) {
        guard let peer = peer else { return }
        let id = P2PCrypto.randomHex(16)
        let label = "p2pcmd/v1/capture/" + id
        guard let channel = peer.dataChannel(forLabel: label, configuration: RTCDataChannelConfiguration()) else {
            fail("无法创建 data channel")
            return
        }
        channel.delegate = self

        let nonce = P2PCrypto.randomHex(32)
        var request: [String: Any] = [
            "format": "tiles",
            "quality": 85,
            "session": sessionID,
            "tile_size": 128,
        ]
        if isDrop {
            request = ["format": "tiles", "session": sessionID, "drop": true]
        } else {
            request["full"] = full
        }
        let header: [String: Any] = [
            "nonce": nonce,
            "auth": P2PCrypto.hmacHex("req:" + nonce + ":" + label),
            "req": request,
        ]
        guard let body = try? JSONSerialization.data(withJSONObject: header) else {
            channel.close()
            fail("请求体编码失败")
            return
        }

        let message = ScreenEngine.frame(type: ScreenEngine.typeHeader, payload: body)
        pending = Pending(
            label: label,
            nonce: nonce,
            channel: channel,
            header: message,
            full: full,
            isDrop: isDrop,
            began: Date()
        )

        if isDrop {
            queue.asyncAfter(deadline: .now() + 0.8) {
                if let item = self.pending, item.label == label {
                    item.channel.close()
                    self.pending = nil
                }
                self.teardownPeer()
            }
            return
        }

        queue.asyncAfter(deadline: .now() + ScreenEngine.frameTimeout) {
            if let item = self.pending, item.label == label {
                item.channel.close()
                self.pending = nil
                self.fail("画面请求超时（\(Int(ScreenEngine.frameTimeout)) 秒未收完）")
            }
        }
    }

    private func finishFrame(request: Pending, trailer: Data) {
        let expected = P2PCrypto.hmacHex("resp:" + request.nonce + ":" + request.label)
        let root = (try? JSONSerialization.jsonObject(with: trailer)) as? [String: Any]
        let receivedNonce = (root?["nonce"] as? String) ?? ""
        let receivedAuth = (root?["auth"] as? String) ?? ""

        if request.isDrop {
            closePending()
            teardownPeer()
            return
        }

        guard P2PCrypto.constantTimeEquals(receivedNonce, request.nonce),
              P2PCrypto.constantTimeEquals(receivedAuth, expected)
        else {
            closePending()
            fail("回应校验失败：帧签名不匹配")
            return
        }

        let okFlag = JSONValue.flag(root?["ok"]) ?? true
        if okFlag == false {
            let reason = (root?["error"] as? String) ?? "未知原因"
            closePending()
            fail("被控端返回失败：\(reason)")
            return
        }

        var container = Data()
        for chunk in request.chunks {
            container.append(chunk)
        }
        closePending()

        guard !container.isEmpty else {
            // 没有变化时容器可能为空，保留上一帧继续循环。
            scheduleNextFrame(delay: ScreenEngine.frameInterval)
            return
        }

        do {
            let tiles = try TileContainer.parse(container)
            if let picture = renderer.apply(tiles) {
                publishFrame(picture, width: tiles.width, height: tiles.height)
            } else {
                fail("画面渲染失败（\(tiles.width)×\(tiles.height)）")
                return
            }
            let result = root?["res"] as? [String: Any]
            if let captured = JSONValue.integer(result?["captured_ms"]) {
                setStatus("已连接 · 上一帧 \(captured) ms")
            }
            scheduleNextFrame(delay: ScreenEngine.frameInterval)
        } catch {
            fail("画面解析失败：\(error.localizedDescription)")
        }
    }

    private func closePending() {
        if let item = pending {
            item.channel.close()
        }
        pending = nil
    }

    // MARK: - 收帧

    private func handleChannelState(label: String, state: RTCDataChannelState) {
        guard var item = pending, item.label == label else { return }
        if state == .open, !item.sent {
            item.sent = true
            pending = item
            _ = item.channel.sendData(RTCDataBuffer(data: item.header, isBinary: true))
        }
        if state == .closed, item.isDrop {
            pending = nil
        }
    }

    private func handleMessage(label: String, data: Data) {
        guard let item = pending, item.label == label else { return }
        guard let type = data.first else { return }

        switch type {
        case ScreenEngine.typeChunk, ScreenEngine.typeChunkErr:
            guard let payload = ScreenEngine.payload(of: data), !payload.isEmpty else { return }
            if var mutable = pending, mutable.label == label {
                mutable.chunks.append(payload)
                pending = mutable
            }
        case ScreenEngine.typeTrailer:
            guard let payload = ScreenEngine.payload(of: data) else { return }
            finishFrame(request: item, trailer: payload)
        default:
            // Control(4) 等：忽略。
            break
        }
    }

    // MARK: - 关闭

    private func sendDrop() {
        guard let peer = peer else {
            teardownPeer()
            return
        }
        let id = P2PCrypto.randomHex(16)
        let label = "p2pcmd/v1/capture/" + id
        guard let channel = peer.dataChannel(forLabel: label, configuration: RTCDataChannelConfiguration()) else {
            teardownPeer()
            return
        }
        channel.delegate = self
        let nonce = P2PCrypto.randomHex(32)
        let request: [String: Any] = ["format": "tiles", "session": sessionID, "drop": true]
        let header: [String: Any] = [
            "nonce": nonce,
            "auth": P2PCrypto.hmacHex("req:" + nonce + ":" + label),
            "req": request,
        ]
        guard let body = try? JSONSerialization.data(withJSONObject: header) else {
            teardownPeer()
            return
        }
        let message = ScreenEngine.frame(type: ScreenEngine.typeHeader, payload: body)
        pending = Pending(
            label: label,
            nonce: nonce,
            channel: channel,
            header: message,
            full: false,
            isDrop: true,
            began: Date()
        )
        queue.asyncAfter(deadline: .now() + 0.8) {
            channel.close()
            self.pending = nil
            self.teardownPeer()
        }
    }

    private func teardownPeer() {
        pending?.channel.close()
        pending = nil
        setupChannel = nil
        if let peer = peer {
            peer.delegate = nil
            peer.close()
        }
        peer = nil
        factory = nil
    }

    private func fail(_ message: String) {
        guard !stopped else { return }
        stopped = true
        running = false
        started = false
        teardownPeer()
        publish {
            self.phase = .stopped
            self.failure = message
            self.statusDetail = message
        }
    }

    // MARK: - 状态发布

    private func publish(_ block: @escaping () -> Void) {
        if Thread.isMainThread {
            block()
        } else {
            DispatchQueue.main.async(execute: block)
        }
    }

    private func setPhase(_ phase: ScreenPhase, detail: String) {
        publish {
            self.phase = phase
            self.statusDetail = detail
        }
    }

    private func setStatus(_ text: String) {
        publish { self.statusDetail = text }
    }

    private func publishFrame(_ picture: UIImage, width: Int, height: Int) {
        let now = Date()
        frameStamps.append(now)
        if frameStamps.count > 8 {
            frameStamps.removeFirst(frameStamps.count - 8)
        }
        var rate: Double = 0
        if let first = frameStamps.first, frameStamps.count >= 2 {
            let span = now.timeIntervalSince(first)
            if span > 0.001 {
                rate = Double(frameStamps.count - 1) / span
            }
        }
        let age = String(format: "%.1f", rate > 0 ? 1.0 / rate : 0)
        publish {
            self.image = picture
            self.fps = rate
            self.resolution = "\(width)×\(height)"
            self.frameAge = age
        }
    }

    // MARK: - 协议工具

    private static func iceServers() -> [RTCIceServer] {
        let stun = RTCIceServer(
            urlStrings: ["stun:111.206.174.2:3478", "stun:106.12.251.193:3478"],
            username: nil,
            credential: nil
        )
        let turnUDP = RTCIceServer(
            urlStrings: ["turn:192.3.86.37:3478?transport=udp"],
            username: "p2pcmd",
            credential: "iiE4ZfbCnYNfSTDM7602"
        )
        let turnTCP = RTCIceServer(
            urlStrings: ["turn:192.3.86.37:3478?transport=tcp"],
            username: "p2pcmd",
            credential: "iiE4ZfbCnYNfSTDM7602"
        )
        return [stun, turnUDP, turnTCP]
    }

    static func frame(type: UInt8, payload: Data) -> Data {
        var data = Data()
        data.append(type)
        var length = UInt32(payload.count).bigEndian
        withUnsafeBytes(of: &length) { raw in
            data.append(contentsOf: raw)
        }
        data.append(payload)
        return data
    }

    static func payload(of data: Data) -> Data? {
        let bytes = [UInt8](data)
        guard bytes.count >= 5 else { return nil }
        let declared = (Int(bytes[1]) << 24)
            | (Int(bytes[2]) << 16)
            | (Int(bytes[3]) << 8)
            | Int(bytes[4])
        guard declared >= 0 else { return nil }
        let start = 5
        let available = bytes.count - start
        let length = declared <= available ? declared : available
        guard length > 0 else { return Data() }
        return Data(bytes[start..<(start + length)])
    }
}

// MARK: - RTCPeerConnectionDelegate

extension ScreenEngine: RTCPeerConnectionDelegate {
    func peerConnection(_ peerConnection: RTCPeerConnection, didChange stateChanged: RTCSignalingState) {}

    func peerConnection(_ peerConnection: RTCPeerConnection, didAdd stream: RTCMediaStream) {}

    func peerConnection(_ peerConnection: RTCPeerConnection, didRemove stream: RTCMediaStream) {}

    func peerConnectionShouldNegotiate(_ peerConnection: RTCPeerConnection) {}

    func peerConnection(_ peerConnection: RTCPeerConnection, didChange newState: RTCIceConnectionState) {
        queue.async { self.handleIceState(newState) }
    }

    func peerConnection(_ peerConnection: RTCPeerConnection, didChange newState: RTCIceGatheringState) {}

    func peerConnection(_ peerConnection: RTCPeerConnection, didGenerate candidate: RTCIceCandidate) {}

    func peerConnection(_ peerConnection: RTCPeerConnection, didRemove candidates: [RTCIceCandidate]) {}

    func peerConnection(_ peerConnection: RTCPeerConnection, didOpen dataChannel: RTCDataChannel) {
        // 被控端会开一条反向心跳通道（p2pcmd/v1/hb/*）；Go 客户端收到就原样回显。
        if dataChannel.label.hasPrefix(ScreenEngine.heartbeatPrefix) {
            dataChannel.delegate = self
        }
    }

    private func handleIceState(_ state: RTCIceConnectionState) {
        guard running else { return }
        guard state == .failed || state == .closed else { return }
        let reason = state == .failed ? "ICE 失败" : "ICE 关闭"
        fail("连接已断开（\(reason)）")
    }
}

// MARK: - RTCDataChannelDelegate

extension ScreenEngine: RTCDataChannelDelegate {
    func dataChannelDidChangeState(_ dataChannel: RTCDataChannel) {
        let label = dataChannel.label
        let state = dataChannel.readyState
        queue.async { self.handleChannelState(label: label, state: state) }
    }

    func dataChannel(_ dataChannel: RTCDataChannel, didReceiveMessageWith buffer: RTCDataBuffer) {
        let label = dataChannel.label
        let data = buffer.data
        // 反向心跳：原样回显时间戳，被控端据此计算 RTT。
        if label.hasPrefix(ScreenEngine.heartbeatPrefix) {
            _ = dataChannel.sendData(RTCDataBuffer(data: data, isBinary: true))
            return
        }
        queue.async { self.handleMessage(label: label, data: data) }
    }
}
