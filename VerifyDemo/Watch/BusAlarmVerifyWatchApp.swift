import SwiftUI
import WatchKit
import WatchConnectivity

@main
struct BusAlarmVerifyWatchApp: App {
    @StateObject private var receiver = WatchReceiver.shared

    var body: some Scene {
        WindowGroup {
            WatchVerifyView()
                .environmentObject(receiver)
        }
    }
}

/// 验证项 V2（手表端）：接收 iPhone 消息并触发 Taptic 震动
final class WatchReceiver: NSObject, ObservableObject, WCSessionDelegate {
    static let shared = WatchReceiver()

    @Published var lastEvent = "等待 iPhone 消息…"
    @Published var hapticCount = 0

    private let session = WCSession.default

    override init() {
        super.init()
        if WCSession.isSupported() {
            session.delegate = self
            session.activate()
        }
    }

    func playHaptic() {
        WKInterfaceDevice.current().play(.notification)
        hapticCount += 1
        lastEvent = "本地震动 #\(hapticCount) @ \(timeString())"
    }

    private func handle(_ payload: [String: Any]) {
        guard let type = payload["type"] as? String, type == "haptic-test" else { return }
        WKInterfaceDevice.current().play(.notification)
        DispatchQueue.main.async {
            self.hapticCount += 1
            self.lastEvent = "收到 iPhone 触发，震动 #\(self.hapticCount) @ \(self.timeString())"
        }
    }

    private func timeString() -> String {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f.string(from: Date())
    }

    // MARK: - WCSessionDelegate

    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {}

    func session(_ session: WCSession, didReceiveMessage message: [String: Any], replyHandler: @escaping ([String: Any]) -> Void) {
        handle(message)
        replyHandler(["status": "vibrated"])
    }

    func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        handle(message)
    }

    func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any]) {
        handle(userInfo)
    }
}
