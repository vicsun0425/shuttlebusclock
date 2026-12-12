import SwiftUI
import CoreLocation
import os

/// 行程协调器：把「位置变化 / 围栏事件 / 目的地变化」翻译成
/// 「状态推导 + Live Activity 更新 + 提醒触发」
///
/// 这层之前完全不存在，所以：
/// - 首页状态是硬编码的「守护中」，跟有没有地址无关
/// - 锁屏和灵动岛从来不会显示内容（Live Activity 没人启动）
///
/// 现在统一在这里处理，避免状态散落在各个 View 里。
@MainActor
final class TripCoordinator: ObservableObject {
    static let shared = TripCoordinator()

    private let arrivalLog = Logger(subsystem: "com.vic.xiaochai.guard", category: "arrival")

    /// 当前推导出的状态（无地址 → 待命中）
    @Published private(set) var state: MascotState = .ready

    /// 已触发过到达提醒的目的地
    @Published private(set) var arrivedIDs: Set<UUID> = []

    /// 用户已点「知道了」确认过的目的地（**仅本次进程内**）
    ///
    /// ⚠️ 必须有这个集合，否则确认后卡片会「复活」：
    /// 人还在围栏里，30 秒定时器下一次 refreshLiveActivity 时，
    /// phaseInfo 判成 `.approaching` → 又 start 一张「快到站」卡片。
    ///
    /// ⚠️ 但它**只能当快路径**：iOS 会因为后台定位、围栏事件、通知响应随时重启进程，
    /// 内存集合一丢就全部重新上膛。跨进程的门闩在 `AlertLatchStore`（落盘）。
    private var acknowledgedIDs: Set<UUID> = []

    /// 「已经离开过」的目的地集合 —— 只有离开过，再次进入才算一次真实到站。
    ///
    /// 背景（2026-12-01 用户反馈）：在家把「家」设为目的地，铃声+震动立刻同时响。
    /// 人一直在家，根本没有「到达」这个动作 —— 这是误报。
    /// 系统的地理围栏天然是「先离开再进入」才回调 didEnterRegion，所以围栏路径没问题；
    /// 缺的是**前台补偿**的边沿判断：它只看「当前距离 ≤ 到达半径」，
    /// 刚设完目的地距离≈0，于是立刻判定到站。这里补上这道门闩：
    /// - 距离 > 离开半径（真的走出了目的地）→ 标记 departed
    /// - 触发到站提醒后 → 清除，等下次离开再武装
    private var departedIDs: Set<UUID> = []

    /// 本趟接近已触发过「快到站持续震动」的目的地（**仅本次进程内**）
    ///
    /// 跨进程的持久门闩见 `AlertLatchStore`；这里是快路径，避免每次都读 UserDefaults。
    private var approachingAlertedIDs: Set<UUID> = []

    private var destinations: [Destination] = []

    /// 关怀模式开关（与易读模式同一个）：决定锁屏卡片和手表用哪套大字布局。
    /// 读单例而非捕获，切换模式后下一次刷新立即生效。
    private var careMode: Bool { AppSettings.shared.readabilityMode }

    private var timer: Timer?
    /// 时段结束定时器：到点精确结束 Live Activity
    ///
    /// 为什么不能只靠 30 秒轮询：App 退到后台后 Timer 会被挂起，
    /// 时段过了 Live Activity 还挂在锁屏上，直到用户下次打开 App 才清掉。
    /// 用一个「算准剩余时间」的定时器，到点就能立刻结束。
    private var windowEndTimer: Timer?

    /// 连续「远离」计数（目的地 id → 连续超阈值的次数）
    ///
    /// ⚠️ 为什么需要计数，**不能凭单次定位就判定离开**：
    /// 一条漂移的 GPS 信号（室内、隧道、车库、高楼间）就能让距离瞬间跳到几公里外。
    /// 单次超阈值就解除门闩，用户明明在原地，门闩却被反复打开/关闭，
    /// 表现就是「莫名其妙又响一次」。必须是**连续 N 次**都远离才算真的离开。
    private var farReadingCounts: [UUID: Int] = [:]

