# xmcvv iOS 观看协议（照 Go 端实现整理，逐条准确）

面向：iOS 端"只看屏幕"（不发输入）。全部来自 p2pcmd 真实代码。

## 1. 常量与密钥

- `password = ""`（服务器模式免密）
- `key = SHA256("p2pcmd-v1:" + password)`  // 32 字节二进制
- HMAC 均为 **HMAC-SHA256，输出小写 hex**
- 帧格式（WebRTC data channel 二进制消息，一条消息 = 一帧）：
  `[type:1 字节][len:4 字节大端][payload:len 字节]`
  类型：`0=Header, 1=Chunk, 2=Trailer, 3=ChunkErr, 4=Control`

## 2. 信令（HTTP）

- `GET {signal}/health` → 200（测连通；无需 token）
- `GET {signal}/v1/devices`，头 `Authorization: Bearer <token>`
- `POST {signal}/v1/dial`
  - 头：`Authorization: Bearer <token>` + `Content-Type: application/json`
  - body：`{"device":"<id>","offer":"<blob>","proof":"<hex>"}`
  - **`offer` 不是原始 SDP，而是 blob**：`base64url_nopad(gzip(level 9, sdp))`
    （Go: `internal/session/session.go` 的 `Encode`；`gzip.NewWriterLevel(&buf, gzip.BestCompression)` + `base64.RawURLEncoding`）
  - `proof = hex(HMAC_SHA256(key, "signal-dial:" + device + ":" + <blob>))` —— 对**编码后的 blob** 算，不是原始 SDP
  - 响应：`{"answer":"<blob>"}`（同样是 gzip+base64url，客户端要先 `Decode` 再 `setRemoteDescription`）；错误体 `{"error":"..."}`。host busy 可重试，其余直接失败。
  - 服务端超时约 30 秒（`504 host did not answer in time`）；控制器侧等 answer 允许 60s。
  - 对端 `Decode` 失败（直接发原始 SDP）时只在被控端日志里出现 `bad offer`，controller 只会等到 504 —— 表现就是“卡在正在拨号…”。

## 3. ICE 配置

- STUN：`stun:111.206.174.2:3478`、`stun:106.12.251.193:3478`
- TURN：`turn:192.3.86.37:3478?transport=udp`、`turn:192.3.86.37:3478?transport=tcp`
  用户名 `p2pcmd`，密码 `iiE4ZfbCnYNfSTDM7602`
- WebRTC 只用 data channel（无音频/视频）：`sdpSemantics = .unifiedPlan`，创建 offer 后 setLocalDescription 等 ICE gathering 完成（或直接用 localDescription.sdp），再编码成 blob 发给 /v1/dial，拿到 answer blob 后先解码再 setRemoteDescription；等 `RTCPeerConnectionState.connected`（60s 超时）。
- **CreateOffer 之前必须先建 setup 通道**：`pc.dataChannel(forLabel: "p2pcmd/v1/setup/0", configuration: ...)`
  （Go 同样在 `internal/client/client.go:73` 先 `CreateDataChannel(proto.Label("setup","0"))`）。没有它 SDP 里就没有 `m=application` 段，pion 侧 `SetRemoteDescription` 直接失败。该通道上不会有业务数据，被控端收到 `setup` 会直接 return。
- 被控端会开一条反向心跳通道 `p2pcmd/v1/hb/<hhmmss>`：controller 收到 8 字节消息**原样回显**即可（Go 客户端就是这么做的），不回不会断线，只是被控端没有 RTT 显示。


## 4. 一次截图/帧请求（kind = "capture"）

1. 生成 `id = 16 位 hex 随机`，`label = "p2pcmd/v1/capture/" + id`
2. `dc = pc.dataChannel(forLabel: label, configuration: nil)`（连接建立后再建，DCEP 带内协商）
3. `nonce = 32 位 hex 随机`
4. 发 Header 帧（type=0）：JSON
   ```json
   {"nonce":"<nonce>","auth":"<auth>","req":{...CaptureRequest...}}
   ```
   `auth = hex(HMAC_SHA256(key, "req:" + nonce + ":" + label))`
5. 读帧直到 Trailer：
   - `type=1`(Chunk) / `type=3`(ChunkErr)：把 payload 依次拼起来（视频帧容器数据）
   - `type=4`(Control)：忽略
   - `type=2`(Trailer)：JSON `{"nonce":"…","auth":"<auth>","ok":true,"error":"…","res":{…}}`
     `auth = hex(HMAC_SHA256(key, "resp:" + nonce + ":" + label))`，必须校验
6. 关闭通道（4 次 capture 请求后关闭即可）

### CaptureRequest（屏幕帧）

```json
{"format":"tiles","quality":85,"session":"<固定会话串，比如设备ID>","full":false,"tile_size":128}
```
- 第一帧（以及会话里第一次）应 `"full": true`；之后 `full:false` 只回变化的 128px 瓦片
- `quality` 30..95；可选 `"max_width": 0`（0=原始分辨率）
- 释放缓存：`{"format":"tiles","session":"<同上>","drop":true}`
- 响应 Trailer 的 `res` 是 `CaptureResponse`（含 `width/height/.../captured_ms`，字段可缺省）
- Chunk 拼出的字节 = 瓦片容器（见下）

## 5. 瓦片容器（小端）

```
"P2PT" (4B) | ver=1 (1B) | full (1B, 1=整帧)
tileSize u16le | width u16le | height u16le | count u32le
count × { x u16le | y u16le | w u16le | h u16le | len u32le | jpeg[len] }
```

- `full=1`：把 width×height 画布清空/重建，再贴所有瓦片
- `full=0`：在上一帧画布上只贴变化的瓦片
- 每个瓦片 `jpeg` 用 `UIImage(data:)` 解码后画到画布 `(x,y,w,h)`，最后把画布显示到 UIImageView（aspect fit）

## 6. 推荐节奏

- 一个串行循环：请求 → 收完 → 画 → 立刻发下一个（可 sleep 100–200ms 控带宽）
- 失败（超时/断线/trailer.ok=false）→ 显示错误、停止循环；用户点返回则关闭 PeerConnection 并 `drop:true` 释放
- 顶部显示：设备名、FPS、当前分辨率、连接状态；点一下隐藏/显示工具条
- 连接空闲时保持心跳：不需要；断开即关闭
