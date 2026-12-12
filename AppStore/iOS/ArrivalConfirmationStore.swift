import Foundation

/// 「用户已确认到站」的持久化记录
///
/// ## 为什么需要
///
/// 用户点「知道了」= **亲口确认"我到了"** —— 这是比任何传感器推断都强的信号。
/// 位置判断只是"猜"，用户确认是"事实"。
///
/// 但 `TripCoordinator.acknowledgedIDs` 是**内存里的 Set**：
/// - App 重启就丢 → 用户到站后关掉 App（很常见），明天打开完全不知道"我昨天到过"
/// - 「立即测试」按钮用的是**随机 UUID**（`fireTestAlert` 里 `destinationID: UUID()`），
///   点 Got it 会往集合里塞一个**查无此人的 id** → 污染状态
///
/// 所以这里单独做一个**持久化 + 按天 + 排除测试 id** 的存储。
///
/// ## 语义（2026-11-30 用户确认）
///
/// 1. **当天有效，次日自动重置** —— 每天的通勤是独立的
/// 2. **「离开太远」用强提醒半径（strongKm）重置** —— 出楼走两步不重置，
///    真的离开目的地（跨了 1km）才重置
/// 3. **确认后当天不再响铃** —— 已经确认过就不该再吵用户
enum ArrivalConfirmationStore {

    private static let prefix = "busalarm.arrivalconf."

    /// 存储键：记录「某个目的地在哪一天被确认过」
    private static func key(for id: UUID) -> String {
        "\(prefix)\(id.uuidString)"
    }

    /// 今天的日期标识（与 `FallbackScheduler.dayKey` 同格式）
    ///
    /// ⚠️ 必须是 internal：`AlertLatchStore` 的「今天已提醒」门闩要用同一套口径，
    /// 两边日期算法一旦分叉就会出现「一边说明天到了、另一边说还是今天」。
    static func todayKey() -> String {
        let cal = Calendar.current
        let comps = cal.dateComponents([.year, .month, .day], from: Date())
        return String(format: "%04d%02d%02d", comps.year ?? 0, comps.month ?? 0, comps.day ?? 0)
    }

    /// **是否是「立即测试」用的随机 id**
    ///
    /// `fireTestAlert` 用 `UUID()` 造了一个不存在的目的地 id，
    /// 这种确认**不能**参与状态判定（否则测试会污染真实状态）。
    ///
    /// 识别方式：真实目的地 id 一定存在于 App 的目的地列表里，
    /// 而测试 id 不存在 —— 所以由调用方传入「真实 id 集合」来判断。
    /// 这里只负责存取，判断交给 `ArrivalConfirmation`。
    static func isConfirmedToday(_ id: UUID) -> Bool {
        UserDefaults.standard.string(forKey: key(for: id)) == todayKey()
    }

    /// 记录「用户已确认到站」（今天）
    static func markConfirmed(_ id: UUID) {
        UserDefaults.standard.set(todayKey(), forKey: key(for: id))
    }

    /// 清除某个目的地的确认记录（用户离开太远时用）
    static func clear(_ id: UUID) {
        UserDefaults.standard.removeObject(forKey: key(for: id))
    }

    /// 清除全部（设置页「重置」或 App 重置时用）
    static func clearAll() {
        for k in UserDefaults.standard.dictionaryRepresentation().keys where k.hasPrefix(prefix) {
            UserDefaults.standard.removeObject(forKey: k)
        }
    }
}

