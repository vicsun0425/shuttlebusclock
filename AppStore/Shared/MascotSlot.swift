import SwiftUI

/// 柴犬素材槽位表：**每个状态从一开始就占好位置**，素材到位后只填表、不改 UI。
///
/// 为什么要这个机制：
/// 之前的状态→资源映射是散在 `if/switch` 里的，每加一个状态就要改多处，
/// 容易出现「素材做了但没地方放」（A2 之前的 A3/A4/A6 就是这个问题）。
/// 现在所有状态在这里都有确定的槽位，缺素材时自动降级到静态图，
/// 素材到位后只要把文件名填进去即可，UI 侧零改动。
enum MascotSlot {

    /// 一个状态对应的素材组合。
    ///
    /// - `video`: 循环视频资源名（nil = 该状态暂用静态图）
    /// - `poster`: 视频首帧图（视频淡入前的兜底，避免闪出另一个形象）
    /// - `still`: 状态专属静态图（视频与 poster 都没有时的最终兜底）
    struct Entry {
        let video: String?
        let poster: String?
        let still: String
    }

    /// 总开关：关掉即全部回到静态图。
    static let isEnabled = true

    /// 状态 → 槽位
    ///
    /// | 状态 | 视频 | poster | 静态兜底 | 素材状态 |
    /// | --- | --- | --- | --- | --- |
    /// | ready 待命中 | A1 | A1_poster | A1_poster | ✅ 坐姿·安静守望 |
    /// | riding 陪伴中 | A7 | A7_poster | A7_poster | ✅ 坐姿·活泼陪伴·直视用户 |
    /// | approaching 快到站 | A8 | A8_poster | A8_poster | ✅ 坐姿·抬头前倾·瞳孔放大 |
    /// | arrived 已到达 | A6 | A6_poster | A6_poster | ✅ 坐姿·弯眼笑 |
    ///
    /// ## ⚠️ 静态兜底一律用**自己的 poster**
    ///
    /// 之前 `ready` 和 `arrived` 的兜底写的是 `mascot_alert` ——
    /// 那张图是**趴卧闭眼 + 深褐眉斑**的旧素材（和 A2 同一家族），
    /// 与定稿原图（A1/A6 坐姿·浅奶油橘眉斑）不符。
    /// 视频加载失败时闪出一张「趴着睡觉」的图，
    /// 出现在「已到达」尤其荒谬 —— 到站了却一脸睡意。
    ///
    /// ## 本表是**全工程唯一的**状态→素材映射
    ///
    /// 2026-12-01 统一前有三份并存：
    /// 1. 本表（App 视频槽位）
    /// 2. `MascotState.imageName`（App 静态图）  ← 已删除，改走本表
    /// 3. `Pose.imageName`（锁屏卡片）        ← 已删除，改走本表
    ///
    /// 换素材只改这一处，App 首页 / 锁屏卡片 / 灵动岛 / 全屏提醒页同步跟上。
    ///
    /// ⚠️ **眉斑实测规律（2026-11-30 像素级复核）**：
    /// **坐姿素材（A1 / A6）眉斑 = 浅奶油色凸起 ✅；趴卧素材（A2 / A3 / A4）眉斑 = 深褐色实心圆点 ❌。**
    /// 定稿原图（LibTV 图片节点 1）标准是**浅奶油色**。
    /// A4 现在接在 `approaching` 槽位上，但它的眉斑与定稿图不符，
    /// 等按《A3A4重做_眉斑修正_提示词_一次复制.md》重做后替换即可（槽位不用改）。
    ///
    /// 四态现状（2026-12-01 全部就位）：
    /// | # | 状态 | 素材 | 说明 |
    /// | --- | --- | --- | --- |
    /// | 1 | ready 待命中 | A1 | 坐姿，睁眼平静守望，直视镜头 |
    /// | 2 | riding 陪伴中 | A7 | 坐姿，活泼好奇、直视用户、幅度大 |
    /// | 3 | approaching 快到站 | A8 | 坐姿，抬头前倾、瞳孔放大、嘴紧闭 |
    /// | 4 | arrived 已到达 | A6 | 坐姿，弯眼大笑 |
    ///
    /// 旧素材 A2 / A3 / A4 已全部废弃并删除（趴卧姿势下眉斑会被画成深褐色）。
    ///
    /// **A8 的设计变更**：改用**坐姿**（原 A3/A4 是趴卧）。
    /// 原因：实测坐姿素材（A1/A6）眉斑是浅奶油橘 ✅，趴卧素材（A2/A3/A4）眉斑全是深褐色 ❌。
    /// 改坐姿后眉斑问题从根上消失，且与其它三态同属 `.curled` 家族，切换不跳变。
    static func entry(for state: MascotState) -> Entry {
        switch state {
        case .ready:
            // 兜底用 **自己的 poster**（A1），不再用 mascot_alert。
            // ⚠️ mascot_alert 是**趴卧闭眼 + 深褐眉斑**的旧素材，
            //    与定稿（A1/A6 坐姿·浅奶油橘眉斑）不符 —— 之前拿它当 ready 的兜底，
            //    视频加载失败时会闪出一张"趴着睡觉"的图，与"待命中"完全不对。
            return Entry(video: "mascot_A1", poster: "mascot_A1_poster", still: "mascot_A1_poster")
        case .riding:
            // A7「陪伴中」：坐姿、活泼摇尾踏爪、直视观众。
            // 2026-11-30 用户生成 V7 后接入，替换掉之前暂用的 A1（与待命中撞脸）。
            return Entry(video: "mascot_A7", poster: "mascot_A7_poster", still: "mascot_A7_poster")
        case .approaching:
            // A8「快到站」：坐姿、抬头前倾、瞳孔放大、嘴紧闭。
            // 2026-11-30 用户生成 V8 后接入，替代旧的趴卧 A4（眉斑深褐，且姿势家族不一致）。
            return Entry(video: "mascot_A8", poster: "mascot_A8_poster", still: "mascot_A8_poster")
        case .arrived:
            // 兜底用 **自己的 poster**（A6 弯眼笑）。
            // ⚠️ 之前用 mascot_alert —— 那是趴卧闭眼的"警觉/睡"脸，
            //    「已到达」却一脸紧张，语义完全相反（AlarmScreenView 也因此专门改过）。
            return Entry(video: "mascot_A6", poster: "mascot_A6_poster", still: "mascot_A6_poster")
        }
    }

