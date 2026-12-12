import SwiftUI

/// 行程状态推导：把「目的地 + 实时位置 + 时间」换算成 Hachi 的四种状态
///
/// 之前首页的状态是硬编码的 `.riding`（守护中），跟用户有没有加地址无关——
/// 没有地址也显示「守护中」，逻辑上说不通。
/// 现在改为按真实数据推导：
///
/// | 条件 | 状态 | 徽章 |
/// |------|------|------|
/// | 没有任何已启用的目的地 | `.ready` | 待命中 |
/// | 有目的地但 App 没拿到实时位置 | `.riding` | 陪伴中 |
/// | 距离 ≤ 强提醒半径（strongKm） | `.approaching` | 快到站 |
/// | 距离 ≤ 到达半径（strongKm 的一半） | `.arrived` | 已到达 |
///
/// ## ⚠️ 为什么「已到达」改成纯距离判定（2026-11-30）
///
/// 原来「已到达」要求**围栏事件触发过**（`arrivedIDs` 里有记录），
/// 而 iOS 围栏要「先离开、再进入」才触发 `didEnterRegion`。
/// 结果是：**用户本来就在目的地附近（比如人在家、或者出门前就在范围内），
/// 永远等不到围栏事件，状态卡在「快到站」** —— 明明已经到了却显示"快到站"，
/// 语义自相矛盾。
///
/// 而且围栏半径本身就是 `strongKm * 1000`（见 `LocationService.syncRegions`），
/// 与「快到站」的判定阈值是**同一个圆**：进入圈子的同一刻两个条件同时成立，
/// 区别只在于围栏回调是异步的、且后台可能因系统资源不足而不触发。
/// 这让状态在边界附近变得不稳定。
///
/// 现在改成**纯距离判定**：
/// - 距离 ≤ 到达半径 → 已到达
/// - 距离 ≤ 强提醒半径 → 快到站
/// - 否则 → 陪伴中
///
/// 围栏事件**仍然保留**，但只负责「响铃/震动/弹提醒」这类需要系统可靠唤醒的动作，
/// 不再参与状态显示。状态显示交给确定的距离计算，行为可预期。
///
/// 手动切换器仍保留在首页（用于逐个验收素材），但**默认状态由数据推导**：
/// 用户手动点过之后以手动为准，直到下次数据变化。
enum TripStateResolver {

    /// 「已到达」的判定半径 = 强提醒半径的一半（km）
    ///
    /// ⚠️ 为什么不复用 strongKm：
    /// 那样「快到站」和「已到达」就是同一个阈值，状态永远只会显示后者，
    /// 「快到站」这个中间态就没有意义了。
    /// 取一半，既保留「快到站」的过渡提示，又能明确区分「到了」。
    static func arrivalRadius(for dest: Destination) -> Double {
        max(dest.strongKm / 2.0, 0.1)
    }

    /// 「已停下」的判定：位置**连续多次几乎没有变化**
    ///
    /// ## 为什么不用 CLLocation.speed
    ///
    /// 试过，但**在 iOS 上不可靠**：
    /// `speed` 由系统用连续定位差分算，而本 App 的定位精度是
    /// `kCLLocationAccuracyHundredMeters`（100m）—— 推算下来速度噪声达 ±141 m/s，
    /// 比任何真实移动速度（步行 1.4、公交 10、地铁 15 m/s）都大一个量级，
    /// 「是否停下」的判定会**随机翻转**。
    /// 提高定位精度能压住噪声，但耗电显著上升，且系统不保证实际达成。
    ///
    /// ## 改用「位移」而不是「速度」
    ///
    /// 连续 N 次定位的**位移**比速度稳得多：
    /// 位移 = 两次定位的坐标差，噪声量级与定位精度相同（~100m），
    /// 而要判定「停下」，只需要位移**小于噪声量级**——
    /// 也就是说「连续几次都在同一个 100m 格子里」等价于「没在动」。
    /// 这个判据在 100m 精度下是**站得住**的。
    ///
    /// - Parameters:
    ///   - recentDisplacementsMeters: 最近的连续位移序列（米），旧的在前
    ///   - thresholdMeters: 位移阈值，默认 80m（略小于定位精度 100m）
    ///   - requiredSamples: 需要连续几次都算「没动」
    static func isStationary(recentDisplacementsMeters: [Double],
                              thresholdMeters: Double = 80,
                              requiredSamples: Int = 2) -> Bool {
        guard recentDisplacementsMeters.count >= requiredSamples else { return false }
        let tail = recentDisplacementsMeters.suffix(requiredSamples)
        return tail.allSatisfy { $0 < thresholdMeters }
    }

