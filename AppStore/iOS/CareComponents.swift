import SwiftUI

// MARK: - 关怀模式（大字卡片界面）共享组件
//
// 关怀模式和普通模式是同一个开关（settings.readabilityMode）：
// 开启时整个 App 切换到这套卡片界面，关闭时回到柴犬界面。
// 数据层完全共用（Destination / AppSettings / NotificationService / TripCoordinator），
// 这里只负责「呈现 + 交互」，不改任何业务逻辑。
//
// 设计原则（用户 2026-11-30 明确）：
// - 忽略柴犬插画和情绪化文案，只讲实用性
// - 一屏 3~4 张大卡片，一次只做一件事
// - 大字：正文 20pt 起，关键数字 56pt 起（不受 A11y.font 30pt 上限约束）
// - 选择器用大按钮点选，不用滑杆/小圆圈

enum CareStyle {
    /// 正文大字（关怀模式专用，不设 30pt 上限）
    static func font(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .rounded)
    }
    /// 关键数字（超大）
    static let heroNumber: CGFloat = 64
    static let body: CGFloat = 22
    static let caption: CGFloat = 16
    /// 卡片圆角
    static let radius: CGFloat = 24
    /// 点击区：关怀模式统一 72pt（远大于 HIG 的 44pt）
    static let tap: CGFloat = 72
}

/// 大字卡片容器：统一样式，四个页面复用
struct CareCard<Content: View>: View {
    let content: Content
    var accent: Bool = false

    init(accent: Bool = false, @ViewBuilder content: () -> Content) {
        self.accent = accent
        self.content = content()
    }

    @ViewBuilder
    private var cardBackground: some View {
        if accent {
            AppTheme.heroGradient
        } else {
            Color(AppTheme.card)
        }
    }

    var body: some View {
        content
            .padding(22)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(cardBackground)
            .clipShape(RoundedRectangle(cornerRadius: CareStyle.radius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: CareStyle.radius, style: .continuous)
                    .stroke(accent ? Color.clear : AppTheme.cardStroke, lineWidth: 1)
            )
    }
}

/// 关怀模式大按钮：整块可点，文字 22pt 起
struct CareButton: View {
    let title: String
    let systemImage: String?
    let filled: Bool
    /// 可选的无障碍标识（UI 测试用）；默认 nil 不影响现有调用
    let identifier: String?
    let action: () -> Void

    init(_ title: String, systemImage: String? = nil, filled: Bool = false,
         identifier: String? = nil, action: @escaping () -> Void) {
        self.title = title
        self.systemImage = systemImage
        self.filled = filled
        self.identifier = identifier
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(CareStyle.font(26, weight: .semibold))
                }
                Text(title)
                    .font(CareStyle.font(CareStyle.body, weight: .bold))
                    .lineLimit(1).minimumScaleFactor(0.7)
                Spacer(minLength: 0)
            }
            .foregroundStyle(filled ? AppTheme.onAccentButton : AppTheme.textPrimary)
            .padding(.horizontal, 22)
            .frame(maxWidth: .infinity, minHeight: CareStyle.tap)
            .background(filled ? Color(AppTheme.accent) : Color(AppTheme.card))
            .clipShape(RoundedRectangle(cornerRadius: CareStyle.radius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: CareStyle.radius, style: .continuous)
                    .stroke(filled ? Color.clear : AppTheme.cardStroke, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(identifier ?? "")
    }
}

/// 大号轨道开关：即使完全分不清颜色，也能读出当前状态。
///
/// 之前是「灰胶囊 + 空心圆 + 单字关」，三个线索全都没在说状态：
/// 空心圆更像「未选中/加载中」，单字「关」会被读成「点这里关闭」而不是
/// 「现在处于关闭态」。关怀模式面向高龄用户，抽象控件必须换成具体语义。
///
/// 四重编码（依据 WCAG 1.4.1「不得只靠颜色传达信息」）：
/// 1. 位置 —— 滑块在左=关、在右=开，跨平台通用心智模型；
/// 2. 图标 —— 关=横线「−」，开=勾「✓」；
/// 3. 文字 —— 滑块对侧写**状态词**「已关 / 已开」，不是动作词；
/// 4. 颜色 —— 灰/绿只作第四重辅助，色觉障碍者仍可判断。
private struct CareSwitch: View {
    let isOn: Bool
    let label: String
    let action: () -> Void

    private let width: CGFloat = 124
    private let height: CGFloat = 60
    private let knob: CGFloat = 48
    private var travel: CGFloat { width / 2 - knob / 2 - 6 }

    var body: some View {
        Button(action: action) {
            ZStack {
                Capsule()
                    .fill(isOn ? AppTheme.success : AppTheme.textSecondary.opacity(0.22))
                    .overlay(Capsule().stroke(
                        isOn ? Color.clear : AppTheme.textSecondary.opacity(0.65),
                        lineWidth: 2))
                Text(isOn ? L("care.switch.on") : L("care.switch.off"))
                    .font(CareStyle.font(20, weight: .bold))
                    .foregroundStyle(isOn ? AppTheme.onStatus : AppTheme.textPrimary)
                    .offset(x: isOn ? -34 : 34)
                Circle()
                    .fill(Color.white)
                    .overlay(Circle().stroke(AppTheme.textSecondary.opacity(0.4), lineWidth: 1))
                    .frame(width: knob, height: knob)
                    .overlay {
                        if isOn {
                            Image(systemName: "checkmark")
                                .font(CareStyle.font(22, weight: .bold))
                                .foregroundStyle(AppTheme.success)
                        } else {
                            Capsule()
                                .fill(AppTheme.textSecondary)
                                .frame(width: 18, height: 3)
                        }
                    }
                    .offset(x: isOn ? travel : -travel)
            }
            .frame(width: width, height: height)
            .animation(.spring(response: 0.25, dampingFraction: 0.8), value: isOn)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
        .accessibilityValue(isOn ? L("care.switch.on") : L("care.switch.off"))
        .accessibilityHint(L("care.switch.hint"))
    }
}

/// 大号开关行：左侧标题，右侧轨道开关。
/// 可传 `statusText` 直接写「当前实际效果」，让用户不必推断开关含义。
struct CareToggleRow: View {
    let title: String
    let isOn: Bool
    var statusText: String? = nil
    let action: () -> Void

    init(title: String, isOn: Bool, statusText: String? = nil,
         action: @escaping () -> Void) {
        self.title = title
        self.isOn = isOn
        self.statusText = statusText
        self.action = action
    }

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(CareStyle.font(CareStyle.body, weight: .semibold))
                    .foregroundStyle(AppTheme.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                if let statusText {
                    Text(statusText)
                        .font(CareStyle.font(19, weight: .medium))
                        .foregroundStyle(AppTheme.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 8)
            CareSwitch(isOn: isOn, label: title, action: action)
        }
        .frame(minHeight: CareStyle.tap)
    }
}
