import SwiftUI

/// 设备列表：顶部服务器连通状态，15 秒自动刷新 + 下拉刷新，卡片列表。
struct DeviceListView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.background.ignoresSafeArea()

                VStack(spacing: 0) {
                    topBar
                    content
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: DeviceInfo.self) { device in
                DeviceDetailView(device: device, model: model)
            }
        }
        .task { await poll() }
        .sheet(isPresented: $model.showSettings) {
            SettingsView(model: model)
        }
    }

    // MARK: - 布局

    private var topBar: some View {
        HStack(spacing: 11) {
            BrandMark(size: 34)

            VStack(alignment: .leading, spacing: 1) {
                Text("xmcvv")
                    .font(.system(size: 19, weight: .bold, design: .rounded))
                    .foregroundColor(Theme.textPrimary)
                Text(model.serverHostText)
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundColor(Theme.textTertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Spacer(minLength: 6)

            RoundIconButton(systemName: "arrow.clockwise") {
                Task { await model.refresh() }
            }
            RoundIconButton(systemName: "gearshape.fill") {
                model.showSettings = true
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 8)
        .padding(.bottom, 12)
    }

    private var content: some View {
        ScrollView {
            LazyVStack(spacing: 12) {
                statusCard

                if case .offline(let reason) = model.conn {
                    offlineBanner(reason)
                }

                if model.devices.isEmpty {
                    emptyCard
                } else {
                    sectionTitle("设备（\(model.devices.count)）")
                    ForEach(model.devices) { device in
                        NavigationLink(value: device) {
                            DeviceCard(device: device)
                        }
                        .buttonStyle(.plain)
                    }
                }

                Text("下拉刷新 · 每 15 秒自动同步")
                    .font(.system(size: 11))
                    .foregroundColor(Theme.textTertiary)
                    .padding(.top, 8)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 32)
        }
        .refreshable {
            await model.refresh()
        }
    }

    private var statusCard: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack(spacing: 9) {
                PulsingDot(color: statusColor, size: 7)

                Text(model.conn.text)
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundColor(Theme.textPrimary)
                    .lineLimit(1)

                Spacer(minLength: 6)

                if model.isLoading {
                    ProgressView()
                        .progressViewStyle(.circular)
                        .scaleEffect(0.7)
                        .tint(Theme.accent)
                } else {
                    Text(model.conn.isOnline ? "服务器正常" : "检查配置")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundColor(statusColor.opacity(0.9))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(statusColor.opacity(0.13)))
                }
            }

            Rectangle()
                .fill(Color.white.opacity(0.05))
                .frame(height: 1)

            HStack(alignment: .center, spacing: 18) {
                statItem(title: "设备", value: "\(model.devices.count)")
                statItem(title: "在线", value: "\(model.onlineCount)")
                Spacer(minLength: 4)
                HStack(spacing: 4) {
                    Image(systemName: "clock")
                        .font(.system(size: 10))
                    Text(Format.clock(model.lastUpdate))
                        .font(.system(size: 11, design: .monospaced))
                }
                .foregroundColor(Theme.textTertiary)
            }
        }
        .padding(14)
        .card()
    }

    private var emptyCard: some View {
        VStack(spacing: 10) {
            Image(systemName: model.conn.isOnline ? "dot.radiowaves.left.and.right" : "wifi.exclamationmark")
                .font(.system(size: 26, weight: .medium))
                .foregroundColor(Theme.textTertiary)
                .padding(.top, 14)

            Text(model.conn.isOnline ? "暂无在线设备" : "没有取到设备列表")
                .font(.system(size: 14, weight: .semibold))
                .foregroundColor(Theme.textPrimary)

            Text(model.conn.isOnline
                 ? "被控主机启动并注册后会自动出现在这里。"
                 : "确认服务器地址、Token 与手机网络后点右上角刷新。")
                .font(.system(size: 12))
                .foregroundColor(Theme.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 18)
                .padding(.bottom, 16)
        }
        .frame(maxWidth: .infinity)
        .card()
        .padding(.top, 12)
    }

    private func offlineBanner(_ reason: String) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 13))
                .foregroundColor(Theme.warn)
            VStack(alignment: .leading, spacing: 2) {
                Text("连接失败")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundColor(Theme.textPrimary)
                Text(reason)
                    .font(.system(size: 11.5))
                    .foregroundColor(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            Button("重试") {
                Task { await model.refresh() }
            }
            .font(.system(size: 11.5, weight: .semibold))
            .foregroundColor(Theme.accent)
            .buttonStyle(.plain)
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Theme.warn.opacity(0.10))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .stroke(Theme.warn.opacity(0.22), lineWidth: 1)
        )
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11, weight: .semibold))
            .foregroundColor(Theme.textTertiary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.top, 4)
            .padding(.leading, 2)
    }

    private func statItem(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(value)
                .font(.system(size: 18, weight: .bold, design: .rounded))
                .foregroundColor(Theme.textPrimary)
            Text(title)
                .font(.system(size: 10.5))
                .foregroundColor(Theme.textTertiary)
        }
    }

    private var statusColor: Color {
        switch model.conn {
        case .online: return Theme.ok
        case .checking: return Theme.warn
        case .offline: return Theme.bad
        case .idle: return Theme.textTertiary
        }
    }

    // MARK: - 轮询

    /// 首屏立刻刷新，之后每 15 秒一次；视图消失时任务自动取消。
    private func poll() async {
        await model.refresh()
        while !Task.isCancelled {
            try? await Task.sleep(nanoseconds: 15_000_000_000)
            if Task.isCancelled { break }
            await model.refresh()
        }
    }
}

