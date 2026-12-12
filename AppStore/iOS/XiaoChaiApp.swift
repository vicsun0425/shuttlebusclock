import SwiftUI
import SwiftData
import AVFoundation

@main
struct XiaoChaiApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) var delegate
    private let container: ModelContainer

    init() {
        // UI 测试隔离：可读性开关存在 UserDefaults 会跨测试保留，
        // 字号变化会改变布局（滑杆位置等），必须在一开始就重置。
        // 放在最前面，确保后续任何单例读取到的都是「标准模式」。
        if DebugFlags.resetReadability || DebugFlags.resetAllState {
            UserDefaults.standard.set(false, forKey: "readabilityEnabled")
        }
        // 大字模式截图/验证：放在重置逻辑之后，覆盖上面的 false（仅 DEBUG 构建生效）
        if DebugFlags.forceReadable {
            UserDefaults.standard.set(true, forKey: "readabilityEnabled")
        }
        // ⚠️ **只开字体缩放、不换界面**：切 `readabilityMode` 会把整个界面换成
        // 关怀模式大字卡片（设置页 → CareSettingsView），
        // 那样就测不到「原界面字号有没有变大」了。
        // `ThemeState.readable` 才是 `A11y.font()` 缩放的唯一开关。
        if DebugFlags.forceReadableFont {
            ThemeState.set(true)
        }
        // 彻底重置：语言等 UserDefaults 也是跨测试持久的，
        // 不重置的话「切语言后」的后续测试全找不到中文元素。
        if DebugFlags.resetAllState {
            UserDefaults.standard.removeObject(forKey: "app.language")
            UserDefaults.standard.removeObject(forKey: "vibrationStrength")
            UserDefaults.standard.removeObject(forKey: "soundAssist")
            UserDefaults.standard.removeObject(forKey: "notifRequested")
            // ⚠️ **必须清掉「已确认到站」标记**：
            // 它是持久化到 UserDefaults 的，不清的话
            // 上一轮测试点了 Got it → 这一轮即使没点，状态也还是「已到达」→ 跨测试污染。
            ArrivalConfirmationStore.clearAll()
            // ⚠️ **提醒门闩同样必须清**：
            // 「今天已提醒」「本趟已提醒」也是持久化的，
            // 不清的话上一轮触发过一次，这一轮就再也响不起来。
            AlertLatchStore.clearAll()
        }
        // 铃声默认值迁移（放在 App 启动入口，时机最确定）
        //
        // 背景：老版本用 `u.bool(forKey: "soundAssist")` 读默认值，
        // 键不存在时返回 false → 首次安装的用户**铃声是关的**，
        // 到站只有震动没有声音（用户 2026-11-29 反馈）。
        //
        // 老版本已经把 false 存进 UserDefaults 的用户，只改默认值无效。
        // 用一次性标记键纠正「误存的 false」，但**不覆盖**用户之后主动关掉的情况。
        let u = UserDefaults.standard
        if u.object(forKey: "soundAssistDefaultFixed") == nil {
            // 第一次跑这个版本：如果存的是 false，判定为「默认值误存」→ 纠正
            if u.object(forKey: "soundAssist") as? Bool == false {
                u.set(true, forKey: "soundAssist")
            }
            u.set(true, forKey: "soundAssistDefaultFixed")
        }
        // 关怀模式默认值纠正（一次性迁移）
        //
        // 背景：关怀模式开关存在 UserDefaults，覆盖安装不会清。老版本调试期
        // 用 `-forceReadable` 写入过 true，结果真机升级后一打开就是大字卡片，
        // 用户从没主动开过（2026-11-30 反馈）。默认必须是标准模式。
        //
        // 只纠正一次：迁移后用户如果**主动**开了关怀模式，值会保留，下次启动
        // 仍是关怀模式 —— 尊重用户选择。绝不能每次启动都强制 false。
        if u.object(forKey: "readabilityDefaultFixed") == nil {
            u.set(false, forKey: "readabilityEnabled")
            u.set(true, forKey: "readabilityDefaultFixed")
        }
        // 首帧之前就确定系统外观，避免浅色设备启动时闪一下深色
        ThemeState.initScheme()
        // ⚠️ **必须在首帧之前注册**「关于我们 / 常见问题」的四语文案 ——
        // 这些文案存在 Swift 字典（`AboutStrings`）里而不是 `.strings`，
        // 不注册的话 `L()` 查不到，界面上会露出原始 key。
        AboutStrings.register()
        do {
            // UI 测试用独立内存容器：每次启动都是干净状态，
            // 不污染模拟器/真机上用户的真实数据。Release 构建里此分支不存在。
            if DebugFlags.isUITesting {
                container = try Self.inMemoryContainer()
            } else {
                container = try Self.persistentContainer()
            }
        } catch {
            // 三级降级全部失败（连内存容器都建不出来），理论上不会发生。
            fatalError("无法创建数据容器: \(error)")
        }
    }

    /// 启动时创建 SwiftData 容器，带三级降级（2026-12-01 TestFlight 首启崩溃修复）。
    ///
    /// 背景：用户手机上先装过 Development 签名的包，再用 TestFlight 装 App Store 分发签名的包，
    /// 默认 store 文件（Application Support/default.store）可能因归属/损坏打不开，
    /// 导致 `try ModelContainer(for:)` 抛错。原代码直接 `fatalError` → App 一打开就闪退。
    ///
    /// 降级顺序（尽量保数据，最后才放弃）：
    ///   1. 默认容器 —— 正常路径，完美兼容老数据；
    ///   2. 固定 recovery URL —— 绕开损坏的默认 store；URL 固定，所以下次启动仍读同一份，数据可跨启动保留；
    ///   3. 内存容器 —— 一定能启动，但本次会话的数据不落盘（最差情况，好过崩溃）。
    ///
    /// 每一级的错误写进 UserDefaults `swiftDataContainerError`，方便从真机取出诊断，
    /// 也方便 App 内设置页将来提示用户"数据已迁移"。
    private static func persistentContainer() throws -> ModelContainer {
        // 1) 默认容器
        do {
            return try ModelContainer(for: Destination.self)
        } catch {
            Self.recordContainerError("default: \(error)")
        }

        // 2) 固定 recovery URL（不是随机 UUID，否则每次启动都换库 = 每次都丢数据）
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        let recoveryURL = support?.appendingPathComponent("xiaochai-recovered.store", isDirectory: false)
        if let recoveryURL {
            do {
                let container = try ModelContainer(
                    for: Destination.self,
                    configurations: ModelConfiguration(url: recoveryURL))
                Self.recordContainerError("recovered")
                return container
            } catch {
                Self.recordContainerError("recovery: \(error)")
            }
        }

        // 3) 内存容器兜底：保证 App 一定能启动
        Self.recordContainerError("memory-only")
        return try inMemoryContainer()
    }

    private static func inMemoryContainer() throws -> ModelContainer {
        try ModelContainer(
            for: Destination.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true))
    }

    /// 把容器创建 / 各级降级的结果写进 UserDefaults，方便从真机取出诊断。
    /// 只在异常路径调用，正常启动不写任何东西。
    private static func recordContainerError(_ message: String) {
        let defaults = UserDefaults.standard
        let previous = defaults.string(forKey: "swiftDataContainerError") ?? ""
        let stamp = ISO8601DateFormatter().string(from: Date())
        let line = "[\(stamp)] \(message)"
        defaults.set(previous.isEmpty ? line : previous + "\n" + line,
                     forKey: "swiftDataContainerError")
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        .modelContainer(container)
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        // 通知 delegate 统一由 NotificationService.shared 持有（在其 init 中设置）。
        // 之前这里也设了一次，会覆盖掉 NotificationService 的 didReceive 回调，
        // 导致点击通知后无法弹出全屏闹钟页（didReceive 永远不被调用）。
        // 这里主动触发一次初始化，确保冷启动点击通知时 delegate 已就位。
        _ = NotificationService.shared

        // 2026-12-02：首页柴犬循环视频（AVQueuePlayer）即使静音，播放时仍会
        // 激活系统音频会话。默认 category `.soloAmbient` 会**打断**后台正在播放的
        // 其他 App（视频/音乐）——用户反馈「一打开本 App 别的视频就停了」。
        // 这里设为 `.ambient + .mixWithOthers`：与其他 App 混音、不抢占。
        // 到站提醒时 PersistentAlertService 会临时切到 `.playback + .duckOthers`，
        // 提醒结束再切回这里，形成闭环。
        Self.configureIdleAudioSession()
        return true
    }

    /// 空闲音频策略：允许与其他 App 的音频共存。
    /// 只设 category、不 setActive(true) —— 本 App 空闲时不应持有激活的音频会话，
    /// 否则后台仍被当作"正在播放音频"，也可能挡住别人的声音。
    static func configureIdleAudioSession() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.ambient, mode: .default, options: [.mixWithOthers])
    }
}