    /// 判定「真的离开了」所需的连续远离次数
    ///
    /// 3 次 ≈ 15~30 秒（取决于定位更新频率）——
    /// 足够滤掉单条漂移，又不会让"我真走了"迟迟不重置。
    private static let farReadingThreshold = 3

    private init() {}

    // MARK: - 接入

    /// 开始监听。destinations 变化时调用 refreshDestinations
    func attach(destinations: [Destination]) {
        self.destinations = destinations
        syncArmedStates()
        refreshState()
        refreshLiveActivity()
        startTimerIfNeeded()
    }

    /// 同步每个目的地的「必须先离开过」状态（**持久化**，跨进程重启有效）
    ///
    /// 🔴 2026-12-09：这条规则原来只存在内存 Set 里，进程被系统重启就全丢。
    /// 现在落盘：目的地第一次被看到时按当前距离判定一次，
    /// 之后只有 `updateDepartedStates` 认定「真的离开了」才解除。
    private func syncArmedStates() {
        let loc = LocationService.shared.currentLocation
        for dest in destinations where dest.isEnabled && dest.isConfigured {
            if AlertLatchStore.isKnown(dest.id) {
                // 已知目的地：按落盘状态恢复内存镜像
                if !AlertLatchStore.needsDeparture(dest.id) {
                    departedIDs.insert(dest.id)
                }
                continue
            }
            // 第一次见到这个目的地（新建 / 刚装 App）：
            // 人就在强提醒范围内 → 必须先真的离开一次，否则「在家设家」会立刻响
            AlertLatchStore.markKnown(dest.id)
            var inside = false
            if let loc {
                let km = loc.distance(from: CLLocation(latitude: dest.latitude,
                                                       longitude: dest.longitude)) / 1000.0
                inside = km <= dest.strongKm
            }
            AlertLatchStore.setNeedsDeparture(dest.id, inside)
            if !inside { departedIDs.insert(dest.id) }
            arrivalLog.info("目的地「\(dest.name, privacy: .public)」首次登记：需先离开=\(inside, privacy: .public)")
        }
    }

    /// 位置更新时调用
    func locationDidUpdate(_ location: CLLocation?) {
        refreshState()
        refreshLiveActivity()
    }

    /// 围栏进入：更新阶段文案
    ///
    /// 🔴 **2026-12-09 修复（重复提醒的直接根因）**
    /// 这里原来会 `acknowledgedIDs.remove(id)` + `approachingAlertedIDs.remove(id)`，
    /// 注释写的是「新一趟接近，允许再次触发」。
    /// 但**围栏半径就等于强提醒半径**（`LocationService.syncRegions` 用 strongKm），
    /// 「进入围栏」和「快到站」是**同一趟行程的同一个时刻**，
    /// 清理门闩 = 用户刚点完「知道了」，围栏事件一到就重新上膛 → 立刻又响一次。
    ///
    /// 现在这里**只更新状态**，门闩一律由「真的离开了」（`markDeparted`）解除。
    func didEnterDestination(_ id: UUID) {
        arrivedIDs.insert(id)
        // ⚠️ 不要在这里清 departedIDs —— 「离开过」是本趟的既定事实，
        // 进入只是消费它；下一趟的重新上膛由 markDeparted 负责。
        farReadingCounts[id] = 0
        refreshStateOnly()
        refreshLiveActivity()
    }

    /// 围栏退出：回到「守护中」，同时给下一次到站「上膛」
    func didExitDestination(_ id: UUID) {
        markDeparted(id)
        refreshStateOnly()
        refreshLiveActivity()
    }

    /// 标记「真的离开了这个目的地」—— 所有重武装逻辑的唯一入口
    ///
    /// 「单次提醒」的今日门闩**故意不动**：今天已经响过一次就锁到明天，
    /// 离开再回来也不该再响（这正是「单次提醒」文案承诺的行为）。
    private func markDeparted(_ id: UUID) {
        arrivedIDs.remove(id)
        departedIDs.insert(id)
        acknowledgedIDs.remove(id)
        approachingAlertedIDs.remove(id)
        farReadingCounts[id] = 0
        // 落盘：解除「必须先离开过」+ 解除「本趟已提醒」
        // 「每次到站」的本趟门闩在这里解除 —— 用户真的走了，回来可以再响
        AlertLatchStore.setNeedsDeparture(id, false)
        AlertLatchStore.clearCurrentVisit(id)
    }

