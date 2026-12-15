import SwiftUI

/// 深色主题：远程控制类 App 的常见观感（近黑底 + 冷灰卡片 + 青色强调）。
enum Theme {
    static let bgTop = Color(red: 0.031, green: 0.043, blue: 0.071)
    static let bgMid = Color(red: 0.055, green: 0.078, blue: 0.114)
    static let bgBottom = Color(red: 0.078, green: 0.106, blue: 0.145)
    static let card = Color(red: 0.090, green: 0.114, blue: 0.161)
    static let cardRaised = Color(red: 0.114, green: 0.145, blue: 0.200)
    static let stroke = Color.white.opacity(0.08)
    static let accent = Color(red: 0.204, green: 0.886, blue: 1.0)
    static let accentDim = Color(red: 0.204, green: 0.886, blue: 1.0).opacity(0.14)
    static let ok = Color(red: 0.235, green: 0.847, blue: 0.529)
    static let warn = Color(red: 1.0, green: 0.686, blue: 0.290)
    static let bad = Color(red: 1.0, green: 0.373, blue: 0.373)
    static let textPrimary = Color.white
    static let textSecondary = Color.white.opacity(0.58)
    static let textTertiary = Color.white.opacity(0.34)

    static var background: LinearGradient {
        LinearGradient(
            colors: [bgTop, bgMid, bgBottom],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    static var cardShape: RoundedRectangle {
        RoundedRectangle(cornerRadius: 18, style: .continuous)
    }
}

/// 统一卡片背景：圆角 + 细边 + 极淡高光。
struct CardBackground: ViewModifier {
    var radius: CGFloat = 18

    func body(content: Content) -> some View {
        content
            .background(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(Theme.card)
                    .overlay(
                        RoundedRectangle(cornerRadius: radius, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [Color.white.opacity(0.045), Color.white.opacity(0.0)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .stroke(Theme.stroke, lineWidth: 1)
            )
    }
}

extension View {
    func card(radius: CGFloat = 18) -> some View {
        modifier(CardBackground(radius: radius))
    }
}

/// 呼吸灯点：表示在线 / 活动。
struct PulsingDot: View {
    var color: Color
    var size: CGFloat = 8
    @State private var animate = false

    var body: some View {
        ZStack {
            Circle()
                .fill(color.opacity(0.35))
                .frame(width: size * 2.2, height: size * 2.2)
                .scaleEffect(animate ? 1.45 : 0.65)
                .opacity(animate ? 0.0 : 0.9)
                .animation(
                    .easeOut(duration: 1.5).repeatForever(autoreverses: false),
                    value: animate
                )
            Circle()
                .fill(color)
                .frame(width: size, height: size)
                .shadow(color: color.opacity(0.8), radius: 4)
        }
        .frame(width: size * 2.2, height: size * 2.2)
        .onAppear { animate = true }
        .onDisappear { animate = false }
    }
}

/// 圆角胶囊小标签。
struct Chip: View {
    var text: String
    var tint: Color = Theme.textSecondary

    var body: some View {
        Text(text)
            .font(.system(size: 11.5, weight: .medium))
            .foregroundColor(tint)
            .lineLimit(1)
            .padding(.horizontal, 9)
            .padding(.vertical, 4.5)
            .background(
                Capsule(style: .continuous)
                    .fill(Color.white.opacity(0.055))
            )
            .overlay(
                Capsule(style: .continuous)
                    .stroke(Color.white.opacity(0.05), lineWidth: 1)
            )
    }
}

/// 圆形图标按钮（顶部工具条）。
struct RoundIconButton: View {
    var systemName: String
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(Theme.textPrimary.opacity(0.9))
                .frame(width: 38, height: 38)
                .background(
                    Circle()
                        .fill(Color.white.opacity(0.07))
                )
                .overlay(
                    Circle().stroke(Theme.stroke, lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
    }
}

/// 品牌角标：青底深字。
struct BrandMark: View {
    var size: CGFloat = 58

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Theme.accent.opacity(0.95), Theme.accent.opacity(0.55)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                        .stroke(Color.white.opacity(0.35), lineWidth: 1)
                )
                .shadow(color: Theme.accent.opacity(0.35), radius: 16)
            Text("x")
                .font(.system(size: size * 0.52, weight: .heavy, design: .rounded))
                .foregroundColor(Color(red: 0.04, green: 0.09, blue: 0.13))
        }
        .frame(width: size, height: size)
    }
}
