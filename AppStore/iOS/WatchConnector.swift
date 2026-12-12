import Foundation
import WatchConnectivity

/// iPhone → Watch 联动：到站时把目的地/距离发给手表触发震动
final class WatchConnector: NSObject, WCSessionDelegate {
    static let shared = WatchConnector()
    private let session = WCSession.default

    /// 手表端「到站提醒」的有效期（秒）
    ///
    /// ⚠️ 必须和手机端 `PersistentAlertService.maxDuration` 对齐（180s）。
    /// `transferUserInfo` 是**队列**语义：手机发完 arrival 后被强退，
    /// 这条消息会在手表连通时**补发**过来 —— 可能是几小时以后。
    /// 没有过期时间的话，用户早就下车了，手表突然开始狂震。
    private static let alertTTL: TimeInterval = 180

    override init() {
        super.init()
        if WCSession.isSupported() {
            session.delegate = self
            session.activate()
        }
    }

    /// 到站提醒（强提醒 + 震动）
    ///
    /// 🔴 同样在后台线程执行 —— `transferUserInfo` / `sendMessage` 都可能同步等待系统，
    /// 而调用点在围栏回调里（主线程上下文），堵住主线程会让整个 App 卡死。
    func sendArrival(name: String, distanceKm: Double, destinationID: UUID? = nil,
                     careMode: Bool = false) {
        let now = Date().timeIntervalSince1970
        var payload: [String: Any] = ["type": "arrival", "name": name,
                                      "distance": distanceKm,
                                      "careMode": careMode,
                                      "timestamp": now,
                                      // 手表端据此丢弃迟到的补发消息
                                      "expiresAt": now + Self.alertTTL]
        if let id = destinationID { payload["destinationID"] = id.uuidString }
        DispatchQueue.global(qos: .utility).async { [session] in
            if session.isReachable {
                // ⚠️ errorHandler 不能是 nil：到站瞬间 iPhone 常处于锁屏/刚被围栏唤醒，
                // isReachable 可能还是 true，但 sendMessage 实际发送会失败（连接正在断开）。
                // 旧代码 errorHandler: nil → 消息**静默丢失**，手表完全没反应，
                // 而 transferUserInfo 兜底永远不会执行 —— 这是真实场景手表收不到提醒的根因。
                // 失败时立刻转 transferUserInfo 排队，连通后由手表 didReceiveUserInfo 接管
                //（手表端会按 expiresAt 丢弃过期消息）。
                session.sendMessage(payload, replyHandler: nil, errorHandler: { _ in
                    session.transferUserInfo(payload)
                })
            } else {
                session.transferUserInfo(payload)  // 手表不在范围时排队，连通后自动送达
            }
        }
    }

    /// 行程中同步距离（让手表也能显示实时距离，而不只是到站那一刻）
    ///
    /// ⚠️ 与到站提醒分开：行程状态用 `updateApplicationContext` ——
    /// 它是**状态同步**语义（手表端只保留最新一条），
    /// 而 `transferUserInfo` 是**队列**语义（每条都会送达，手表端会堆积历史消息）。
    ///
    /// 🔴 **必须在后台线程调用**：
    /// `updateApplicationContext` 是**同步阻塞**的系统调用（会等系统完成
    /// context 交换），而 `TripCoordinator` 是 `@MainActor`，
    /// 直接调会把主线程堵死。
    /// 主线程一卡，触摸事件就无法合成，UI 测试会报
    /// 「Failed to tap ... Timed out while synthesizing event」（实测卡了 18 分钟）。
    /// 模拟器上没配对手表时最容易触发。
    func sendTripStatus(name: String, distanceKm: Double, phase: String,
                        destinationID: UUID? = nil, careMode: Bool = false) {
        guard WCSession.isSupported() else { return }
        var payload: [String: Any] = ["type": "trip", "name": name,
                                      "distance": distanceKm,
                                      "phase": phase,
                                      "careMode": careMode,
                                      "timestamp": Date().timeIntervalSince1970]
        if let id = destinationID { payload["destinationID"] = id.uuidString }
        // 手表不在范围也能送达（排队，连通后自动更新）
        DispatchQueue.global(qos: .utility).async { [session] in
            do {
                try session.updateApplicationContext(payload)
            } catch {
                NSLog("[Watch] updateApplicationContext failed: \(error.localizedDescription)")
            }
        }
    }