    /// 确认到站：一次收尾做全，手机和手表两条链路都走这里
    ///
    /// ⚠️ 之前「知道了」只做了 `PersistentAlertService.stop() + dismiss()`，
    /// 漏了锁屏 Live Activity、手表、待发通知、兜底通知，导致
    /// 「点了 Got it 还是提示」「划掉 App 还在响」。
    /// 这里把五件事收在一处：
    /// 1. 停持续闹铃与震动（手机 + 手表）
    /// 2. 关掉手机全屏提醒页
    /// 3. 撤销该目的地所有待发/已送达通知 + 当天兜底
    /// 4. 结束锁屏 Live Activity
    /// 5. 落盘门闩，让 30 秒定时器 / 进程重启都不会把它再拉回来
    ///
    /// - Parameters:
    ///   - destinationID: 目的地 id；nil 表示「全部收尾」
    ///   - suppressToday: 强制指定「今天不再响」。冷启动点通知时协调器还没 attach，
    ///     拿不到目的地对象，只能由通知 userInfo 里的 `repeatAlert` 传进来。
    ///   - clearActiveAlert: 是否立刻把全屏提醒页置 nil。
    ///     ⚠️ 全屏页正在展示时**必须传 false** —— 先 dismiss、下一拍再清，
    ///     否则 SwiftUI 拆 cover 的过程中会崩（EXC_BREAKPOINT）。
    func acknowledgeArrival(destinationID: UUID?,
                            suppressToday: Bool? = nil,
                            clearActiveAlert: Bool = true) {
        PersistentAlertService.shared.stop()
        if clearActiveAlert {
            NotificationService.shared.activeAlert = nil
        }

        if let id = destinationID {
            applyAcknowledge(for: id, suppressToday: suppressToday)
        } else {
            // 拿不到 id（兜底通知 / 手表回执缺 id）：把所有已知目的地都收尾
            let ids = Set(destinations.map(\.id))
                .union(arrivedIDs)
                .union(acknowledgedIDs)
                .union(approachingAlertedIDs)
            for id in ids {
                applyAcknowledge(for: id, suppressToday: suppressToday)
            }
        }

        LiveActivityManager.shared.end()
        WatchConnector.shared.sendNoTrip()

        refreshStateOnly()
        // ⚠️ 这里**不再调 refreshLiveActivity()**：
        // 若用户守护多个目的地，确认其中一个后再刷新，会立刻把另一个的卡片
        // start 起来，违背「点知道了 → 锁屏/手表清空」的预期。
    }

    /// 单个目的地的确认收尾
    private func applyAcknowledge(for id: UUID, suppressToday: Bool?) {
        acknowledgedIDs.insert(id)
        arrivedIDs.remove(id)
        // 🔴 门闩必须**保持上膛**，绝不能 remove：
        // 旧代码在这里 remove(approachingAlertedIDs)，didEnterDestination 里又 remove 一次，
        // 两处叠加 = 点完 Got it 立刻又能重新触发。
        approachingAlertedIDs.insert(id)

        let dest = destinations.first { $0.id == id }
        let isSingle = suppressToday ?? (dest.map { !$0.repeatAlert } ?? false)
        if isSingle {
            AlertLatchStore.markAlertedToday(id)
        }
        AlertLatchStore.markAlertedCurrentVisit(id)

        // 持久化「用户已确认到站」（当天有效），用于状态推导。
        // ⚠️ 不再要求 id 必须出现在 destinations 里：冷启动点通知时协调器还没 attach，
        // destinations 是空的，用 knownIDs 过滤会把这次确认直接丢掉。
        // 测试用的随机 id 只会落一个孤立 key，不影响任何真实目的地。
        ArrivalConfirmationStore.markConfirmed(id)

        // 撤销这个目的地所有待发/已送达的即时通知与稍后提醒
        NotificationService.shared.cancelAlerts(for: id)
        // 撤销当天兜底并打上「今天已到站」—— 否则过一会儿兜底还会再响一次，
        // 而且 App 被划掉后系统级调度照样会触发。
        FallbackScheduler.shared.cancelFallback(for: id)
    }

