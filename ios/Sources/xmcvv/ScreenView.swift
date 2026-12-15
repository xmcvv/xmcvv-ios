import SwiftUI
import UIKit

/// 全屏「观看屏幕」：只收画面，不发输入。
struct ScreenView: View {
    let device: DeviceInfo
    private let server: String
    private let token: String

    @StateObject private var engine: ScreenEngine
    @State private var showHUD = true
    @Environment(\.dismiss) private var dismiss

    init(device: DeviceInfo, server: String, token: String) {
        self.device = device
        self.server = server
        self.token = token
        _engine = StateObject(wrappedValue: ScreenEngine(device: device, server: server, token: token))
    }

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            canvas
            tapLayer
            hud
            failureOverlay
        }
        .navigationBarBackButtonHidden(true)
        .toolbar(.hidden, for: .navigationBar)
        .onAppear {
            UIApplication.shared.isIdleTimerDisabled = true
            engine.start()
        }
        .onDisappear {
            UIApplication.shared.isIdleTimerDisabled = false
            engine.shutdown()
        }
    }

    // MARK: - 画面

    @ViewBuilder
    private var canvas: some View {
        if let picture = engine.image {
            Image(uiImage: picture)
                .resizable()
                .aspectRatio(contentMode: .fit)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.black)
                .ignoresSafeArea()
        } else {
            placeholder
        }
    }

    private var placeholder: some View {
        VStack(spacing: 14) {
            ProgressView()
                .progressViewStyle(.circular)
                .tint(Theme.accent)
                .scaleEffect(1.1)
            Text(engine.failure == nil ? "正在获取画面…" : "等待重试")
                .font(.system(size: 13))
                .foregroundColor(Theme.textSecondary)
            Text(engine.statusDetail)
                .font(.system(size: 12))
                .foregroundColor(Theme.textTertiary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 34)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// 透明点击层：点一下切换工具条（放在 HUD 下面，不吃按钮的点击）。
    private var tapLayer: some View {
        Color.clear
            .contentShape(Rectangle())
            .ignoresSafeArea()
            .onTapGesture {
                withAnimation(.easeInOut(duration: 0.18)) {
                    showHUD.toggle()
                }
            }
    }

    // MARK: - 工具条

    private var hud: some View {
        VStack(spacing: 0) {
            if showHUD {
                topBar
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
            Spacer(minLength: 0)
            if showHUD {
                bottomBar
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .ignoresSafeArea(edges: .bottom)
    }

    private var topBar: some View {
        HStack(alignment: .center, spacing: 10) {
            statusDot

            VStack(alignment: .leading, spacing: 3) {
                Text(device.displayName)
                    .font(.system(size: 14.5, weight: .semibold))
                    .foregroundColor(Theme.textPrimary)
                    .lineLimit(1)
                HStack(spacing: 6) {
                    Text(engine.phase.text)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundColor(engine.phase == .connected ? Theme.ok : Theme.warn)
                    Text("·")
                        .font(.system(size: 10.5))
                        .foregroundColor(Theme.textTertiary)
                    Text(engine.resolution)
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundColor(Theme.textSecondary)
                    Text("·")
                        .font(.system(size: 10.5))
                        .foregroundColor(Theme.textTertiary)
                    Text(fpsText)
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundColor(Theme.textSecondary)
                }
            }

            Spacer(minLength: 0)

            Button {
                engine.shutdown()
                dismiss()
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .bold))
                    Text("关闭")
                        .font(.system(size: 12, weight: .semibold))
                }
                .foregroundColor(Theme.textPrimary)
                .padding(.horizontal, 12)
                .padding(.vertical, 7)
                .background(
                    Capsule(style: .continuous)
                        .fill(Color.white.opacity(0.14))
                )
                .overlay(
                    Capsule(style: .continuous)
                        .stroke(Theme.stroke, lineWidth: 1)
                )
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background(
            Rectangle()
                .fill(Color.black.opacity(0.62))
                .ignoresSafeArea(edges: .top)
        )
    }

    private var bottomBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "eye.fill")
                .font(.system(size: 11))
                .foregroundColor(Theme.accent)
            Text("只看画面，不发送任何键盘或鼠标输入")
                .font(.system(size: 11.5))
                .foregroundColor(Theme.textSecondary)
            Spacer(minLength: 0)
            Text("点击画面可隐藏工具条")
                .font(.system(size: 10.5))
                .foregroundColor(Theme.textTertiary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(
            Rectangle()
                .fill(Color.black.opacity(0.62))
                .ignoresSafeArea(edges: .bottom)
        )
    }

    private var statusDot: some View {
        Circle()
            .fill(engine.phase == .connected ? Theme.ok : Theme.warn)
            .frame(width: 7, height: 7)
            .shadow(color: (engine.phase == .connected ? Theme.ok : Theme.warn).opacity(0.7), radius: 4)
    }

    private var fpsText: String {
        guard engine.phase == .connected else { return "FPS —" }
        return String(format: "FPS %.1f", engine.fps)
    }

    // MARK: - 失败提示

    @ViewBuilder
    private var failureOverlay: some View {
        if let failure = engine.failure {
            VStack(spacing: 14) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 26))
                    .foregroundColor(Theme.warn)
                Text("无法观看屏幕")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(Theme.textPrimary)
                Text(failure)
                    .font(.system(size: 12))
                    .foregroundColor(Theme.textSecondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 6)

                if !engine.diagnostics.isEmpty {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 2) {
                            ForEach(engine.diagnostics.indices, id: \.self) { index in
                                Text(engine.diagnostics[index])
                                    .font(.system(size: 9.5, design: .monospaced))
                                    .foregroundColor(Theme.textTertiary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .textSelection(.enabled)
                            }
                        }
                        .padding(8)
                    }
                    .frame(maxHeight: 150)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Color.black.opacity(0.35))
                    )
                }

                Text(AppVersion.text)
                    .font(.system(size: 10, design: .monospaced))
                    .foregroundColor(Theme.textTertiary)

                HStack(spacing: 10) {
                    Button {
                        engine.restart()
                    } label: {
                        Text("重试")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(Color(red: 0.04, green: 0.09, blue: 0.13))
                            .padding(.horizontal, 20)
                            .padding(.vertical, 9)
                            .background(Capsule().fill(Theme.accent))
                    }
                    .buttonStyle(.plain)

                    Button {
                        engine.shutdown()
                        dismiss()
                    } label: {
                        Text("返回")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(Theme.textPrimary)
                            .padding(.horizontal, 20)
                            .padding(.vertical, 9)
                            .background(
                                Capsule().fill(Color.white.opacity(0.12))
                            )
                    }
                    .buttonStyle(.plain)
                }
                .padding(.top, 4)
            }
            .padding(22)
            .frame(maxWidth: 320)
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(Theme.cardRaised)
                    .overlay(
                        RoundedRectangle(cornerRadius: 20, style: .continuous)
                            .stroke(Theme.stroke, lineWidth: 1)
                    )
            )
            .padding(30)
        }
    }
}
