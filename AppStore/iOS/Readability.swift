import SwiftUI

/// 可读性模式：为一个开关联动四项能力（老人 / 盲人 / 色弱用户共用入口）
///
/// 1. **放大字体**：全局字号缩放系数，最大 30pt（工信部适老化规范：
///    「主要功能及主要界面的文字信息最大字体不小于 30 dp/pt」）
/// 2. **高对比度**：提升次要文字/描边的对比度到 WCAG AA 级（≥4.5:1）
/// 3. **加大点击区**：控件最小 44×44pt（iOS HIG），重要控件 60×60pt（适老规范）
/// 4. **色弱友好配色**：琥珀 → 蓝橙高区分方案，避开红绿配对
///
/// 并发说明（Swift 6 严格并发）：
/// - 存储 `nonisolated(unsafe) static var readable`：主线程写入，任何线程可读。
///   Bool 写入幂等，读写竞争在实践上可忽略。
/// - `revision`（@Published）供 SwiftUI 订阅，值变化触发视图重绘。
final class ThemeState: ObservableObject, @unchecked Sendable {
    static let shared = ThemeState()

    /// 当前是否处于可读性模式（主线程写入）
    nonisolated(unsafe) static var readable: Bool = false

    /// 供 SwiftUI 观察：值变化时触发视图重绘
    @Published private(set) var revision: Int = 0

    /// 当前系统外观（浅色/深色）。由根视图监听 colorScheme 后写入，
    /// 让 AppTheme 的静态颜色能随之切换。
    @Published private(set) var scheme: ColorScheme = .dark

    /// 切换可读性模式（主线程调用）
    static func set(_ value: Bool) {
        if ThemeState.readable != value {
            ThemeState.readable = value
            ThemeState.shared.revision &+= 1
        }
    }

    /// 初始化当前外观：在首帧之前就取系统偏好，避免浅色设备启动时闪一下深色
    @MainActor
    static func initScheme() {
        // UI 测试强制指定外观（模拟器上 -UIUserInterfaceStyle 对 SwiftUI 无效）
        if DebugFlags.forceLightAppearance {
            ThemeState.shared.scheme = .light
            return
        }
        if DebugFlags.forceDarkAppearance {
            ThemeState.shared.scheme = .dark
            return
        }
        let style = UITraitCollection.current.userInterfaceStyle
        ThemeState.shared.scheme = (style == .unspecified) ? .dark
                             : (style == .light ? .light : .dark)
    }

    /// 同步系统外观（主线程调用）
    @MainActor
    static func updateScheme(_ value: ColorScheme) {
        guard ThemeState.shared.scheme != value else { return }
        ThemeState.shared.scheme = value
    }
}

/// 全局视觉主题：明暗两套配色，随系统外观自动切换
///
/// 配色设计原则：
/// - **深色模式**是原设计（深底 + 琥珀强调色），夜间到站提醒不刺眼
/// - **浅色模式**白天使用：浅灰底 + 白卡片，强调色必须**加深**
///   （琥珀 #FFB020 压白底只有 1.83:1，浅色下改用 #99600A = 5.21:1）
/// - 两套配色的所有文字组合都 ≥4.5:1（WCAG AA）
///
/// 动态颜色的刷新机制：所有动态色都读 `ThemeState.shared.revision`
/// 与 `ThemeState.shared.scheme`（@Published 属性）。SwiftUI 在 body 求值时
/// 读它们会自动建立依赖，切换外观/可读性模式后相关视图自动重绘。
enum AppTheme {
    /// 当前是否浅色外观
    ///
    /// 读 `ThemeState.shared.scheme`（@Published），SwiftUI 在 body 求值时
    /// 读它会自动建立依赖，外观变化时视图能重绘。
    /// 强制开关（UI 测试用）在 App 启动时就写进 scheme，
    /// 不在这里临时判断——静态属性的临时分支不会被 SwiftUI 追踪到。
    private static var isLight: Bool {
        ThemeState.shared.scheme == .light
    }

    /// 强制深色的场景色（提醒页用）
    ///
    /// 全屏闹钟是「警报」场景：无论系统是白天还是夜晚，被叫醒时看到深色底
    /// 才是对的（浅色底在强光/半睡状态下刺眼）。这与 iOS 闹钟 App 的做法一致，
    /// 所以提醒页不跟随系统外观，固定用深色。
    enum Forced {
        static let bgTop = Color(hex: "0E1116")
        static let bgBottom = Color(hex: "161B22")
        static let card = Color(hex: "1C222B")
        static let textPrimary = Color.white
        static let textSecondary = Color(hex: "9BA6B4")
        static let textTertiary = Color(hex: "949EA9")
        // ⚠️ 琥珀主色**引用 Shared 的 `ThemeColors`**，不再各自写死 HEX。
        //
        // 为什么要这样：锁屏 Live Activity 在 **Widget 扩展** 里渲染，
        // 而 Widget target 只编译 `Widget/` + `Shared/` —— 它访问不到这里的 `AppTheme`。
        // 于是同一套主题色出现了两份定义（`AppTheme` + `ThemeColors`），
        // 改一处忘另一处就会割裂（历史上已经发生过：App 是琥珀、锁屏是系统绿）。
        //
        // 现在 **`ThemeColors` 是唯一真相源**，`AppTheme` 引用它，
        // 一处修改两边同步。值完全相同（#FFB020 / #FF8A3D / #1A1208）。
        static let accent = ThemeColors.accentDark
        static let accentDeep = ThemeColors.accentDeepDark
        static let accentGradient = LinearGradient(
            colors: [accent, accentDeep],
            startPoint: .topLeading, endPoint: .bottomTrailing)
        static let onAccent = ThemeColors.onAccent
        static let cardStroke = Color.white.opacity(0.07)
        static let success = Color(hex: "34C759")
        static let warning = Color(hex: "FF9F0A")
        static let danger = Color(hex: "FF453A")
        static let info = Color(hex: "5AB0FF")
    }