    /// 暂停当前提醒（**不确认到站**）
    ///
    /// 用于「用户点开通知 / 点锁屏卡片进 App 看一眼」：
    /// 手机和手表都先停，但门闩不动、Live Activity 保留，
    /// 用户在整屏页上点「知道了」才走真正的确认。
    func suspendAlert() {
        PersistentAlertService.shared.stop()
        WatchConnector.shared.sendNoTrip()
    }

    /// 稍后提醒：停掉当前循环闹铃 + 手表，5 分钟后由新通知再响
    ///
    /// ⚠️ 不调 `acknowledgeArrival` —— 用户没确认到站，只是延后。
    /// 门闩保持上膛（`approachingAlertedIDs` / `AlertLatchStore` 都不动），
    /// 所以这 5 分钟内不会被 30 秒定时器重新拉起来再响一次。
    /// - Parameter clearActiveAlert: 是否立刻把全屏提醒页置 nil。
    ///   ⚠️ 整屏页正在展示时**必须传 false**（先 dismiss、下一拍再清），
    ///   否则 SwiftUI 拆 cover 的过程中会崩（EXC_BREAKPOINT / SIGTRAP）。
    func snoozeArrival(destinationID: UUID?, name: String, distanceKm: Double,
                       repeatAlert: Bool = true, clearActiveAlert: Bool = true) {
        PersistentAlertService.shared.stop()
        if clearActiveAlert {
            NotificationService.shared.activeAlert = nil
        }
        if let id = destinationID {
            NotificationService.shared.cancelAlerts(for: id)
            NotificationService.shared.scheduleSnooze(name: name,
                                                      distanceKm: distanceKm,
                                                      destinationID: id,
                                                      repeatAlert: repeatAlert)
        }
        WatchConnector.shared.sendNoTrip()
    }

    // MARK: - 内部

    /// 重新推导状态（**会**顺带检查「到达补偿」）
    func refreshState() {
        updateDepartedStates()
        refreshStateOnly()
        checkArrivalFallback()
    }

    /// 「真的离开了」的判定半径
    ///
    /// ⚠️ 必须比强提醒半径**大出一截**（滞回 / hysteresis）：
    /// 如果离开和进入用同一个阈值，GPS 在边界上抖一下就会
    /// 「离开→进入→离开→进入」反复横跳，提醒会被反复重新上膛。
    private func departureRadius(for dest: Destination) -> Double {
        max(dest.strongKm + 0.3, dest.strongKm * 1.25)
    }

    /// 根据当前位置更新「已离开目的地」状态（每次状态刷新都跑）
    ///
    /// 连续 N 次都在离开半径之外才认定离开 —— 单条漂移定位不算数。
    /// 认定离开时一并解除「本趟门闩」和「已确认」状态。
    private func updateDepartedStates() {
        guard let location = LocationService.shared.currentLocation else { return }
        // ⚠️ **位置数据太旧 → 不判定**。
        // App 启动瞬间可能拿到的是几分钟前的旧坐标（比如后台唤醒时的缓存位置），
        // 用旧位置算距离会得到完全错误的结论，把明明还有效的门闩误清掉。
        if let updatedAt = LocationService.shared.locationUpdatedAt,
           Date().timeIntervalSince(updatedAt) > 300 {
            return
        }
        for dest in destinations where dest.isEnabled && dest.isConfigured {
            let km = location.distance(from: CLLocation(latitude: dest.latitude,
                                                       longitude: dest.longitude)) / 1000.0
            if km > departureRadius(for: dest) {
                let n = (farReadingCounts[dest.id] ?? 0) + 1
                farReadingCounts[dest.id] = n
                if n >= Self.farReadingThreshold {
                    let wasDeparted = departedIDs.contains(dest.id)
                    markDeparted(dest.id)
                    // 状态用的「已确认」也作废（用户真的走了），首页回到「守护中」。
                    // 「单次提醒」靠 AlertLatchStore 的今日门闩继续抑制，不会再响。
                    ArrivalConfirmation.clear(dest.id)
                    farReadingCounts[dest.id] = 0
                    if !wasDeparted {
                        arrivalLog.info("已连续 \(n, privacy: .public) 次远离「\(dest.name, privacy: .public)」\(km, privacy: .public)km，解除本趟门闩")
                    }
                }
            } else {
                // 又靠近了 → 计数清零（连续性成立）
                farReadingCounts[dest.id] = 0
            }
        }
    }

