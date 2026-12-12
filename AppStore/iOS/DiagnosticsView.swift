import SwiftUI
import CoreLocation
import SwiftData
import UserNotifications

/// 诊断面板：把「到站提醒」这条链路每一环的实际状态列出来
///
/// 这条链路涉及 5 个各自独立的系统能力，任何一环断了用户看到的都是
/// 「没震动没铃声」，但原因完全不同：
///
/// ```
/// 定位授权 → 围栏注册 → 地理围栏回调 → 通知授权 → 通知排程/投递
/// ```
///
/// 没有这个面板就只能靠猜。有了它，用户自己能看出是哪一环。
struct DiagnosticsView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var location = LocationService.shared
    @ObservedObject private var persistent = PersistentAlertService.shared
    @ObservedObject private var liveActivity = LiveActivityManager.shared
    @ObservedObject private var settings = AppSettings.shared
    /// 是否显示锁屏卡片预览
    @State private var showCardPreview = false
    /// 由设置页传入（避免 @Query 让 struct 需要自定义 init）
    let destinations: [Destination]

    @State private var notifStatus: UNAuthorizationStatus = .notDetermined
    @State private var pendingCount: Int = 0
    @State private var pendingNext: String = ""
    @State private var monitoredCount: Int = 0

    var body: some View {
        List {
            Section {
                diagRow(L("diag.row.loc"), locationText, ok: locationOK, id: "diag.val.loc")
                diagRow(L("diag.row.regions"), "\(monitoredCount) 个", ok: monitoredCount > 0)
                if let err = location.lastRegionError {
                    Text(err)
                        .font(.system(size: 12))
                        .foregroundStyle(AppTheme.danger)
                }
                diagRow(L("diag.row.notif"), notifText, ok: notifOK, id: "diag.val.notif")
                diagRow(L("diag.row.pending"), "\(pendingCount) 条", ok: pendingCount > 0)
                if pendingNext != "—" {
                    Text(pendingNext)
                        .font(.system(size: 12))
                        .foregroundStyle(AppTheme.textSecondary)
                }
                diagRow(L("diag.row.pos"), positionText, ok: location.currentLocation != nil, id: "diag.val.pos")
                diagRow(L("diag.row.live"), liveActivityText,
                        ok: LiveActivityManager.shared.systemActivityCount() > 0, id: "diag.val.live")
                diagRow(L("diag.row.persistent"), persistentText,
                        ok: PersistentAlertService.shared.isAlerting, id: "diag.val.persistent")
                // 铃声/震动开关：用户报「只有震动没声音」时，第一眼就能看出是哪个关了
                diagRow(L("diag.row.sound"), soundText, ok: settings.soundAssist, id: "diag.val.sound")
                diagRow(L("diag.row.vibration"), vibrationText, ok: settings.vibrationStrength > 0, id: "diag.val.vibration")
            } header: {
                Text(L("diag.title"))
            } footer: {
                Text(L("diag.footer"))
            }

            Section {
                // 「立即测试」：不真的走到目的地也能验证完整提醒链路
                // （PRD F3 要求的功能）。走的是和真实到站完全相同的代码路径。
                Button {
                    Task { await runTest() }
                } label: {
                    Label(L("diag.testNow"), systemImage: "bell.badge.fill")
                        .font(A11y.font(14, weight: .semibold))
                        .foregroundStyle(AppTheme.accent)
                        .frame(maxWidth: .infinity, minHeight: A11y.minTap)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("diag.testNowButton")

                // 预览锁屏卡片：不用真的锁屏就能看到卡片长什么样
                // （调试时非常方便 —— 锁屏截图在自动化里很难做）
                Button {
                    showCardPreview = true
                } label: {
                    Label(L("diag.previewCard"), systemImage: "rectangle.on.rectangle")
                        .font(A11y.font(14, weight: .semibold))
                        .foregroundStyle(AppTheme.accent)
                        .frame(maxWidth: .infinity, minHeight: A11y.minTap)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("diag.previewCardButton")

                if !testResult.isEmpty {
                    Text(testResult)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(testResult == L("diag.testOK")
                                         ? AppTheme.success : AppTheme.danger)
                }
            } header: {
                Text(L("diag.testSection"))
            } footer: {
                Text(L("diag.testFooter"))
            }

            Section {
                ForEach(destinations) { dest in
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(dest.name).font(.system(size: 14, weight: .medium))
                            Spacer()
                            Text(dest.isEnabled ? L("diag.dest.on") : L("diag.dest.off"))
                                .font(.system(size: 12))
                                .foregroundStyle(dest.isEnabled ? AppTheme.success : AppTheme.textSecondary)
                        }
                        Text(String(format: L("diag.destDetail"),
                                    dest.strongKm, dest.weakKm))
                            .font(.system(size: 11))
                            .foregroundStyle(AppTheme.textSecondary)
                        Text(dest.weekdays.shortText)
                            .font(.system(size: 11))
                            .foregroundStyle(AppTheme.textSecondary)
                    }
                    .padding(.vertical, 2)
                }
            } header: {
                Text(L("diag.destinations"))
            }

            Section {
                Button {
                    LocationService.shared.openSettings()
                } label: {
                    Label(L("diag.openSettings"), systemImage: "gear")
                }
                Button {
                    Task { await FallbackScheduler.shared.rescheduleAll(
                        destinations, globalEnabled: true) ; await refresh() }
                } label: {
                    Label(L("diag.reschedule"), systemImage: "arrow.clockwise")
                }
                if persistent.isAlerting {
                    Button {
                        PersistentAlertService.shared.stop()
                        testResult = L("diag.persistent.stopped")
                    } label: {
                        Label(L("diag.stopPersistent"), systemImage: "stop.circle.fill")
                            .foregroundStyle(AppTheme.danger)
                    }
                    .accessibilityIdentifier("diag.stopPersistentButton")
                }
            }
        }
        .navigationTitle(L("diag.title"))
        .task { await refresh() }
        .sheet(isPresented: $showCardPreview) {
            LockScreenCardPreviewSheet()
        }
    }

    // MARK: - 各项状态

    private var locationText: String {
        switch location.authorizationStatus {
        case .authorizedAlways: return L("diag.loc.always")
        case .authorizedWhenInUse: return L("diag.loc.whenInUse")
        case .denied: return L("diag.loc.denied")
        case .restricted: return L("diag.loc.restricted")
        case .notDetermined: return L("diag.loc.notDetermined")
        @unknown default: return L("diag.loc.unknown")
        }
    }
    private var locationOK: Bool { location.authorizationStatus == .authorizedAlways }

    private var notifText: String {
        switch notifStatus {
        case .authorized: return L("diag.notif.allowed")
        case .provisional: return L("diag.notif.provisional")
        case .denied: return L("diag.loc.denied")
        case .notDetermined: return L("diag.loc.notDetermined")
        case .ephemeral: return L("diag.notif.ephemeral")
        @unknown default: return L("diag.loc.unknown")
        }
    }
    private var notifOK: Bool { notifStatus == .authorized || notifStatus == .provisional }

    private var positionText: String {
        guard let c = location.currentLocation else { return L("diag.pos.none") }
        let age = Int(Date().timeIntervalSince(c.timestamp))
        return String(format: L("diag.pos.ok"), age)
    }

    private var soundText: String {
        settings.soundAssist ? L("diag.sound.on") : L("diag.sound.off")
    }

    private var vibrationText: String {
        String(format: L("diag.vibration.level"), Int(settings.vibrationStrength * 100))
    }

    private var persistentText: String {
        persistent.isAlerting
            ? String(format: L("diag.persistent.on"), persistent.currentDestination)
            : L("diag.persistent.off")
    }

    /// Live Activity 状态
    ///
    /// 判据用**系统实际存在的 Activity 数量**（`Activity.activities`），
    /// 而不是「我们认为自己启动了」—— 后者可能是假阳性
    /// （比如用户关了实时活动、或 Activity 被系统清理）。
    private var liveActivityText: String {
        let sysCount = LiveActivityManager.shared.systemActivityCount()
        guard sysCount > 0 else { return L("diag.live.off") }
        let km = LiveActivityManager.shared.systemActivityDistanceKm()
        let dist = km.map { String(format: "%.1f km", $0) } ?? "—"
        return String(format: L("diag.live.on"), dist)
    }

    // MARK: - 立即测试

    @State private var testResult: String = ""

    /// 立即触发一次到站提醒（完整真实链路）
    private func runTest() async {
        let dest = destinations.first
        let name = dest?.name ?? L("diag.testDefaultName")
        // 有实时位置就用真实距离，否则用设定的强提醒距离
        var km = dest?.strongKm ?? 1.0
        if let d = dest, let loc = location.currentLocation {
            km = loc.distance(from: CLLocation(latitude: d.latitude,
                                               longitude: d.longitude)) / 1000.0
        }
        let ok = await NotificationService.shared.fireTestAlert(
            destinationName: name, distanceKm: km)

        // 测试也启动持续提醒：这样能验证「一直震动直到关闭」是否真的生效
        if ok {
            let settings = AppSettings.shared
            PersistentAlertService.shared.start(
                destinationName: name,
                vibrationStrength: settings.vibrationStrength,
                soundEnabled: settings.soundAssist)

            // ⚠️ 必须一起发手表：诊断面板的「立即测试」主打「完整走一遍提醒链路」，
            // 但旧代码只发了手机通知 + 手机震动，漏了 WatchConnector.sendArrival ——
            // 于是用这个按钮验证手表时，手表永远没反应，被误判成「手表功能坏了」。
            // 真实围栏到站的 ContentView 路径是有 sendArrival 的，这里必须对齐同一口径。
            WatchConnector.shared.sendArrival(name: name,
                                              distanceKm: km,
                                              destinationID: dest?.id,
                                              careMode: settings.readabilityMode)
        }
        testResult = ok ? L("diag.testOK") : L("diag.testFail")
        await refresh()
    }

    // MARK: - 刷新

    private func refresh() async {
        let center = UNUserNotificationCenter.current()
        notifStatus = await center.notificationSettings().authorizationStatus
        let pending = await center.pendingNotificationRequests()
        pendingCount = pending.count
        monitoredCount = location.monitoredRegionCount
        pendingNext = pending
            .compactMap { $0.trigger as? UNCalendarNotificationTrigger }
            .sorted { ($0.dateComponents.hour ?? 0) < ($1.dateComponents.hour ?? 0) }
            .first
            .map { String(format: L("diag.pendingNext"), $0.dateComponents.hour ?? 0, $0.dateComponents.minute ?? 0) }
            ?? L("diag.none")
    }

    /// 诊断面板的一行：左边标题，右边状态值
    ///
    /// `id` 参数给状态值加一个 accessibilityIdentifier ——
    /// 测试用 identifier 定位比按文案可靠得多：
    /// - 不受界面语言影响（中/英/日/韩）
    /// - 不受文案改版影响（「尚未拿到定位」改成「暂无位置」就找不到元素了）
    private func diagRow(_ title: String, _ value: String, ok: Bool, id: String? = nil) -> some View {
        HStack {
            Text(title).font(.system(size: 14))
            Spacer()
            Text(value).font(.system(size: 13, weight: .medium))
                .foregroundStyle(ok ? AppTheme.success : AppTheme.textSecondary)
                .accessibilityIdentifier(id ?? "")
        }
    }
}
