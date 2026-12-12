import SwiftUI
import SwiftData
import os

struct ContentView: View {
    private let arrivalLog = Logger(subsystem: "com.vic.xiaochai.guard", category: "arrival")
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Destination.createdAt, order: .reverse) private var destinations: [Destination]
    @StateObject private var settings = AppSettings.shared
    @StateObject private var location = LocationService.shared
    @StateObject private var notif = NotificationService.shared
    @Environment(\.scenePhase) private var scenePhase
    /// 系统外观（浅色/深色）：跟随系统自动切换
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject private var lang = LanguageManager.shared
    /// 观察主题修订号：可读性模式切换时触发视图重建
    @ObservedObject private var theme = ThemeState.shared

    /// 导航路径用「页面枚举」而不是 string，避免拼写错误
    @State private var path: [AppRoute] = []
    /// Debug：冷启动直接弹锁屏卡片预览（仅 -showCardPreview 参数触发）
    @State private var showCardPreview = false

    /// 主题修订号：可读性模式切换后自增，驱动视图重建
    private var themeRevision: Int { theme.revision }

    /// 关怀模式开关（与「易读模式」是同一个开关）：
    /// 开启 → 首页/添加/设置/提醒全部走大字卡片界面；
    /// 关闭 → 回到原来的柴犬界面。数据层共用，随时切换。
    private var careMode: Bool { settings.readabilityMode }

    /// 子树重建标识：语言 + 可读性模式 + 当前外观 任一变化都重建
    ///
    /// 单独抽出来是为了缩短 body 表达式——Swift 编译器对过长的
    /// ViewBuilder 链会报「unable to type-check in reasonable time」。
    /// 用 ThemeState 的 scheme（而非环境的 colorScheme），
    /// 这样 UI 测试的强制外观开关也能正确触发重建。
    private var rebuildKey: String {
        let schemeTag = theme.scheme == .light ? "L" : "D"
        return "\(lang.language)-\(themeRevision)-\(schemeTag)"
    }

    /// 目的地「排程相关字段」签名 —— 变了就要重排围栏 + 兜底通知
    ///
    /// ⚠️ 必须包含**所有**会影响排程的字段：
    /// 旧代码只看了 id/坐标/strongKm/isEnabled，用户改了提醒时段、星期、
    /// 兜底开关、提醒方式（单次/每次）后 onChange 根本不触发，
    /// 兜底通知和围栏都还按旧配置跑 —— 「改了设置没反应」就是这么来的。
    ///
    /// 抽成计算属性而不是内联在 body 里：内联会让 body 表达式过长，
    /// Swift 编译器直接报「unable to type-check in reasonable time」。
    private var scheduleSignature: String {
        var parts: [String] = []
        parts.reserveCapacity(destinations.count)
        for d in destinations {
            parts.append("\(d.id)|\(d.latitude)|\(d.longitude)|\(d.strongKm)|\(d.isEnabled)")
            parts.append("\(d.windowEnabled)|\(d.windowStart.timeIntervalSince1970)")
            parts.append("\(d.windowEnd.timeIntervalSince1970)|\(d.weekdaysMask)")
            parts.append("\(d.fallbackEnabled)|\(d.fallbackLeadMinutes)|\(d.repeatAlert)")
        }
        return parts.joined(separator: "#")
    }

    /// 目的地「协调器相关字段」签名 —— 变了就要重新推导状态 / 同步 Live Activity
    private var coordinatorSignature: String {
        var parts: [String] = []
        parts.reserveCapacity(destinations.count)
        for d in destinations {
            parts.append("\(d.id)|\(d.isEnabled)|\(d.strongKm)|\(d.repeatAlert)")
            parts.append("\(d.windowEnabled)|\(d.weekdaysMask)")
        }
        return parts.joined(separator: "#")
    }

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if careMode {
                    CareHomeView(path: $path)
                } else {
                    HomeView(path: $path)
                }
            }
                // 语言 / 可读性模式 / 系统外观变化时重建子树，
                // 让所有 L() 文案与全局计算的主题色即时刷新
                .id(rebuildKey)
                // ⚠️ navigationDestination 必须挂在 **NavigationStack 的直接内容**上，
                // 不能挂在带 .id() 的子视图里 —— 否则 .id 变化时目的地注册会丢失，
                // 表现是：点齿轮没反应、path 里有值但页面不跳转。
                .navigationDestination(for: AppRoute.self) { route in
                    destination(for: route)
                }
        }
        .tint(AppTheme.accent)
        .environmentObject(settings)
        .environmentObject(location)
        .environmentObject(notif)
        .environmentObject(ThemeState.shared)
        // 跟随系统外观：把 colorScheme 写进 ThemeState，
        // AppTheme 的静态颜色才能随之切换（静态枚举读不到 environment）。
        // UI 测试的强制外观开关优先，不被系统值覆盖。
        .onAppear { syncScheme() }
        .onChange(of: colorScheme) { _, _ in syncScheme() }
        .task { await bootstrap() }
        // 触发条件必须包含坐标与距离：
        // regionIdentifier 只含 id，改了地址位置或提醒距离时它不变，
        // 围栏就不会重新注册 → 用户看到的还是旧位置的围栏。
        //
        // ⚠️ 还必须包含**所有会影响排程的字段**：
        // 旧代码只看了 id/坐标/strongKm/isEnabled，用户改了提醒时段、星期、
        // 兜底开关、提醒方式（单次/每次）后 onChange 根本不触发，
        // 兜底通知和协调器都还按旧配置跑 —— 「改了设置没反应」就是这么来的。
        .onChange(of: scheduleSignature) { _, _ in reschedule() }
        // 目的地变化 → 重新推导状态并同步 Live Activity
        .onChange(of: coordinatorSignature) { _, _ in
            TripCoordinator.shared.attach(destinations: destinations)
        }
        // 位置变化 → 刷新距离与 Live Activity
        .onChange(of: location.currentLocation) { _, loc in
            TripCoordinator.shared.locationDidUpdate(loc)
        }
        .onChange(of: settings.globalFallbackEnabled) { _, _ in reschedule() }
        // 通知权限从「未决定」变成「允许」后必须重排兜底：
        // 未授权时 UNUserNotificationCenter.add 会静默丢弃，排程结果是空的。
        .onChange(of: notif.authorizationGranted) { _, granted in
            guard granted else { return }
            Task { @MainActor in
                await FallbackScheduler.shared.rescheduleAll(destinations,
                                                              globalEnabled: settings.globalFallbackEnabled)
            }
        }
        .onChange(of: notif.activeAlert) { _, alert in
            if alert != nil { path.removeAll() }
        }
        // 回到前台滚动补齐兜底窗口（一次性通知过期后需要补排后续日期），
        // 同时保证「今天已到站」的标记让当天兜底不再排。
        // 回前台时也同步一次外观：用户在后台改了系统深浅色，
        // onChange(of: colorScheme) 可能没被触发，这里兜底。
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                syncScheme()
                reschedule()
                // ⚠️ 回前台立刻按当前时段重算 Live Activity。
                // 后台 Timer 被系统挂起、定位在静止时也可能被暂停，
                // 时段结束后锁屏卡片可能一直挂着旧距离；用户解锁的第一时间必须清掉。
                // 这是一道兜底保险，配合前台 30s 定时器 + 后台定位更新三重保障。
                TripCoordinator.shared.locationDidUpdate(location.currentLocation)
            }
        }
        // ⚠️ 点锁屏 Live Activity 卡片进 App → 弹整屏 Got it 页。
        //
        // 背景：Live Activity **默认点按只是打开 App**，不执行任何到站逻辑，
        // 用户反馈「点提醒进 App 没有弹出整屏 Got it 页面」。
        // 现在卡片挂了 `widgetURL`（xiaochai://arrival?...），这里接住并转成 activeAlert。
        //
        // ⚠️ 冷启动时序：App 被深链拉起时，`onOpenURL` 可能早于首帧渲染，
        // 所以这里写入 activeAlert 后还要 `bootstrap()` 里的围栏/兜底逻辑
        // 继续跑 —— 但**不能**在这里调 acknowledgeArrival（那会把刚设的 alert 清掉）。
        .onOpenURL { url in
            guard let payload = LiveActivityDeepLink.parse(url) else { return }
            notif.presentAlert(destinationName: payload.destinationName,
                               distanceKm: payload.distanceKm,
                               destinationID: payload.destinationID ?? UUID(),
                               isFallback: payload.isFallback)
            // 弹出整屏页的同时，手机**和手表**的循环闹铃都先停 ——
            // 旧代码只停了手机，手表还在持续震，两端行为不一致。
            // 门闩不动：用户在整屏页上点「知道了」才走真正的确认。
            TripCoordinator.shared.suspendAlert()
        }
        .fullScreenCover(item: $notif.activeAlert) { alert in
            Group {
                if careMode {
                    CareAlarmView(alert: alert)
                } else {
                    AlarmScreenView(alert: alert)
                }
            }
            .id(lang.language)
        }
        .sheet(isPresented: $showCardPreview) {
            LockScreenCardPreviewSheet()
        }
        .onAppear {
            // 截图/演示专用：直接弹出全屏提醒页，验证闹钟 UI（仅 Debug 构建可用）
            if DebugFlags.showAlarm {
                notif.activeAlert = NotificationService.ArrivalAlert(
                    destinationName: L("demo.destination"),
                    distanceKm: 1.0, destinationID: UUID(), isFallback: false,
                    repeatAlert: true)
            }
            // Debug：冷启动直接弹锁屏卡片预览，方便调卡片排版/按钮
            if DebugFlags.showCardPreview { showCardPreview = true }
        }
    }

    /// 同步系统外观到 ThemeState
    ///
    /// UI 测试的强制外观开关（-forceLightAppearance 等）优先，
    /// 否则用系统当前的 colorScheme。
    private func syncScheme() {
        if DebugFlags.forceLightAppearance || DebugFlags.forceDarkAppearance {
            ThemeState.initScheme()
        } else {
            ThemeState.updateScheme(colorScheme)
        }
    }

    /// 路由到目标页面
    @ViewBuilder
    private func destination(for route: AppRoute) -> some View {
        switch route {
        case .settings:
            Group {
                if careMode {
                    CareSettingsView()
                } else {
                    SettingsView()
                }
            }
            .id(rebuildKey)
        }
    }

    /// 首次：请求定位权限 → 注册围栏 → 排兜底通知
    /// 通知权限推迟到用户首次添加目的地后请求（避免在空首页打断用户，也是审核推荐做法）
    ///
    /// `-demoMode` 启动参数：跳过权限请求与系统弹窗，用于录宣传片与演示。
    /// 正式提审前必须移除此分支（Guideline 2.1a 要求提交最终版，不能带调试入口）。
    private func bootstrap() async {
        seedDemoDestinationIfNeeded()
        if !DebugFlags.isDemoMode {
            location.requestAlwaysAuthorization()
            // 已有权限的话立刻启动定位更新 ——
            // 否则 didUpdateLocations 不会触发，实时位置永远是 nil
            location.startUpdatingIfAuthorized()
        }
        location.syncRegions(with: destinations)
        // App 重启后清掉可能残留的持续提醒状态（正常情况下音频已随进程结束，
        // 但如果上次是被异常挂起，这里保证状态一致）
        PersistentAlertService.shared.stop()
        // ⚠️ 顺序很重要：**先清理旧的 Activity，等它结束，再让协调器启动新的**。
        //
        // 之前是 attach() 在前、restoreExisting() 在后 ——
        // 而 attach() 内部会 refreshLiveActivity() → start()，
        // 紧接着 restoreExisting() 把刚启动的 Activity 杀掉 →
        // 有地址时锁屏/灵动岛什么都不显示（但日志显示 "started"，极具迷惑性）。
        //
        // 修法：清理 → 等待 → attach（attach 里才会按目的地真正启动 Activity）
        await LiveActivityManager.shared.restoreExisting()
        // 启动行程协调器：状态推导 + Live Activity 接线
        TripCoordinator.shared.attach(destinations: destinations)

        // ⚠️ 调试专用：注入模拟位置（`-mockDistanceKm 0.3`）。
        //
        // 四态判定是**纯距离逻辑**（到达半径=strongKm/2、快到站=strongKm），
        // 之前没有任何自动化覆盖 —— 真实定位在测试环境里不可控，
        // 造不出稳定的「距目的地 0.3km」。用假位置才能确定性地测每个分支。
        //
        // 必须在 attach 之后：attach 会先按真实位置（nil）算一次状态，
        // 注入后再触发一次刷新才会用上模拟坐标。
        // 模拟「用户已点 Got it 确认到站」：给第一个真实目的地打今日确认标记
        //
        // ⚠️ **必须在 applyMockLocation 之前**：
        // applyMockLocation 会触发 onLocationUpdate → refreshState，
        // 如果标记写在那次刷新之后，状态就按"未确认"算 → 测试读到「快到站」。
        if DebugFlags.mockConfirmed,
           let dest = destinations.first(where: { $0.isEnabled && $0.isConfigured }) {
            let known = Set(destinations.map(\.id))
            ArrivalConfirmation.markConfirmed(dest.id, knownIDs: known)
        }
        if let mockKm = DebugFlags.mockDistanceKm,
           let dest = destinations.first(where: { $0.isEnabled && $0.isConfigured }) {
            location.applyMockLocation(near: dest.coordinate, distanceKm: mockKm)
            // ⚠️ **重置「远离计数」**：之前基于真实定位累积的计数没有意义，
            //    注入假位置后要从头数。
            TripCoordinator.shared.resetFarTracking()
            // 注入假位置直接跳到目的地旁，跳过了真实的「离开」过程；
            // 显式上膛，否则新加的「先离开再到站」边沿判断会拦掉测试场景。
            TripCoordinator.shared.armDestinationForTesting(dest.id)
            // ⚠️ **必须再刷一次状态**：applyMockLocation 会触发 onLocationUpdate →
            //    refreshState → clearStaleConfirmations，
            //    而那次刷新用的是**注入前的位置**（可能是模拟器上残留的真实定位，
            //    距离目的地几千公里）→ 会把刚写的确认标记误清掉。
            //    这里用注入后的位置重新推导一次，状态才与模拟场景一致。
            TripCoordinator.shared.locationDidUpdate(location.currentLocation)
        }
        // 模拟位移序列：覆盖「还在移动」与「已经停下」两种判定
        if let mockD = DebugFlags.mockDisplacements {
            location.applyMockDisplacements(mockD)
        }
        // 调试专用：直接启动一个指定距离的 Live Activity，
        // 用来验证锁屏 / 灵动岛上的实际显示效果（仅 Debug 构建可用）
        if let km = DebugFlags.liveActivityDistanceKm {
            LiveActivityManager.shared.start(
                destinationName: L("demo.destination"),
                distanceKm: km,
                phase: L("badge.riding"),
                phaseKind: .riding)
        }
        // 跳过兜底排程只在 Debug 截图/录屏时发生；正式构建始终正常排程
        if !DebugFlags.skipNotifAuth {
            await FallbackScheduler.shared.rescheduleAll(destinations,
                                                          globalEnabled: settings.globalFallbackEnabled)
        }

        // 后台定位更新 → 刷新 Live Activity（时段一过就清掉锁屏卡片）
        // 前台由下面的 `.onChange(of: location.currentLocation)` 负责，两条链路互补。
        location.onLocationUpdate = { loc in
            TripCoordinator.shared.locationDidUpdate(loc)
        }

        // 围栏命中 → 更新状态 + 撤销兜底
        location.onEnterDestination = { id in
            // ⚠️ 必须**现场查 SwiftData**，不能闭包捕获 bootstrap 那一刻的 destinations 快照。
            // 旧代码捕获的是启动时的数组快照：用户之后「新增地址」时，
            // 围栏回调里 `destinations.first(where:)` 找不到 → 静默 return →
            // 通知根本不发。用户看到的现象就是「加了地址但到站没震动没铃声」。
            let dest = fetchDestination(id: id)
            guard let dest else {
                arrivalLog.error("围栏命中但找不到目的地 id=\(id.uuidString, privacy: .public)，通知未发送")
                return
            }
            // 「只在设定时段提醒」：时段外不更新到站状态（围栏仍然撤销兜底，避免重复）
            //
            // ⚠️ 时段判断必须**在 didEnterDestination 之前**：
            // 旧代码先进围栏标记 arrivedIDs、再判时段，结果时段外经过目的地也会把
            // 首页柴犬标成「已到达」（笑眼），但既没响铃锁屏也不显示 —— 状态自相矛盾。
            // 时段外只撤销兜底，不碰任何「到站」状态。
            guard LocationService.isWithinWindow(dest) else {
                arrivalLog.info("围栏命中 \(dest.name, privacy: .public)，但不在提醒时段内，不更新到站状态")
                FallbackScheduler.shared.cancelFallback(for: id)
                return
            }
            // 到达围栏：只更新状态 + 撤销兜底，**不再重复发提醒**。
            //
            // 用户 2026-12-02 明确：提醒要在**快到站**那一档响，真到了（人已下车）
            // 不需要再通知。持续提醒已由 TripCoordinator.refreshLiveActivity 在
            // 进入 .approaching 时通过 startContinuousAlert 启动，这里绝不重复 ——
            // 否则到了又会 sendArrival 让手表重置震动、又弹一次通知。
            //
            // 🔴 2026-12-09 修复：这里**删掉了** `ArrivalConfirmation.shouldSuppressAlert` 门禁。
            // 它原本是「单次模式今天已确认就不更新状态」，但 didEnterDestination 现在
            // 已经不会发提醒、也不会清门闩（见 TripCoordinator 注释），
            // 再加一层门禁只会让「首页状态该更新却不更新」。
            TripCoordinator.shared.didEnterDestination(id)
            FallbackScheduler.shared.cancelFallback(for: id)

            arrivalLog.info("围栏命中 \(dest.name, privacy: .public)，状态更新为已到达（提醒已在快到站档发出）")
        }

        // 离开目的地围栏 → 状态回到「守护中」
        location.onExitOrigin = { id in
            TripCoordinator.shared.didExitDestination(id)
        }
    }

    /// 按 id 现场查询目的地（围栏回调可能在 App 后台被唤醒，此时没有 View 上下文）
    private func fetchDestination(id: UUID) -> Destination? {
        let context = modelContext
        let descriptor = FetchDescriptor<Destination>(
            predicate: #Predicate { $0.id == id })
        return (try? context.fetch(descriptor))?.first
    }

    /// 演示模式：插入一个示例目的地，让录屏能看到完整功能（仅 Debug 构建）。
    private func seedDemoDestinationIfNeeded() {
        guard DebugFlags.isDemoMode, destinations.isEmpty else { return }
        let dest = Destination(
            name: L("demo.destination"),
            address: L("demo.destination.address"),
            latitude: 31.2304, longitude: 121.4737,
            mode: .once, strongKm: 1.0,
            windowEnabled: true,
            windowStart: DestinationStore.time(7, 0),
            windowEnd: DestinationStore.time(9, 0),
            weekdays: .everyday,
            fallbackEnabled: true, fallbackLeadMinutes: 10)
        modelContext.insert(dest)
        try? modelContext.save()
    }

    /// 用户首次添加目的地后请求通知权限
    private func requestNotificationIfNeeded(count: Int) {
        // 截图/录屏专用：完全跳过授权弹窗（仅 Debug）
        guard !DebugFlags.skipNotifAuth else { return }
        // 演示模式也会请求通知权限——不授权的话本地通知排不进去，
        // 兜底功能就完全无法验证（pendingNotificationRequests 会是空）。
        if DebugFlags.isDemoMode {
            Task { @MainActor in
                _ = await notif.requestAuthorization()
                await FallbackScheduler.shared.rescheduleAll(destinations,
                                                              globalEnabled: settings.globalFallbackEnabled)
            }
            return
        }
        guard count > 0, !UserDefaults.standard.bool(forKey: "notifRequested") else { return }
        Task { @MainActor in
            let granted = await notif.requestAuthorization()
            // ⚠️ 只在**拿到结果后**才记标记。
            // 旧代码在请求前就 set(true)：用户第一次点「不允许」后，
            // iOS 不会再弹窗，而 App 也因为标记已置而永远不再请求 ——
            // 用户彻底失去在 App 内授权通知的入口，只能自己去系统设置找。
            UserDefaults.standard.set(true, forKey: "notifRequested")
            if !granted {
                arrivalLog.error("Notification authorization denied; arrival banner and sound will not appear")
            }
            await FallbackScheduler.shared.rescheduleAll(destinations,
                                                          globalEnabled: settings.globalFallbackEnabled)
        }
    }

    private func reschedule() {
        guard !DebugFlags.skipNotifAuth else { return }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 150_000_000)
            requestNotificationIfNeeded(count: destinations.count)
            location.syncRegions(with: destinations)
            await FallbackScheduler.shared.rescheduleAll(destinations,
                                                          globalEnabled: settings.globalFallbackEnabled)
        }
    }
}
