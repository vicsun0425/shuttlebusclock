import SwiftUI

struct VerifyView: View {
    @StateObject private var location = LocationVerifier.shared
    @StateObject private var watch = WatchSender.shared
    @StateObject private var live = LiveActivityVerifier.shared

    var body: some View {
        NavigationStack {
            List {
                Section("V1 围栏 · 强退后能否唤醒（最大风险）") {
                    Text("定位授权: \(location.authorizationText)")
                    Text("围栏: \(location.monitoredRegionText)")
                    Text("最近事件: \(location.lastEvent)")
                    Button("1. 请求始终定位") { location.requestAlwaysAuthorization() }
                    Button("2. 开始持续定位（取当前位置）") { location.startContinuousLocation() }
                    Button("3. 在当前位置注册 500m 围栏") { location.registerFenceAtCurrentLocation() }
                    Button("停止持续定位（围栏保留）") { location.stopContinuousLocation() }
                    Button("0. 请求通知权限") { AppDelegate.requestNotificationPermission() }
                    Button("发送测试通知") { location.sendTestNotification() }
                    Button("清除围栏", role: .destructive) { location.clearFence() }
                    Text("验证步骤：完成 1→2→3，走到室外等定位，停掉持续定位，走出 500m 再走回来。分别试「锁屏」和「上滑强退 App」两种情况，看是否收到通知。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section("V2 Watch · 触觉链路") {
                    Text("会话状态: \(watch.sessionState)")
                    Text("手表: \(watch.watchReachable)")
                    Text("最近消息: \(watch.lastMessage)")
                    Button("发送震动测试到手表") { watch.sendHapticTest() }
                    Text("验证步骤：Apple Watch 戴在手上，点发送。观察手表是否震动并收到消息。若显示不可达，用 transferUserInfo 排队，等手表回到蓝牙范围后自动送达。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section("V3 灵动岛 · 本地更新") {
                    Text("状态: \(live.status)")
                    Text("当前距离: \(String(format: "%.1f", live.currentKm)) km")
                    Button("启动 Live Activity") { live.start() }
                    Button("本地更新到 3.0 km") { Task { await live.updateDistance(3.0) } }
                    Button("本地更新到 1.0 km（强提醒）") { Task { await live.updateDistance(1.0) } }
                    Button("结束", role: .destructive) { Task { await live.end() } }
                    Text("验证步骤：启动后看锁屏与灵动岛是否出现；点更新按钮，确认距离数字变化且无需联网。可将手机切飞行模式再更新，证明纯本地。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("风险验证 Demo")
        }
    }
}
