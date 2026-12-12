import SwiftUI

/// **主题基础色（全 App / 手表 / Widget 共用）**
///
/// ## 为什么单独一个文件
///
/// 这个文件**零依赖**（只要 SwiftUI），所以三个 target 都能直接编译它：
/// - 主 App（`iOS/`）
/// - Widget 扩展（`Widget/`）
/// - **手表 App（`Watch/`）**
///
/// 之前手表端自己写死 `.orange`、自己定义 `Color.hex` ——
/// 于是「同一个琥珀色」在手表上变成了系统橙，和 App 对不上。
/// 现在三端引用同一份定义，不可能再分叉。
///
/// ## 对比度（实测，WCAG AA 要求正文 ≥ 4.5:1）
///
/// | 用途 | 深色模式 | 对比度 | 浅色模式 | 对比度 |
/// | --- | --- | --- | --- | --- |
/// | accent（待命中/陪伴中/已到达） | `#FFB020` | 9.30 ✅ | `#99600A` | 4.67 ✅ |
/// | accentDeep（快到站） | `#FF8A3D` | 7.26 ✅ | `#7A4A00` | 6.70 ✅ |
///
/// ⚠️ **浅色模式必须用深琥珀**：亮琥珀 `#FFB020` 压白底只有 1.83:1，完全不可读。
enum ThemeColors {
    /// 深色模式：琥珀
    static let accentDark = Color(red: 1.0, green: 0.69, blue: 0.125)      // #FFB020
    /// 浅色模式：深琥珀（白底上可读）
    static let accentLight = Color(red: 0.6, green: 0.376, blue: 0.039)     // #99600A
    /// 深色模式：琥珀深
    static let accentDeepDark = Color(red: 1.0, green: 0.541, blue: 0.239)  // #FF8A3D
    /// 浅色模式：深琥珀
    static let accentDeepLight = Color(red: 0.478, green: 0.29, blue: 0.0)   // #7A4A00
    /// 深色模式：中性浅灰白（守护中数字）
    static let neutralDark = Color(red: 0.788, green: 0.824, blue: 0.871)   // #C9D2DE
    /// 浅色模式：中性深灰（守护中数字）
    static let neutralLight = Color(red: 0.227, green: 0.263, blue: 0.318)  // #3A4351
    /// 琥珀上的前景色（深棕黑）
    static let onAccent = Color(red: 0.102, green: 0.071, blue: 0.031)     // #1A1208

    /// 按当前外观取色
    static func accent(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? accentDark : accentLight
    }

    static func accentDeep(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? accentDeepDark : accentDeepLight
    }

    static func neutral(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? neutralDark : neutralLight
    }
}