    /// 只重新推导状态，**不**触发「到达补偿」
    ///
    /// 定时器用它：定时器是**周期性**跑的，如果每次都跑 `checkArrivalFallback()`，
    /// 语义上等于「每 30 秒试一次要不要响铃」——
    /// 把"刷新"和"触发提醒"混在一起很脆弱：
    /// 将来任何人在 `refreshState` 里加逻辑，都可能意外触发响铃。
    func refreshStateOnly() {
        state = TripStateResolver.resolve(
            destinations: destinations,
            currentLocation: LocationService.shared.currentLocation,
            arrivedIDs: arrivedIDs,
            recentDisplacementsMeters: LocationService.shared.recentDisplacementsMeters,
            confirmedIDs: confirmedDestinationIDs())
    }

    /// 当前**持久化确认**过的目的地 ID（当天有效，且排除测试用的随机 id）
    private func confirmedDestinationIDs() -> Set<UUID> {
        let known = Set(destinations.map(\.id))
        let result = Set(destinations.filter {
            ArrivalConfirmation.isConfirmed($0.id, knownIDs: known)
        }.map(\.id))
        #if DEBUG
        arrivalLog.info("已确认目的地集合=\(result.count, privacy: .public) 个（候选 \(known.count, privacy: .public)）")
        #endif
        return result
    }

    /// 重置「远离计数」（**仅 Debug 注入模拟位置时用**）
    ///
    /// 注入假位置后，之前基于真实定位累积的计数没有意义 —— 要重新开始数。
    func resetFarTracking() {
        farReadingCounts.removeAll()
    }

    /// 强制把目的地标记为「已离开过」（**仅 Debug / UI 测试用**）
    ///
    /// 测试用 `-mockDistanceKm` 直接把位置注入到目的地旁，跳过了真实的「离开」过程；
    /// 若不显式上膛，新的边沿判断会把到站补偿拦下来，导致既有到站流程测试全部失效。
    /// Release 构建里没有调用点，不影响线上行为。
    func armDestinationForTesting(_ id: UUID) {
        departedIDs.insert(id)
        AlertLatchStore.setNeedsDeparture(id, false)
    }

    /// **到达补偿**：进入到达半径但围栏事件没来时，前台主动补上状态。
    ///
    /// ## 为什么需要
    ///
    /// 状态判定改成**纯距离**后（`TripStateResolver`），会出现一个断层：
    /// 用户走进到达半径 → 状态立刻变「已到达」，但**围栏事件**（`didEnterRegion`）
    /// 是异步的，后台甚至可能因系统资源不足而不送达 —
    /// 结果就是「显示已到达，但状态一直不更新」。
    ///
    /// ## 触发条件
    ///
    /// 1. 距离 ≤ 到达半径
    /// 2. 在提醒时段内（与围栏回调**完全同一套口径**）
    /// 3. **这个目的地之前真的离开过**（`departedIDs` 里有）——
    ///    刚添加时人就在目的地（在家设「家」），距离≈0 但那是「本来就在」，
    ///    不是「到达」，绝不能算到站。与围栏「先离开再进入」的语义对齐。
    ///
    /// ## 提醒方式（2026-12-02）
    /// 提醒已在「快到站」档由 `refreshLiveActivity` 发出，
    /// 这里**只更新状态**，绝不 fireArrivalAlert / sendArrival / start，避免到了重复响。
    func checkArrivalFallback() {
        guard let location = LocationService.shared.currentLocation else { return }
        // 已经触发过的 → 交给围栏事件，不重复
        guard let dest = destinations.first(where: {
            $0.isEnabled && $0.isConfigured &&
            // 必须先离开过，刚设完不算到达（用落盘标记，跨进程重启有效）
            !AlertLatchStore.needsDeparture($0.id) &&
            !arrivedIDs.contains($0.id) &&
            !acknowledgedIDs.contains($0.id)
        }) else { return }

        let dist = location.distance(from: CLLocation(latitude: dest.latitude,
                                                      longitude: dest.longitude)) / 1000.0
        guard dist <= TripStateResolver.arrivalRadius(for: dest) else { return }
        // 时段外不更新 —— 与围栏回调口径一致
        guard LocationService.isWithinWindow(dest) else { return }

        arrivalLog.info("到达补偿触发：\(dest.name, privacy: .public) 距 \(dist, privacy: .public)km（围栏事件未送达）")
        didEnterDestination(dest.id)
    }