    /// 页面底色（顶部）
    static var bgTop: Color { isLight ? Color(hex: "F2F4F7") : Color(hex: "0E1116") }
    /// 页面底色（底部）
    static var bgBottom: Color { isLight ? Color(hex: "FFFFFF") : Color(hex: "161B22") }
    /// 卡片底色
    static var card: Color { isLight ? Color(hex: "FFFFFF") : Color(hex: "1C222B") }

    /// 描边：可读性模式下加亮；浅色下用深色描边（浅底上白描边看不见）
    static var cardStroke: Color {
        if ThemeState.readable {
            return isLight ? Color.black.opacity(0.16) : Color.white.opacity(0.22)
        }
        return isLight ? Color.black.opacity(0.08) : Color.white.opacity(0.07)
    }

    /// 主文字
    static var textPrimary: Color {
        isLight ? Color(hex: "16191E") : Color.white
    }

    /// 次要文字：可读性模式下提到 #949EA9（对 card 底 5.88:1）
    static var textSecondary: Color {
        if isLight { return Color(hex: "59626F") }
        return ThemeState.readable ? Color(hex: "949EA9") : Color(hex: "9BA6B4")
    }

    /// 三级文字：深色模式 #949EA9（对 card 底 5.88:1）；
    /// 浅色模式 #5F6874（对白底 5.65:1）
    static var textTertiary: Color {
        isLight ? Color(hex: "5F6874") : Color(hex: "949EA9")
    }

