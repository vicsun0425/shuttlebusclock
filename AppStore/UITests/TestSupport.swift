import XCTest
import Foundation

/// UI 测试的共享辅助
extension XCTestCase {
    /// 带前缀的日志（便于在 xcodebuild 输出里筛）
    func log(_ msg: String) {
        NSLog("[TEST] \(msg)")
    }

    /// 保存截图到指定目录（默认 /tmp/xcuitest_shots）
    func save(_ image: XCUIScreenshot, name: String) {
        let dir = ProcessInfo.processInfo.environment["XCT_SHOT_DIR"] ?? "/tmp/xcuitest_shots"
        try? FileManager.default.createDirectory(atPath: dir,
                                                 withIntermediateDirectories: true)
        try? image.pngRepresentation.write(to: URL(fileURLWithPath: "\(dir)/\(name).png"))
    }
}
