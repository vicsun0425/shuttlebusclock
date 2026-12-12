import SwiftUI
import WatchKit
import WatchConnectivity

@main
struct XiaoChaiWatchApp: App {
    @StateObject private var receiver = WatchReceiver.shared
    var body: some Scene {
        WindowGroup {
            WatchAlarmView()
                .environmentObject(receiver)
                .task {
                    // 调试启动参数（仅 Debug 构建）
                    //
                    // WatchConnectivity 在模拟器上的配对/连接建立很慢，
                    // 界面验证不应该依赖它 —— 用启动参数直接注入状态。
                    #if DEBUG
                    let args = ProcessInfo.processInfo.arguments
                    let isDebugSim = ["-showStandby", "-showTrip", "-showTripClose",
                                      "-showArrival", "-showTripLongText"].contains { args.contains($0) }
                    receiver.debugMode = isDebugSim
                    // ⚠️ **真机调试用**：WatchConnectivity 在真表上建立连接要几十秒，
                    // 界面验证不该等它。直接用启动参数注入状态。
                    //
                    // 可用参数（配合 Xcode 的 Scheme → Run → Arguments）：
                    //   -showStandby          待机屏（无行程）
                    //   -showTrip             行程屏（3.2km）
                    //   -showTripClose        行程屏（0.8km，快到站）
                    //   -showArrival          到站提醒屏（0.2km）
                    //   -showTripLongText     行程屏 + 最长状态文案（验证四语不截断）
                    //   -showCareMode         关怀模式的大字版
                    //
                    // ⚠️ 真机上这些参数**不会自动带上** ——
                    // 需要在 Xcode 里手动加到 Watch App 的 Scheme Arguments，
                    // 或者用 `xcrun simctl launch` / devicectl 带上参数启动。
                    if args.contains("-showStandby") {
                        receiver.debugSimulateStandby()
                    } else if args.contains("-showTripClose") {
                        receiver.debugSimulateTrip(distanceKm: 0.8, phase: "快到站")
                    } else if args.contains("-showTripLongText") {
                        // 英文最长状态文案，验证放大字号后 minimumScaleFactor 不会截断
                        receiver.debugSimulateTrip(distanceKm: 3.2,
                                                   phase: "With you all the way")
                    } else if args.contains("-showTrip") {
                        receiver.debugSimulateTrip()
                    } else if args.contains("-showArrival") {
                        receiver.debugSimulateArrival()
                    }
                    if args.contains("-showCareMode") {
                        receiver.debugSetCareMode(true)
                    }
                    #endif
                }
        }
    }
}

/// 接收 iPhone 通过 WatchConnectivity 发来的到站事件，触发手表震动
final class WatchReceiver: NSObject, ObservableObject, WCSessionDelegate {
    static let shared = WatchReceiver()
    @Published var destinationName = ""
    @Published var distanceKm: Double = 1.0
    @Published var showAlert = false
    @Published var hapticCount = 0
    /// 关怀模式：手表切到大字提醒布局（无柴犬、超大数字）
    @Published var careMode = false

    /// **调试模式**：用启动参数模拟状态时置位
    ///
    /// ⚠️ **必须有这个开关**：调试状态设好后，真实的 WatchConnectivity 消息
    /// （尤其是 `noTrip` —— iPhone 侧时段外/已确认时会发）会**立刻覆盖**它，
    /// 于是「-showTrip」启动后又被真实消息打回待命屏。
    /// 调试模式下直接忽略所有真实消息。
    var debugMode = false

    private let session = WCSession.default
    override init() {
        super.init()
        if WCSession.isSupported() {
            session.delegate = self
            session.activate()
        }
    }

    /// 单次震动（保留给调试/一次性提示）
    func playHaptic() { WKInterfaceDevice.current().play(.notification); hapticCount += 1 }

    /// 持续震动定时器：快到站后一直震，直到用户按「知道了」或收到 noTrip
    ///
    /// watchOS 上 `play(.notification)` 只震一下（约 0.5s）。要「一直震到关闭」
    /// 必须自己用 Timer 每隔一小段时间再发一次。间隔取 1.2s：
    /// 太密会发烫、太疏用户感觉不到「持续」。
    private var hapticTimer: Timer?