    /// 依据当前目的地与位置推导状态
    ///
    /// - Parameters:
    ///   - destinations: 全部目的地
    ///   - currentLocation: App 当前拿到的位置（nil 表示还没有定位）
    ///   - arrivedIDs: 已经触发过到达提醒的目的地 ID
    ///     （**仅用于 Live Activity 的阶段文案**，不再决定首页状态）
    ///   - recentDisplacementsMeters: 最近的连续位移序列（米），用于判定「是否已停下」
    ///   - confirmedIDs: 用户**已点「知道了」确认过**的目的地 ID
    ///     （持久化，当天有效）—— 2026-11-30 用户提出
    static func resolve(destinations: [Destination],
                        currentLocation: CLLocation?,
                        arrivedIDs: Set<UUID>,
                        recentDisplacementsMeters: [Double] = [],
                        confirmedIDs: Set<UUID> = []) -> MascotState {
        let enabled = destinations.filter { $0.isEnabled && $0.isConfigured }
        // 没有任何可用目的地 → 待命中
        guard !enabled.isEmpty else { return .ready }

        // 没有定位信息 → 陪伴中（正在盯着，只是暂时没数据）
        guard let location = currentLocation else { return .riding }

        // 取所有目的地中最近的那个
        let nearest = enabled
            .map { ($0, distance(to: $0, from: location)) }
            .filter { $0.1 != nil }
            .min { ($0.1 ?? .infinity) < ($1.1 ?? .infinity) }

        guard let (dest, dist) = nearest, let km = dist else { return .riding }

        // ⚠️ 判定顺序很重要：**先判「已到达」，再判「快到站」**。
        // 反过来写的话，进入到达半径后仍会被「快到站」抢走（因为到达半径更小）。
        //
        // 「已到达」有两个来源，满足任一即可：
        //
        // **① 用户已点「知道了」确认过**（当天有效）
        //   用户亲口说"我到了" —— 这是比任何传感器推断都强的信号。
        //   位置判断只是"猜"，用户确认是"事实"。
        //   （2026-11-30 用户提出：「当天加地点已经点过 got it，理论上我可以改成已经到了」）
        //   ⚠️ 确认只在**未离开太远**时有效（距离 ≤ strongKm）——
        //   用户真的离开了这个目的地（跨了 1km），确认就该作废。
        //
        // **② 距离够近 且 已经停下**
        //   只看距离会提前报喜：坐地铁/公交进站时人还在车上移动，
        //   距离已 < strongKm，但那还没到地方。
        let stopped = isStationary(recentDisplacementsMeters: recentDisplacementsMeters)
        if confirmedIDs.contains(dest.id) && km <= dest.strongKm {
            return .arrived
        }
        if km <= arrivalRadius(for: dest) && stopped { return .arrived }
        if km <= dest.strongKm { return .approaching }
        return .riding
    }

    /// 目的地与当前位置的距离（km）；没有位置信息时返回 nil
    private static func distance(to dest: Destination, from location: CLLocation?) -> Double? {
        guard let location else { return nil }
        let d = location.distance(from: CLLocation(latitude: dest.latitude,
                                                  longitude: dest.longitude))
        return d / 1000.0
    }
}
