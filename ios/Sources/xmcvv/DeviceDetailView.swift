import SwiftUI
import UIKit

/// 设备详情：完整字段 + 观看屏幕入口。
struct DeviceDetailView: View {
    let device: DeviceInfo
    @ObservedObject var model: AppModel
    @State private var copied = false

    var body: some View {
        ZStack {
            Theme.background.ignoresSafeArea()

            ScrollView {
                VStack(spacing: 16) {
                    header
                    DetailSection(title: "设备标识") {
                        DetailRow(label: "设备 ID", value: device.id, mono: true)
                        DetailRow(label: "设备名", value: device.displayName)
                        DetailRow(label: "在线状态", value: device.online ? "在线" : "离线")
                    }
                    DetailSection(title: "系统与环境") {
                        DetailRow(label: "操作系统", value: device.os.isEmpty ? "—" : device.os)
                        DetailRow(label: "架构", value: device.arch.isEmpty ? "—" : device.arch)
                        DetailRow(label: "版本", value: device.version.isEmpty ? "—" : device.version)
                        DetailRow(label: "主机类型", value: device.hostKindLabel)
                        DetailRow(label: "系统构建", value: device.buildLabel)
                        DetailRow(label: "分辨率", value: device.screenLabel)
                        DetailRow(label: "会话", value: device.sessionLabel)
                    }
                    DetailSection(title: "运行状态") {
                        DetailRow(label: "运行时长", value: device.uptimeLabel)
                        DetailRow(label: "主体 PID", value: device.pidLabel, mono: true)
                        DetailRow(label: "权限", value: device.elevatedLabel)
                        DetailRow(label: "连续失败", value: device.failCountLabel)
                        DetailRow(label: "最后心跳", value: device.lastSeenLabel, mono: true)
                        DetailRow(label: "最近成功", value: device.lastOKLabel, mono: true)
                    }
                    remoteCard
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 34)
            }
        }
        .navigationTitle("设备详情")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .toolbarBackground(Theme.bgTop, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [Theme.accent.opacity(0.26), Theme.accent.opacity(0.07)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                        .frame(width: 54, height: 54)
                    Image(systemName: device.hostKind == "headless" ? "terminal.fill" : "display")
                        .font(.system(size: 23, weight: .medium))
                        .foregroundColor(Theme.accent)
                }
                .overlay(
                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                        .stroke(Theme.accent.opacity(0.25), lineWidth: 1)
                )

                VStack(alignment: .leading, spacing: 5) {
                    Text(device.displayName)
                        .font(.system(size: 20, weight: .bold))
                        .foregroundColor(Theme.textPrimary)
                        .lineLimit(2)
                    Text(device.id)
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundColor(Theme.textTertiary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                Spacer(minLength: 0)

                onlineBadge
            }

            HStack(spacing: 7) {
                Chip(text: device.osLabel)
                Chip(text: device.versionLabel)
                if device.screen != "" {
                    Chip(text: device.screenLabel)
                }
                Spacer(minLength: 0)
            }

            Button {
                UIPasteboard.general.string = device.id
                copied = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) {
                    copied = false
                }
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: copied ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 11, weight: .semibold))
                    Text(copied ? "已复制设备 ID" : "复制设备 ID")
                        .font(.system(size: 12, weight: .medium))
                }
                .foregroundColor(Theme.accent)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(
                    Capsule(style: .continuous)
                        .fill(Theme.accent.opacity(0.12))
                )
            }
            .buttonStyle(.plain)
        }
        .padding(16)
        .card(radius: 20)
    }

    private var onlineBadge: some View {
        HStack(spacing: 5) {
            PulsingDot(color: device.online ? Theme.ok : Theme.textTertiary, size: 5)
            Text(device.online ? "在线" : "离线")
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(device.online ? Theme.ok : Theme.textSecondary)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(
            Capsule(style: .continuous)
                .fill((device.online ? Theme.ok : Theme.textTertiary).opacity(0.13))
        )
    }

    private var remoteCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 7) {
                Image(systemName: "eye.fill")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(Theme.accent)
                Text("远程画面")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundColor(Theme.textSecondary)
                Spacer(minLength: 0)
                Text("只看不发输入")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundColor(Theme.accent)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(Theme.accent.opacity(0.14)))
            }

            Text("观看这台电脑的实时桌面画面。本版本只接收画面，不发送任何键盘或鼠标输入；需要实际操作请在电脑端使用 p2pcmd。")
                .font(.system(size: 12.5))
                .foregroundColor(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

            NavigationLink {
                ScreenView(device: device, server: model.server, token: model.token)
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "play.rectangle.fill")
                        .font(.system(size: 13, weight: .semibold))
                    Text("观看屏幕")
                        .font(.system(size: 14, weight: .semibold))
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .bold))
                }
                .foregroundColor(Color(red: 0.04, green: 0.09, blue: 0.13))
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .background(
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [Theme.accent, Theme.accent.opacity(0.78)],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                )
            }
            .buttonStyle(.plain)
        }
        .padding(16)
        .card(radius: 20)
    }
}

/// 分区标题 + 卡片容器。
struct DetailSection<Content: View>: View {
    var title: String
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(Theme.textTertiary)
                .padding(.leading, 2)

            VStack(alignment: .leading, spacing: 11) {
                content
            }
            .padding(15)
            .frame(maxWidth: .infinity, alignment: .leading)
            .card(radius: 18)
        }
    }
}

/// 一行字段：左侧标签固定宽度，右侧值可选中复制。
struct DetailRow: View {
    var label: String
    var value: String
    var mono: Bool = false

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Text(label)
                .font(.system(size: 12.5))
                .foregroundColor(Theme.textSecondary)
                .frame(width: 76, alignment: .leading)

            Text(value)
                .font(.system(size: 13, weight: .medium, design: mono ? .monospaced : .default))
                .foregroundColor(Theme.textPrimary)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