    /// 通知手表「当前没有有效行程」（时段外 / 没有启用的目的地 / 用户已确认）
    ///
    /// 🔴 **2026-12-09 修复**：旧实现只发一条 `sendMessage`（errorHandler 为 nil）
    /// 或一条 `transferUserInfo`，有四个致命问题：
    /// 1. `isReachable` 为 true 但实际发送失败时，**静默丢失**，手表永远停不下来；
    /// 2. 没有更新 `applicationContext` —— 手表重开时读到的还是旧的 `trip` 状态，
    ///    行程屏会「复活」；
    /// 3. 之前排队中的 `arrival`（transferUserInfo 队列）可能在 noTrip **之后**才送达，
    ///    手表又重新开始震 —— 这就是「点了 Got it 手表还在震」的根因；
    /// 4. 没有 `timestamp`，手表无法判断哪条更新。
    ///
    /// 现在三路齐发，并且带时间戳：手表端按时间戳丢弃过期消息。
    func sendNoTrip() {
        guard WCSession.isSupported() else { return }
        let now = Date().timeIntervalSince1970
        let payload: [String: Any] = ["type": "noTrip",
                                      "timestamp": now,
                                      "expiresAt": now + Self.alertTTL]
        DispatchQueue.global(qos: .utility).async { [session] in
            // ① 状态同步：手表重开 / 之后读 context 时拿到的是「没有行程」
            try? session.updateApplicationContext(payload)
            // ② 实时通道：手表 App 正开着时立刻停
            if session.isReachable {
                session.sendMessage(payload, replyHandler: nil, errorHandler: { _ in
                    // ③ 发送失败也要排队兜底，不能只靠 isReachable 判断
                    session.transferUserInfo(payload)
                })
            } else {
                session.transferUserInfo(payload)
            }
        }
    }

    /// 手表端回执：用户按了「知道了」→ 停止持续提醒
    func sendAcknowledge(destinationID: UUID? = nil) {
        guard session.isReachable else { return }
        var payload: [String: Any] = ["type": "ack"]
        if let id = destinationID { payload["destinationID"] = id.uuidString }
        session.sendMessage(payload, replyHandler: nil, errorHandler: nil)
    }

    func session(_ session: WCSession,
                 activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {}
    func sessionDidBecomeInactive(_ session: WCSession) {}
    func sessionDidDeactivate(_ session: WCSession) { session.activate() }

    /// 收到手表的「知道了」回执 → 停掉持续提醒
    ///
    /// 没有这条链路的话：手表上按了「知道了」，iPhone 还在持续震动+响铃，
    /// 用户得再回到手机操作一次 —— 很容易漏。
    func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        handleAck(message)
    }

    /// 手表在 iPhone 不可达时用 transferUserInfo 排队的回执，连通后送达。
    ///
    /// ⚠️ 缺了这条回调：到站时 iPhone 若被锁屏挂起导致 WCSession 不可达，
    /// 手表点「知道了」只能走 transferUserInfo 排队；队列送达后 iPhone 这边
    /// 没有接管代码 → 手表界面清了，iPhone 仍在持续响铃，用户以为功能坏了。
    func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any]) {
        handleAck(userInfo)
    }

    /// 统一处理手表回执（sendMessage 与 transferUserInfo 两条通道都走这里）
    private func handleAck(_ payload: [String: Any]) {
        guard payload["type"] as? String == "ack" else { return }
        let id = (payload["destinationID"] as? String).flatMap(UUID.init(uuidString:))
        Task { @MainActor in
            // 走统一收尾：停闹铃 + 清锁屏 + 清手表 + 撤销通知 + 落门闩。
            // 之前这里只 stop 声音 + 关全屏页，锁屏卡片还挂着「已到达」，
            // 30 秒定时器还会把它拉回来。
            TripCoordinator.shared.acknowledgeArrival(destinationID: id)
        }
    }
}