    /// 实际可用的循环视频资源名（槽位有值且文件真的在包里才算数）。
    static func availableVideo(for state: MascotState) -> String? {
        guard isEnabled, let name = entry(for: state).video else { return nil }
        return Bundle.main.url(forResource: name, withExtension: "mp4") != nil ? name : nil
    }

    /// 实际可用的 poster 资源名。
    static func availablePoster(for state: MascotState) -> String? {
        guard let name = entry(for: state).poster else { return nil }
        return Bundle.main.url(forResource: name, withExtension: "jpg") != nil ? name : nil
    }

    /// 最终兜底：状态专属静态图。
    static func stillImage(for state: MascotState) -> String {
        entry(for: state).still
    }

    // MARK: - 姿势家族（跨状态切换的连贯性）

    /// 柴犬的姿势家族。
    ///
    /// **背景**：实测发现 A1/A2/A6 与 A3/A4 属于**两套不同的姿势家族**——
    /// A1 坐姿守望、A2 侧卧打盹、A6 坐起开心，都是「坐着/蜷着」一族；
    /// A3/A4 是「俯卧趴着」（脸朝画面右、卷尾翘在身后）。
    /// 两套之间直接切换会出现明显的姿态跳变，所以跨家族时走交叉淡化。
    ///
    /// `family` 用来标注每条素材属于哪一族，供过渡时决定要不要做渐变遮罩。
    enum PoseFamily: String {
        /// 坐姿/侧卧蜷缩：A1 坐姿守望、A2 打盹、A6 坐起开心
        case curled
        /// 俯卧趴着：A3/A4
        case prone
    }

    /// 状态 → 姿势家族。
    ///
    /// 2026-11-30 起**四个状态全部是坐姿**（A1 待命中 / A7 陪伴中 / A8 快到站 / A6 已到达），
    /// 全部属于 `.curled`。旧的趴卧素材 A2/A3/A4 已删除
    /// （趴卧姿势下模型会把眉斑画成深褐色，与定稿原图的浅奶油橘不符）。
    ///
    /// 保留 `.prone` 枚举是为了将来若要新增趴卧状态（如真正的"打盹"）时还有得选。
    static func poseFamily(for state: MascotState) -> PoseFamily {
        switch state {
        case .ready, .riding, .approaching, .arrived:
            return .curled
        }
    }

    /// 两个状态之间是否需要过渡遮罩（跨家族才需要）。
    static func needsCrossfade(from: MascotState, to: MascotState) -> Bool {
        poseFamily(for: from) != poseFamily(for: to)
    }
}
