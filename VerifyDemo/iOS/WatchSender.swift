import Foundation
import WatchConnectivity

/// 验证项 V2：iPhone 触发 → Watch Connectivity → 手表震动
final class WatchSender: NSObject, ObservableObject, WCSessionDelegate {
    static let shared = WatchSender()

    @Published var sessionState = "未激活"
    @Published var watchReachable = "未知"
    @Published var lastMessage = "—"

    private let session = WCSession.default

    override init() {
        super.init()
        if WCSession.isSupported() {
            session.delegate = self
            session.activate()
        } else {
            sessionState = "设备不支持 WatchConnectivity"
        }
    }

    func sendHapticTest() {
        let payload: [String: Any] = [
            "type": "haptic-test",
            "strength": "strong",
            "timestamp": Date().timeIntervalSince1970
        ]
        if session.isReachable {
            session.sendMessage(payload, replyHandler: { reply in
                DispatchQueue.main.async {
                    self.lastMessage = "手表已收到并回复: \(reply)"
                }
            }) { error in
                DispatchQueue.main.async {
                    self.lastMessage = "发送失败: \(error.localizedDescription)"
                }
            }
        } else {
            // 手表不在范围时走 transferUserInfo，等手表连通后送达
            session.transferUserInfo(payload)
            DispatchQueue.main.async {
                self.lastMessage = "手表暂不可达，已排队等待送达"
            }
        }
    }

    // MARK: - WCSessionDelegate

    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        DispatchQueue.main.async {
            self.sessionState = "\(activationState.rawValue)"
            self.watchReachable = session.isReachable ? "可达" : "不可达"
        }
    }

    func sessionReachabilityDidChange(_ session: WCSession) {
        DispatchQueue.main.async {
            self.watchReachable = session.isReachable ? "可达" : "不可达"
        }
    }

    func sessionDidBecomeInactive(_ session: WCSession) {}

    func sessionDidDeactivate(_ session: WCSession) {
        session.activate()
    }
}