    /// 同步 Live Activity 的存在与内容
    private func refreshLiveActivity() {
        let manager = LiveActivityManager.shared

        // ⚠️ **只在提醒时段内的目的地**才启动 Live Activity。
        //
        // 用户设了 7:00–9:00 的通勤时段，上午 10 点不该还看到锁屏上的距离卡片。
        // 时段判断复用 `LocationService.isWithinWindow`（围栏回调也用它），
        // 保证「锁屏显示」和「到站响铃」的时段口径完全一致。
        let enabled = destinations.filter {
            $0.isEnabled && $0.isConfigured &&
            LocationService.isWithinWindow($0) &&
            // 用户已确认过这次到站 → 不再显示锁屏/手表内容。
            // ⚠️ 这里**不需要**考虑持久化的「今日确认」：
            // 持久确认的语义是「状态显示为已到达、当天不再响铃」，
            // 而**锁屏卡片恰恰应该在到站后消失**（用户已经处理完了）。
            !acknowledgedIDs.contains($0.id)
        }

        // 没有处于提醒时段的目的地 → 结束 Live Activity（锁屏立刻清掉）
        guard !enabled.isEmpty else {
            manager.end()
            // 也要通知手表清空行程屏，否则手表会一直挂着上一次的旧距离
            WatchConnector.shared.sendNoTrip()
            return
        }

        // 找最近的目的地
        let loc = LocationService.shared.currentLocation
        let nearest = enabled
            .map { dest -> (Destination, Double?) in
                guard let loc else { return (dest, nil) }
                let d = loc.distance(from: CLLocation(latitude: dest.latitude,
                                                      longitude: dest.longitude)) / 1000.0
                return (dest, d)
            }
            .min { ($0.1 ?? .infinity) < ($1.1 ?? .infinity) }

        guard let (dest, km) = nearest else { return }
        let distance = km ?? dest.strongKm
        let (phase, kind, pose) = phaseInfo(for: dest, distanceKm: distance)

        // ⭐ 快到站（第 3 档）就启动两端持续提醒 —— 用户明确要求：
        // 「快到」时手机 + 手表一起持续震动，点任意一端「知道了」两端同停；
        // 真到了（第 4 档）不再另发通知，因为那时人已经下车了。
        //
        // 🔴 **2026-12-09 修复**：`shouldStartAlert` 现在是**唯一**的触发判据，
        // 它同时检查「真的离开过」「本进程已确认」「落盘门闩（今日/本趟）」。
        // 旧代码只看内存里的 `approachingAlertedIDs`，进程一重启就重新上膛，
        // 这是「选了单次还是重复响」「点了 Got it 还是弹」的直接原因。
        if kind == .approaching,
           !approachingAlertedIDs.contains(dest.id),
           shouldStartAlert(for: dest) {
            approachingAlertedIDs.insert(dest.id)
            startContinuousAlert(for: dest)
        }

        // 进度：距离越近进度越高。用 strongKm（强提醒距离）做归一化基准，
        // 这样「进入强提醒范围」时进度恰好到 1。
        let strong = max(dest.strongKm, 0.1)
        let progress = min(max(1.0 - (distance - strong) / strong, 0.02), 1.0)

        // 副文案：说明「还剩多远」/「柴犬在干嘛」
        let subtitle: String
        switch kind {
        case .arrived:
            subtitle = L("live.sub.arrived")
        case .approaching:
            subtitle = L("live.sub.approaching")
        case .riding:
            let remain = max(distance - strong, 0)
            subtitle = remain > 0.05
                ? String(format: L("live.sub.remaining"), String(format: "%.1f", remain))
                : L("live.sub.riding")
        }

        // 锁屏按钮所需的 id 与文案由主 App 算好传进 ContentState：
        // Widget 扩展读不到主 App 单例，也无法本地化，按钮参数只能这样带过去。
        let destinationID = dest.id.uuidString
        let gotItLabel = careMode ? L("care.gotIt") : L("watch.gotIt")
        let snoozeLabel = careMode ? L("care.later") : L("alarm.snooze")
        let care = careMode
        if manager.isActive {
            manager.update(distanceKm: distance, phase: phase, phaseKind: kind, pose: pose,
                           progress: progress, subtitle: subtitle,
                           destinationID: destinationID,
                           gotItLabel: gotItLabel, snoozeLabel: snoozeLabel,
                           careMode: care)
        } else {
            manager.start(destinationName: dest.name, distanceKm: distance,
                          phase: phase, phaseKind: kind, pose: pose,
                          progress: progress, subtitle: subtitle,
                          destinationID: destinationID,
                          gotItLabel: gotItLabel, snoozeLabel: snoozeLabel,
                          careMode: care)
        }

        // 同步行程状态到手表：让手表也能显示实时距离
        // （之前只有到站那一刻才发一次，手表等待期间只能显示「Hachi在打盹」）
        WatchConnector.shared.sendTripStatus(name: dest.name,
                                              distanceKm: distance,
                                              phase: phase,
                                              destinationID: dest.id,
                                              careMode: care)

        // 时段结束的那一刻，精确结束 Live Activity
        scheduleWindowEndTimer(for: enabled)
    }

