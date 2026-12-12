import SwiftUI

enum MascotState: String, CaseIterable {
    case ready       // 待命中（A1 坐姿·安静守望）
    case riding      // 陪伴中（A7 坐姿·活泼陪伴）
    case approaching // 快到站（A8 坐姿·抬头警觉）
    case arrived     // 已到达（A6 坐姿·弯眼笑）

    /// 状态对应的静态图（**走 `MascotSlot`，不自己维护映射表**）
    ///
    /// ⚠️ 之前这里有**第三份**状态→素材映射表，与 `MascotSlot`（视频槽位）
    /// 和 `Pose.imageName`（锁屏卡片）三处并存 —— 换素材要改三个地方，
    /// 漏一个就会出现「首页是新的、锁屏是旧的」。
    /// 现在统一由 `MascotSlot.stillImage(for:)` 提供唯一真相源。
    var imageName: String { MascotSlot.stillImage(for: self) }
}