    // 强调色：琥珀（提醒/闹钟语义），震动高亮用
    //
    // ⚠️ 易读模式**不换强调色**（2026-11-29 用户反馈）：
    // 之前开启易读模式整个 App 变蓝，与「Hachi 守站」的琥珀品牌感断裂，
    // 深色底上的纯蓝也偏冷。易读模式的目的是「看得清、点得准」，
    // 不是换品牌色。
    //
    // 色弱友好也不依赖换色：色弱用户分辨不出的是「红 vs 绿」，
    // 而不是「深底上的亮琥珀」——琥珀对深底的对比度 8.75:1，
    // 不受色觉影响。真正的色弱风险（红绿状态色）靠图标 + 形状区分解决。
    static var accent: Color {
        isLight ? ThemeColors.accentLight : ThemeColors.accentDark
    }
    /// 渐变深端：主视觉卡片的文字要压得住，两端都需 ≥4.5:1。
    static var accentDeep: Color {
        isLight ? ThemeColors.accentDeepLight : ThemeColors.accentDeepDark
    }
    static var accentGradient: LinearGradient {
        LinearGradient(colors: [accent, accentDeep],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    // MARK: - 主视觉卡片专用色
    //
    // 浅色模式下 accent 必须加深（#FFB020 压白底只有 1.83:1），
    // 但主视觉卡片是**色块**，深琥珀底 + 深字 = 3.56:1 不达标。
    // 所以卡片用独立的亮琥珀渐变（深字压亮琥珀 7.9~10.1:1），
    // 与作为「文字色」的深琥珀分开管。

    /// 主视觉卡片渐变起点
    static var heroTop: Color {
        ThemeColors.accentDark
    }
    /// 主视觉卡片渐变终点
    static var heroBottom: Color {
        ThemeColors.accentDeepDark
    }
    static var heroGradient: LinearGradient {
        LinearGradient(colors: [heroTop, heroBottom],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    /// 主视觉卡片上的文字色。
    /// 深色模式：琥珀底上白字只有 1.83:1（严重不达标），用深色 #1A1208。
    /// 浅色模式：卡片仍用暖琥珀底（保持视觉一致），同样用深色字。
    static var onAccent: Color { ThemeColors.onAccent }

    /// 实心强调按钮（保存等）上的文字色。
    /// 浅色模式下按钮底是深琥珀（accent），白字 5.37:1 达标；
    /// 深色模式下底是亮琥珀，必须用深字。
    static var onAccentButton: Color {
        isLight ? Color.white : ThemeColors.onAccent
    }

    /// 压在状态色块（success/warning/info 徽标）上的文字色。
    /// 深色模式状态色亮 → 深字（5.08~10.63:1）；
    /// 浅色模式状态色深 → 白字（5.07~5.43:1）。
    static var onStatus: Color {
        isLight ? Color.white : ThemeColors.onAccent
    }

    // 状态色
    //
    // 色弱友好不靠换色，靠「图标 + 形状」双重编码（✓ / ⚠ / ✕）。
    // success 用偏青的绿而非纯绿，与 danger 的红在红绿色盲下的
    // 色相差更大；warning 用橙，与 success 也不在同一条色相轴上。
    static var success: Color {
        isLight ? Color(hex: "0E7C5A") : Color(hex: "3DD68C")
    }
    static var warning: Color {
        isLight ? Color(hex: "9A5B00") : Color(hex: "FF9F0A")
    }
    static var danger: Color {
        isLight ? Color(hex: "C62828") : Color(hex: "FF453A")
    }
    /// 信息蓝：深色模式 #5AB0FF（对 card 底 6.92:1），浅色模式 #0A6BC4（对白底 5.37:1）
    static var info: Color {
        isLight ? Color(hex: "0A6BC4") : Color(hex: "5AB0FF")
    }

    /// 目的地卡片各自的图标底色
    static func tint(for index: Int) -> Color {
        if isLight {
            // 浅底上的图标色要加深才看得清
            let colors = [
                Color(hex: "B26A00"), Color(hex: "0A6BC4"), Color(hex: "0E7C5A"),
                Color(hex: "7048B8"), Color(hex: "B03060"), Color(hex: "0B7FA8")
            ]
            return colors[index % colors.count]
        }
        // 深底：橙 / 蓝 / 青绿 / 紫 / 品红 / 天蓝
        // 刻意避开红绿配对，且每种色相间隔足够大
        //
        // ⚠️ 第一格**刻意避开主题琥珀**（#FFB020）：
        // 分类色板里出现 accent 色，用户会误以为「第一类目的地」有特殊含义
        // （比如"最主要的目的地"）。这里用 #FF9E3D —— 仍是暖橙，
        // 但与 accent 的 #FFB020 肉眼可区分，且同样避开红绿配对。
        let colors = [
            Color(hex: "FF9E3D"), Color(hex: "5AB0FF"), Color(hex: "3DD68C"),
            Color(hex: "C79CFF"), Color(hex: "FF8FC4"), Color(hex: "7FD8FF")
        ]
        return colors[index % colors.count]
    }
}

// MARK: - 可读性模式下的尺寸与字体工具

/// 统一的字号/点击区工具：所有视图通过它取尺寸，自动跟随可读性模式
///
/// 这里刻意读 `ThemeState.shared.readable`（@Published）而不是
/// `ReadabilityState.isReadable`（普通 static）——只有前者能让 SwiftUI
/// 在视图 body 求值时建立依赖，切换可读性模式后字号与点击区才会重算。
enum A11y {
    /// 缩放字号
    static func font(_ size: CGFloat, weight: Font.Weight = .regular,
                     design: Font.Design? = nil) -> Font {
        let scaled = (size * (ThemeState.readable ? 1.35 : 1.0)).rounded()
        // 工信部适老规范：主要界面文字最大 30pt
        return .system(size: min(max(scaled, 12), 30), weight: weight, design: design)
    }

    /// 最小点击区（iOS HIG 44pt；适老规范重要控件 60pt）
    static var minTap: CGFloat { ThemeState.readable ? 60 : 44 }
    static var minTapCompact: CGFloat { ThemeState.readable ? 48 : 28 }

    /// 行间距倍数（适老规范：≥1.3 倍）
    static let lineSpacingMultiplier: CGFloat = 1.3

    /// 标准按钮尺寸
    static func buttonSize(_ base: CGFloat = 44) -> CGFloat {
        max(base, minTap)
    }
}

extension View {
    /// 读屏焦点顺序：给视图加标题，让 VoiceOver 转子能按标题跳转
    func a11yHeading(_ text: String) -> some View {
        self.accessibilityAddTraits(.isHeader)
            .accessibilityLabel(text)
    }
}

extension Color {
    init(hex: String) {
        let hex = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: hex).scanHexInt64(&int)
        let a, r, g, b: UInt64
        switch hex.count {
        case 3:
            (a, r, g, b) = (255, (int >> 8) * 17, (int >> 4 & 0xF) * 17, (int & 0xF) * 17)
        case 6:
            (a, r, g, b) = (255, int >> 16, int >> 8 & 0xFF, int & 0xFF)
        case 8:
            (a, r, g, b) = (int >> 24, int >> 16 & 0xFF, int >> 8 & 0xFF, int & 0xFF)
        default:
            (a, r, g, b) = (255, 0, 0, 0)
        }
        self.init(.sRGB, red: Double(r) / 255, green: Double(g) / 255,
                  blue: Double(b) / 255, opacity: Double(a) / 255)
    }
}