    /// 本次是否允许触发「快到站」提醒 —— 所有抑制条件收在一处
    private func shouldStartAlert(for dest: Destination) -> Bool {
        // 刚设完目的地人就在范围内 → 不是「到达」，必须先真的离开过。
        // ⚠️ 用**落盘**标记判断：内存 Set 在进程重启后是空的，
        // 只看它的话行程中途被系统重启 App 就再也收不到提醒。
        guard !AlertLatchStore.needsDeparture(dest.id) else { return false }
        // 本进程内已确认 → 不响
        guard !acknowledgedIDs.contains(dest.id) else { return false }
        // 落盘门闩：单次看「今日」，每次到站看「本趟」
        return !ArrivalConfirmation.shouldSuppressAlert(for: dest)
    }

    /// 快到站时启动「两端持续提醒」：手机震动+铃声，手表持续震动。
    ///
    /// 与旧的到站触发（didEnterDestination / checkArrivalFallback）分开：
    /// 用户要的是**快到站**就响，而不是到了才响。这里由 refreshLiveActivity
    /// 的阶段判定驱动（距离 ≤ strongKm），每趟接近只调一次。
    private func startContinuousAlert(for dest: Destination) {
        arrivalLog.info("快到站持续提醒触发：\(dest.name, privacy: .public)")

        // ⭐ 门闩在**触发那一刻**就落盘 —— 绝不能等用户点「知道了」。
        // 用户可能直接划掉通知、上划掉 App，那样永远不会点「知道了」，
        // 门闩等于没上过，下次进程重启立刻又响一次。
        if dest.repeatAlert {
            AlertLatchStore.markAlertedCurrentVisit(dest.id)
        } else {
            AlertLatchStore.markAlertedToday(dest.id)
        }
        // 单次模式也顺手打上本趟门闩：同一趟内即使进程重启也不会再响
        AlertLatchStore.markAlertedCurrentVisit(dest.id)

        // 今天已经响过了 → 当天的兜底通知必须撤掉，
        // 否则过一会儿（或 App 被划掉之后）系统还会再响一次。
        FallbackScheduler.shared.cancelFallback(for: dest.id)

        // 手机：本地通知横幅（锁屏也能看到）+ 持续震动铃声
        NotificationService.shared.fireArrivalAlert(
            name: dest.name, distanceKm: dest.strongKm,
            destinationID: dest.id, repeatAlert: dest.repeatAlert)
        PersistentAlertService.shared.start(
            destinationName: dest.name,
            vibrationStrength: AppSettings.shared.vibrationStrength,
            soundEnabled: AppSettings.shared.soundAssist)

        // 手表：发 arrival → WatchReceiver.startContinuousHaptic() 持续震动
        WatchConnector.shared.sendArrival(name: dest.name,
                                          distanceKm: dest.strongKm,
                                          destinationID: dest.id,
                                          careMode: careMode)
    }