/// **提醒门闩存储** —— 决定「这一次到底该不该再响」
///
/// ## 为什么必须有它（2026-12-09 用户实测反馈）
///
/// 线上版本出现三个现象：
/// 1. 选了「单次提醒」还是重复响；
/// 2. 点了「知道了」还是弹；
/// 3. 上划掉 App 还在响。
///
/// 共同根因是**所有门闩都只在内存里**（`TripCoordinator.approachingAlertedIDs` /
/// `acknowledgedIDs`），而 iOS 会因为后台定位、围栏事件、通知响应随时**重启 App 进程**。
/// 进程一重启，门闩全丢 → 距离还在强提醒半径内 → 立刻又触发一次。
///
/// 所以门闩必须**落盘**，而且要分两种语义：
///
/// - **今日门闩**（`hasAlertedToday`）：「单次提醒」用。
///   语义 = **今天只提醒一次**，一旦触发就锁死到次日，
///   离开再回来、App 重启、划掉 App 都不会再响。
///   ⚠️ 关键点：**在「触发那一刻」就要落盘**，不能等用户点「知道了」。
///   用户可能直接划掉通知、上划掉 App —— 那样就永远不会点「知道了」，
///   等于门闩从来没上过。
///
/// - **本趟门闩**（`hasAlertedCurrentVisit`）：「每次到站」用。
///   语义 = **同一趟行程只提醒一次**，用户真的离开（连续多次定位都在
///   离开半径之外）后自动解除，回来可以再响。
///   带 12 小时兜底过期：防止用户强退 App 后一直没再打开，
///   门闩永久锁死导致以后再也不响。
enum AlertLatchStore {

    private static let dailyPrefix = "busalarm.alertedtoday."
    private static let visitPrefix = "busalarm.alertedvisit."

    /// 「本趟门闩」的最长有效期。
    ///
    /// 正常情况下由 `TripCoordinator` 在检测到「真的离开了」时主动清除；
    /// 这个过期只是兜底 —— 用户强退 App 后 iOS 不再回调围栏，
    /// 不加过期的话门闩会永久锁死，「每次到站」就退化成「永远不响」。
    private static let visitExpiry: TimeInterval = 12 * 3600

    // MARK: - 今日门闩（单次提醒）

    static func hasAlertedToday(_ id: UUID) -> Bool {
        UserDefaults.standard.string(forKey: dailyPrefix + id.uuidString)
            == ArrivalConfirmationStore.todayKey()
    }

    static func markAlertedToday(_ id: UUID) {
        UserDefaults.standard.set(ArrivalConfirmationStore.todayKey(),
                                  forKey: dailyPrefix + id.uuidString)
    }

    static func clearAlertedToday(_ id: UUID) {
        UserDefaults.standard.removeObject(forKey: dailyPrefix + id.uuidString)
    }

    // MARK: - 本趟门闩（每次到站）

    static func hasAlertedCurrentVisit(_ id: UUID) -> Bool {
        guard let stamp = UserDefaults.standard.object(forKey: visitPrefix + id.uuidString) as? Double
        else { return false }
        return Date().timeIntervalSince1970 - stamp < visitExpiry
    }

    static func markAlertedCurrentVisit(_ id: UUID) {
        UserDefaults.standard.set(Date().timeIntervalSince1970,
                                  forKey: visitPrefix + id.uuidString)
    }

    static func clearCurrentVisit(_ id: UUID) {
        UserDefaults.standard.removeObject(forKey: visitPrefix + id.uuidString)
    }

    // MARK: - 「必须先离开过」标记
    //
    // 🔴 **为什么必须落盘（2026-12-09）**
    //
    // 「刚设完目的地、人就在范围内 → 不算到达，不能响」这条规则原本靠
    // `TripCoordinator.departedIDs` 这个**内存 Set** 实现。
    // 但 iOS 会因为后台定位、围栏事件、通知响应随时**重启 App 进程** ——
    // 进程一重启 Set 就空了，于是：
    // - 要么规则失效（人站在原地也响）；
    // - 要么（加上「必须先离开过」判断后）**整个行程中途再也收不到提醒**。
    //
    // 所以改成落盘：每个目的地第一次被看到时判定一次「是否需要先离开」，
    // 之后只有「真的离开了」（连续多次定位在离开半径外）才解除。

    private static let knownPrefix = "busalarm.dest.known."
    private static let needsDeparturePrefix = "busalarm.dest.needsdeparture."

    /// 这个目的地是否已经被协调器「见过」（用于判断是不是新建的）
    static func isKnown(_ id: UUID) -> Bool {
        UserDefaults.standard.bool(forKey: knownPrefix + id.uuidString)
    }

    static func markKnown(_ id: UUID) {
        UserDefaults.standard.set(true, forKey: knownPrefix + id.uuidString)
    }