/// 单台设备卡片：名称 / ID / 在线徽标 / 版本 / 系统 / 分辨率 / uptime / PID。
struct DeviceCard: View {
    let device: DeviceInfo

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 11) {
                deviceIcon

                VStack(alignment: .leading, spacing: 3) {
                    Text(device.displayName)
                        .font(.system(size: 16, weight: .semibold))
                        .foregroundColor(Theme.textPrimary)
                        .lineLimit(1)

                    Text(device.id)
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundColor(Theme.textTertiary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                Spacer(minLength: 6)

                onlineBadge
            }

            HStack(spacing: 7) {
                Chip(text: device.osLabel)
                Chip(text: device.versionLabel)
                if device.screen != "" {
                    Chip(text: device.screenLabel)
                }
            }

            Rectangle()
                .fill(Color.white.opacity(0.055))
                .frame(height: 1)

            HStack(alignment: .center, spacing: 0) {
                metaItem(title: "运行", value: device.uptimeLabel)
                Spacer(minLength: 8)
                metaItem(title: "系统", value: device.sessionLabel)
                Spacer(minLength: 8)
                metaItem(title: "PID", value: device.pidLabel)
                Spacer(minLength: 6)
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(Theme.textTertiary)
            }
        }
        .padding(14)
        .card()
        .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private var deviceIcon: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Theme.accent.opacity(0.22), Theme.accent.opacity(0.06)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .frame(width: 42, height: 42)
            Image(systemName: device.hostKind == "headless" ? "terminal.fill" : "display")
                .font(.system(size: 18, weight: .medium))
                .foregroundColor(Theme.accent)
        }
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(Theme.accent.opacity(0.22), lineWidth: 1)
        )
    }

    private var onlineBadge: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(device.online ? Theme.ok : Theme.textTertiary)
                .frame(width: 6, height: 6)
            Text(device.online ? "在线" : "离线")
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundColor(device.online ? Theme.ok : Theme.textSecondary)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(
            Capsule(style: .continuous)
                .fill((device.online ? Theme.ok : Theme.textTertiary).opacity(0.12))
        )
        .overlay(
            Capsule(style: .continuous)
                .stroke((device.online ? Theme.ok : Theme.textTertiary).opacity(0.2), lineWidth: 1)
        )
    }

    private func metaItem(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title)
                .font(.system(size: 10, weight: .medium))
                .foregroundColor(Theme.textTertiary)
            Text(value)
                .font(.system(size: 11.5, weight: .medium, design: .monospaced))
                .foregroundColor(Theme.textSecondary)
                .lineLimit(1)
        }
    }
}