    /// 🔴 **2026-12-09 新增：自动停止兜底**
    ///
    /// 手机端 `PersistentAlertService` 有 180 秒超时兜底，手表端原来**没有**。
    /// 手机 App 被用户上划强退后不会再发 `noTrip`（iOS 不回调强退的 App），
    /// 手表就会**永久震下去**，直到用户手动按「知道了」。
    /// 这就是用户反馈的「上划掉程序也会响」。
    private var autoStopWorkItem: DispatchWorkItem?
    private static let alertDuration: TimeInterval = 180

    /// 已处理过的最新消息时间戳 —— 用于**丢弃乱序到达的旧消息**
    ///
    /// 🔴 `transferUserInfo` 是队列语义：手机先发 `arrival`（排队），
    /// 用户点「知道了」后手机发 `noTrip`，但队列里那条 `arrival` 可能**更晚**才送达，
    /// 手表就会「停完之后又重新开始震」。
    /// 按时间戳过滤后，迟到的旧消息会被直接丢弃。
    private var lastPayloadTimestamp: TimeInterval = 0

    func startContinuousHaptic() {
        guard hapticTimer == nil else { return }  // 幂等，避免重复触发叠加定时器
        playHaptic()
        hapticTimer = Timer.scheduledTimer(withTimeInterval: 1.2, repeats: true) { [weak self] _ in
            self?.playHaptic()
        }
        scheduleAutoStop()
    }

    func stopContinuousHaptic() {
        hapticTimer?.invalidate()
        hapticTimer = nil
        autoStopWorkItem?.cancel()
        autoStopWorkItem = nil
    }

    /// 停止整个提醒（震动 + 提醒页）
    func stopAlert() {
        stopContinuousHaptic()
        showAlert = false
    }