    /// 是否「必须先真的离开一次才允许提醒」
    static func needsDeparture(_ id: UUID) -> Bool {
        UserDefaults.standard.bool(forKey: needsDeparturePrefix + id.uuidString)
    }

    static func setNeedsDeparture(_ id: UUID, _ value: Bool) {
        UserDefaults.standard.set(value, forKey: needsDeparturePrefix + id.uuidString)
    }

    /// 目的地被删除时清掉它的所有门闩，避免 id 复用 / 残留键堆积
    static func forget(_ id: UUID) {
        let u = UserDefaults.standard
        u.removeObject(forKey: dailyPrefix + id.uuidString)
        u.removeObject(forKey: visitPrefix + id.uuidString)
        u.removeObject(forKey: knownPrefix + id.uuidString)
        u.removeObject(forKey: needsDeparturePrefix + id.uuidString)
        ArrivalConfirmationStore.clear(id)
    }

    // MARK: - 清理

    static func clearAll() {
        for k in UserDefaults.standard.dictionaryRepresentation().keys
        where k.hasPrefix(dailyPrefix) || k.hasPrefix(visitPrefix)
            || k.hasPrefix(knownPrefix) || k.hasPrefix(needsDeparturePrefix) {
            UserDefaults.standard.removeObject(forKey: k)
        }
    }
}

/// 把「持久化确认」接进四态判定
///
/// ## 与 `TripCoordinator` 的关系
///
/// `TripCoordinator.acknowledgedIDs` 继续负责**内存态**（本次会话内已确认，
/// 让锁屏卡片不再复活）。这里负责**跨会话 / 跨天**的持久态。
/// 两者都要查 —— 内存态保证"刚点完 Got it 立刻生效"，持久态保证"重启后还记得"。
enum ArrivalConfirmation {
    /// 用户是否已确认到站（今天）
    ///
    /// - Parameter knownIDs: **真实目的地 id 集合** ——
    ///   用来排除「立即测试」的随机 id（那个 id 不在真实集合里）。
    static func isConfirmed(_ id: UUID, knownIDs: Set<UUID>) -> Bool {
        guard knownIDs.contains(id) else { return false }   // 测试 id → 不算数
        return ArrivalConfirmationStore.isConfirmedToday(id)
    }

    /// 记录确认
    static func markConfirmed(_ id: UUID, knownIDs: Set<UUID>) {
        guard knownIDs.contains(id) else { return }          // 测试 id → 不记
        ArrivalConfirmationStore.markConfirmed(id)
    }

    /// 清除确认（用户离开太远）
    static func clear(_ id: UUID) {
        ArrivalConfirmationStore.clear(id)
    }

    /// 本次到站是否应被抑制响铃
    ///
    /// ## 提醒方式差异（2026-12-01 用户提出，2026-12-09 按实测缺陷重写）
    /// - **单次提醒**（`repeatAlert == false`）：**今天只提醒一次**。
    ///   门闩在**触发那一刻**就落盘（`AlertLatchStore.markAlertedToday`），
    ///   所以即使用户没点「知道了」、直接划掉通知、上划掉 App，
    ///   今天也不会再响第二次。
    /// - **每次到站**（`repeatAlert == true`）：同一趟只提醒一次，
    ///   由「本趟门闩」负责；用户真的离开后自动解除，回来可以再响。
    ///
    /// ⚠️ 必须同时用在**围栏回调**、**前台到达补偿**、**快到站主链路**
    /// 三条路径 —— 之前只有前两条查了，第三条（真正会响铃的那条）完全没查，
    /// 这就是「选了单次还是重复响」的直接原因。
    static func shouldSuppressAlert(for dest: Destination) -> Bool {
        if dest.repeatAlert {
            return AlertLatchStore.hasAlertedCurrentVisit(dest.id)
        }
        // 单次：今天已经响过（触发即落盘）或用户已确认 → 今天都不再响
        return AlertLatchStore.hasAlertedToday(dest.id)
            || isConfirmed(dest.id, knownIDs: [dest.id])
    }
}
