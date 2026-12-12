import SwiftUI

/// `PhaseKind` 的视觉映射
///
/// ## 为什么用**顶层函数**而不是扩展方法
///
/// ⚠️ 扩展**嵌套类型**（`DistanceActivityAttributes.ContentState.PhaseKind`）
/// 在 **Widget 扩展 target** 里会让 Swift 编译器报
/// `Consecutive declarations on a line must be separated by ';'`，
/// 错误位置指向声明的第一行，但代码本身**没有任何语法问题**
/// （最小复现能过，加上 `switch` + 跨文件引用就炸）—— Swift 诊断失真。
/// 主 App target 不复现，**只有 Widget target 报**。
///
/// 改成顶层函数后问题消失 —— 绕开编译器在「扩展嵌套泛型类型」上的这条路径。
enum PhaseKindAppearance {

    /// 阶段对应的强调色
    ///
    /// - 陪伴中 → 琥珀主色
    /// - 快到站 → 琥珀深（更暖更急迫）
    /// - 已到达 → 琥珀主色
    static func accentColor(_ kind: DistanceActivityAttributes.ContentState.PhaseKind,
                            _ scheme: ColorScheme) -> Color {
        switch kind {
        case .riding:      return ThemeColors.accent(scheme)
        case .approaching: return ThemeColors.accentDeep(scheme)
        case .arrived:     return ThemeColors.accent(scheme)
        }
    }

    /// 阶段对应的 SF Symbol（形状通道 —— 色弱友好双重编码）
    static func symbol(_ kind: DistanceActivityAttributes.ContentState.PhaseKind) -> String {
        switch kind {
        case .riding:      return AppPalette.symbol(for: .riding)
        case .approaching: return AppPalette.symbol(for: .approaching)
        case .arrived:     return AppPalette.symbol(for: .arrived)
        }
    }
}