    private func scheduleAutoStop() {
        autoStopWorkItem?.cancel()
        let work = DispatchWorkItem { [weak self] in
            DispatchQueue.main.async { self?.stopAlert() }
        }
        autoStopWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.alertDuration, execute: work)
    }

    /// 行程中状态（距离 + 阶段），来自 applicationContext
    @Published var tripPhase: String = ""
    /// 是否已有行程（没有就显示打盹占位屏）
    @Published var hasTrip = false
    /// 当前目的地 id（ack 回执要带回 iPhone，让手机知道确认的是哪个目的地）
    private var destinationID: UUID?

    /// 调试：模拟收到行程状态（用于在没有配对手表的环境里验证界面）
    ///
    /// WatchConnectivity 在模拟器上的配对/连接建立很慢，
    /// 界面验证不应该依赖它。
    func debugSimulateTrip(distanceKm: Double = 3.2, phase: String = "守护中") {
        destinationName = "望江路站"
        self.distanceKm = distanceKm
        tripPhase = phase
        hasTrip = true
    }

    /// 调试：模拟「待机」状态（没有行程）
    func debugSimulateStandby() {
        destinationName = ""
        distanceKm = 0
        tripPhase = ""
        hasTrip = false
        showAlert = false
    }

    /// 调试：切换关怀模式（大字布局）
    func debugSetCareMode(_ on: Bool) {
        careMode = on
    }

    /// 调试：模拟收到到站提醒
    func debugSimulateArrival() {
        destinationName = "望江路站"
        distanceKm = 0.2
        showAlert = true
        hasTrip = true
        playHaptic()
    }

    private func handle(_ payload: [String: Any]) {
        // ⚠️ 调试模式下忽略真实消息 —— 否则 iPhone 发来的 `noTrip`
        // 会把「-showTrip」模拟出来的行程状态立刻清掉。
        guard !debugMode else { return }
        guard let type = payload["type"] as? String else { return }

        // 🔴 **丢弃乱序/迟到的旧消息**
        // transferUserInfo 队列里的旧 arrival 可能在 noTrip 之后才送达，
        // 不做时间戳过滤的话手表会「停完又重新震」。
        let stamp = payload["timestamp"] as? TimeInterval ?? Date().timeIntervalSince1970
        guard stamp >= lastPayloadTimestamp else { return }
        lastPayloadTimestamp = stamp

        // 🔴 **丢弃已过期的到站提醒**
        // 手机发完 arrival 就被强退时，这条消息会在手表连通后补发，
        // 可能是几小时以后 —— 那时早就下车了，绝不能再震。
        if type == "arrival",
           let expiresAt = payload["expiresAt"] as? TimeInterval,
           Date().timeIntervalSince1970 > expiresAt {
            return
        }

        switch type {
        case "arrival":
            // 快到站强提醒：持续震动 + 显示全屏提醒，直到按「知道了」
            DispatchQueue.main.async {
                self.destinationID = (payload["destinationID"] as? String)
                    .flatMap(UUID.init(uuidString:))
                self.destinationName = payload["name"] as? String ?? ""
                self.distanceKm = payload["distance"] as? Double ?? 1.0
                self.careMode = payload["careMode"] as? Bool ?? self.careMode
                self.showAlert = true
                self.hasTrip = true
                self.startContinuousHaptic()
            }
        case "trip":
            // 行程状态：只更新距离/阶段，**不弹提醒**（否则每 30 秒震一次）
            DispatchQueue.main.async {
                self.destinationID = (payload["destinationID"] as? String)
                    .flatMap(UUID.init(uuidString:)) ?? self.destinationID
                self.destinationName = payload["name"] as? String ?? self.destinationName
                self.distanceKm = payload["distance"] as? Double ?? self.distanceKm
                self.tripPhase = payload["phase"] as? String ?? ""
                self.careMode = payload["careMode"] as? Bool ?? self.careMode
                self.hasTrip = true
            }
        case "noTrip":
            // ⚠️ iPhone 侧时段外 / 用户点了「知道了」时发这条：
            // 手表必须**清空**行程状态 + 停掉持续震动，否则会一直震/一直挂旧距离。
            DispatchQueue.main.async {
                self.stopAlert()
                self.hasTrip = false
                self.destinationID = nil
                self.destinationName = ""
                self.distanceKm = 0
                self.tripPhase = ""
            }
        default:
            break
        }
    }

    /// 用户按了「知道了」→ 回执给 iPhone（让 iPhone 走统一收尾）
    ///
    /// 带上 destinationID，手机才知道清哪个目的地的已到达标记；
    /// 拿不到 id（兜底通知）时发 nil，手机侧按「全部已到达」兜底处理。
    ///
    /// ⚠️ 必须双通道（与 iPhone → Watch 的发消息对称）：
    /// 到站时 iPhone 可能锁屏挂起、WCSession 不可达，
    /// 单纯 sendMessage 会静默失败 → 手表清了、iPhone 还在响。
    /// 不可达时改走 transferUserInfo 排队，连通后由 iPhone 的
    /// didReceiveUserInfo 接管（iPhone 侧已实现）。
    func acknowledge() {
        // 本地先停（震动 + 提醒页 + 自动停止计时器），不等手机回执 ——
        // 否则按下后还会再震一下。
        stopAlert()
        var payload: [String: Any] = ["type": "ack"]
        if let id = destinationID { payload["destinationID"] = id.uuidString }
        if session.isReachable {
            // 显式捕获 session，避免闭包里隐式 self 的编译错误
            session.sendMessage(payload, replyHandler: nil, errorHandler: { [session] _ in
                // sendMessage 送达失败也要排队兜底，不能只靠 isReachable 判断
                session.transferUserInfo(payload)
            })
        } else {
            session.transferUserInfo(payload)
        }
    }

    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {}
    func session(_ session: WCSession, didReceiveMessage message: [String: Any]) { handle(message) }
    func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any]) { handle(userInfo) }
    /// 行程状态同步（applicationContext 语义：只保留最新一条）
    func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        handle(applicationContext)
    }
}
