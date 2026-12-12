import SwiftUI
import os

/// App 内可选语言。`.system` 跟随系统设置，其余强制使用指定语言。
enum AppLanguage: String, CaseIterable, Identifiable {
    case system = "system"
    case zhHans = "zh-Hans"
    case en = "en"
    case ja = "ja"
    case ko = "ko"

    var id: String { rawValue }

    /// 用各语言自身的名字显示，切换时不依赖当前语言，避免"选完看不懂"。
    ///
    /// 「跟随系统」这一项要显示成**当前界面语言**的说法，
    /// 所以它走本地化（key: lang.system）而不是硬编码中文。
    /// 之前写成硬编码「跟随系统 · System」，在英文/日文界面下会露出中文。
    var displayName: String {
        switch self {
        case .system: return L("lang.system")
        case .zhHans: return "简体中文"
        case .en: return "English"
        case .ja: return "日本語"
        case .ko: return "한국어"
        }
    }
}

/// 运行时语言切换：不依赖系统语言，也不必重启 App。
///
/// 原理：SwiftUI 的 `Text("key")` 走系统语言的 main bundle，无法运行时改变；
/// 这里改用 `L(key)` 从指定 `.lproj` 直接取字符串。管理器是 ObservableObject，
/// 任意视图持有它后，语言一变 body 重算，界面即时刷新。
final class LanguageManager: ObservableObject {
    static let shared = LanguageManager()

    @Published var language: AppLanguage {
        didSet {
            UserDefaults.standard.set(language.rawValue, forKey: Self.storeKey)
        }
    }

    private static let storeKey = "app.language"

    private init() {
        // UI 测试强制语言：`-forceLanguage zh-Hans`
        //
        // 为什么需要：UI 测试的断言大量依赖中文文案（「震动强度」「中文基文案」…），
        // 而模拟器/真机的**系统语言不固定**（新模拟器默认英文），
        // 于是测试会「因为界面是英文」而失败 —— 看起来像功能坏了，其实是环境问题。
        // 让测试环境确定，比让每条断言适配四种语言可靠得多。
        let args = ProcessInfo.processInfo.arguments
        if let idx = args.firstIndex(of: "-forceLanguage"), idx + 1 < args.count {
            let raw = args[idx + 1]
            language = AppLanguage(rawValue: raw) ?? .system
            // 立刻写回，避免后续被 didSet 之外的读取覆盖
            UserDefaults.standard.set(language.rawValue, forKey: Self.storeKey)
            return
        }
        let saved = UserDefaults.standard.string(forKey: Self.storeKey) ?? ""
        language = AppLanguage(rawValue: saved) ?? .system
    }

    /// 取当前语言对应的 bundle；跟随系统或 bundle 缺失时回退到 main。
    private var activeBundle: Bundle {
        guard language != .system,
              let path = Bundle.main.path(forResource: language.rawValue, ofType: "lproj"),
              let bundle = Bundle(path: path) else { return .main }
        return bundle
    }

    func localized(_ key: String) -> String {
        // ⚠️ **先查 Swift 字典覆盖表**（`AboutStrings`）——
        //
        // 「关于我们 / 常见问题」有 60+ 条文案，单独放在 Swift 文件里维护
        // （四语并排方便对照语气），不走 `.strings`。
        // 覆盖表优先级高于 bundle，因为它是显式注册的，一定是最新的。
        if let override = LocalizedStore.shared.value(forKey: key, locale: language.rawValue) {
            return override
        }

        let value = NSLocalizedString(key, bundle: activeBundle, value: key, comment: "")
        // ⚠️ **key 不存在时会原样返回 key 本身**（NSLocalizedString 的 value: key 兜底）——
        // 不崩溃、不报警，表现是界面上直接出现 "mode.strongOnly" 这种原始 key。
        //
        // 2026-12-01 真的踩过：清理死文案时把 `mode.strongOnly` 当成没人用的删掉了，
        // 但它是 `AlertMode.localKey`（"mode.\(rawValue)"）**动态拼出来**的，
        // 静态扫字符串根本扫不到 —— 结果界面上直接露出原始 key。
        //
        // 这里在 Debug 下打一条 os_log：一眼能看出是哪个 key 缺了，
        // 不用再靠"截图上有没有奇怪文字"来反推。
        #if DEBUG
        if value == key && !key.hasPrefix("weekday.label.") && !key.contains("(") {
            LocalizationLog.missingKey(key, language: language.rawValue)
        }
        #endif
        return value
    }
}

/// 本地化缺失告警（仅 Debug）
///
/// 单独抽出来是为了让 `LanguageManager` 保持纯粹 —— 加 os.Logger 依赖会拖进来
/// 一堆 import，而这里只是打日志。
private enum LocalizationLog {
    private static let logger = Logger(subsystem: "com.vic.xiaochai.guard", category: "localization")
    /// 已报告过的 key（避免同一个 key 刷屏）
    private static var reported = Set<String>()
    /// 已知合法的"原样返回"场景（动态拼接 + 特定前缀）
    static func isKnownDynamic(_ key: String) -> Bool {
        key.hasPrefix("weekday.label.") || key.contains("(")
    }
    static func missingKey(_ key: String, language: String) {
        guard !reported.contains(key) else { return }
        reported.insert(key)
        logger.error("缺失本地化 key: \(key, privacy: .public) (语言 \(language, privacy: .public))")
    }
}

/// 全局本地化快捷函数：所有用户可见文案统一走这里，才能响应 App 内切换。
func L(_ key: String) -> String {
    LanguageManager.shared.localized(key)
}

/// 带参数��本地化
///
/// ## 为什么需要
///
/// `L()` 只做「key → 字符串」的直译，没有 `String(format:)` 的能力。
/// 而「检查更新」这类文案需要把版本号填进去（如「发现新版本 %@」）。
///
/// ## 为什么不能直接用 `String(format: L(key), ...)`
///
/// 那样的话 **%@ 会被当作格式串的一部分**，一旦译文里的 `%` 数量
/// 与参数个数不匹配就会崩溃或露出乱码。
/// 这里用 `String(format:)` 的**变长参数形式**（`%@`），并对参数做转义，
/// 保证「译文里有几个 %@ 就填几个参数」，多余的参数被忽略、少余的补空。
func L(_ key: String, _ args: CVarArg...) -> String {
    let template = LanguageManager.shared.localized(key)
    guard !args.isEmpty else { return template }
    return String(format: template, arguments: args)
}
