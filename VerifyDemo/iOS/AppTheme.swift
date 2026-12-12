import SwiftUI

/// 全局视觉主题：深色底 + 琥珀强调色，兼顾高对比与精致感
enum AppTheme {
    static let bgTop = Color(hex: "0E1116")
    static let bgBottom = Color(hex: "161B22")
    static let card = Color(hex: "1C222B")
    static let cardStroke = Color.white.opacity(0.07)
    static let textPrimary = Color.white
    static let textSecondary = Color(hex: "9BA6B4")
    static let textTertiary = Color(hex: "6B7684")

    // 强调色：琥珀（提醒/闹钟语义），震动高亮用
    static let accent = Color(hex: "FFB020")
    static let accentDeep = Color(hex: "FF8A3D")
    static let accentGradient = LinearGradient(
        colors: [Color(hex: "FFB020"), Color(hex: "FF7A45")],
        startPoint: .topLeading, endPoint: .bottomTrailing
    )

    // 状态色
    static let success = Color(hex: "34C759")
    static let warning = Color(hex: "FF9F0A")
    static let danger = Color(hex: "FF453A")
    static let info = Color(hex: "0A84FF")

    // 目的地卡片各自的图标底色
    static func tint(for index: Int) -> Color {
        let colors = [
            Color(hex: "FFB020"), Color(hex: "0A84FF"), Color(hex: "30D158"),
            Color(hex: "BF5AF2"), Color(hex: "FF375F"), Color(hex: "64D2FF")
        ]
        return colors[index % colors.count]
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