    /// 安排一个「时段结束就结束 Live Activity」的定时器
    ///
    /// 只保留**最早**结束的那个 —— 其他目的地（不同目的地可能有不同时段）
    /// 到点后由下一次 refreshLiveActivity 处理。
    private func scheduleWindowEndTimer(for enabled: [Destination]) {
        windowEndTimer?.invalidate()
        windowEndTimer = nil

        // 没开时段限制的目的地 → Live Activity 应该一直留着，不设结束定时器
        let unlimited = enabled.contains { !$0.windowEnabled }
        if unlimited { return }

        let cal = Calendar.current
        let now = Date()
        let nowComponents = cal.dateComponents([.hour, .minute], from: now)
        let nowMin = (nowComponents.hour ?? 0) * 60 + (nowComponents.minute ?? 0)

        // 找出所有时段里「今天还没结束」的最早结束时间
        var earliestEnd: Int?
        for dest in enabled {
            let end = cal.dateComponents([.hour, .minute], from: dest.windowEnd)
            let endMin = (end.hour ?? 0) * 60 + (end.minute ?? 0)
            // 跨零点的时段（如 22:00–6:00）：结束时间在「第二天凌晨」，
            // 用「比当前晚」来判断，结束分钟小于开始分钟时按次日算。
            let start = cal.dateComponents([.hour, .minute], from: dest.windowStart)
            let startMin = (start.hour ?? 0) * 60 + (start.minute ?? 0)
            let effectiveEnd = (endMin < startMin && nowMin < endMin) ? endMin + 24 * 60 : endMin
            if effectiveEnd > nowMin {
                earliestEnd = min(earliestEnd ?? effectiveEnd, effectiveEnd)
            }
        }

        guard let endMin = earliestEnd else { return }
        let seconds = max(endMin - nowMin, 1) * 60
        // 最多等 24 小时
        let capped = min(seconds, 24 * 3600)

        windowEndTimer = Timer.scheduledTimer(withTimeInterval: TimeInterval(capped), repeats: false) {
            [weak self] _ in
            Task { @MainActor in
                self?.refreshLiveActivity()
            }
        }
    }

    /// 阶段：文案 + 枚举（枚举给 Widget 选图标用）
    private func phaseInfo(for dest: Destination, distanceKm: Double)
        -> (String, DistanceActivityAttributes.ContentState.PhaseKind,
            DistanceActivityAttributes.ContentState.Pose) {
        // ⚠️ **与 `TripStateResolver` 用完全相同的判定口径**（纯距离），
        // 否则会出现「App 首页显示已到达、锁屏卡片还写快到站」的割裂。
        //
        // 「已到达」= 距离够近 **且 已停下**（连续几次定位位移都很小）。
        let stopped = TripStateResolver.isStationary(
            recentDisplacementsMeters: LocationService.shared.recentDisplacementsMeters)
        if distanceKm <= TripStateResolver.arrivalRadius(for: dest) && stopped {
            return (L("badge.arrived"), .arrived, .arrived)
        }
        if distanceKm <= dest.strongKm {
            return (L("badge.approaching"), .approaching, .alert)
        }
        return (L("badge.riding"), .riding, .riding)
    }

    /// App 在前台时定时刷新距离（后台不刷新，靠围栏事件驱动）
    private func startTimerIfNeeded() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            Task { @MainActor in
                // ⚠️ **必须也刷状态**，不能只刷 LiveActivity。
                //
                // 原来这里只调 `refreshLiveActivity()`，而状态推导与
                // 「离开判定 / 门闩解除」都在状态刷新里 ——
                // 意味着：用户**停在原地不动**时（定位不再更新），
                // 状态不会刷新、门闩也不会被正确解除。
                //
                // 定时器**不调** `refreshState()`（它会顺带做到达补偿，
                // 周期性触发提醒语义不对），而是显式跑「离开判定 + 纯状态刷新」。
                self?.updateDepartedStates()
                self?.refreshStateOnly()
                self?.refreshLiveActivity()
            }
        }
    }
}
