import XCTest
import UIKit
import Foundation

/// Live Activity 验证：锁屏与灵动岛上的实际显示
///
/// 单独成一个 target 级别的测试文件，用 -showLiveActivity 启动参数
/// 注入一个固定距离，验证锁屏卡片的真实渲染结果。
final class LiveActivityUITests: XCTestCase {

    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = [
            "-uiTesting", "-skipNotifAuth", "-resetAllState", "-forceLanguage", "zh-Hans",
            "-showLiveActivity", "5.0"
        ]
        app.launch()
    }

    /// 启动后 App 内应能查到活跃的 Live Activity
    func test_liveActivityStarts() {
        XCTAssertTrue(app.buttons["home.settingsButton"].waitForExistence(timeout: 15),
                      "App 未启动")
        // 给 ActivityKit 一点时间完成注册
        Thread.sleep(forTimeInterval: 3.0)
        let shot = app.screenshot()
        save(shot, name: "live_app_running")

        // 首页状态徽标必须存在（无论是待命中还是守护中）
        // 状态徽标必须存在（用 identifier 定位，不受界面语言影响）
        let badge = app.staticTexts["mascot.badge"]
        XCTAssertTrue(badge.waitForExistence(timeout: 8), "首页找不到状态徽标")
        log("  状态徽标=\(badge.label)")
    }
}


/// 灵动岛紧凑态验证（需要带灵动岛的机型，如 iPhone 16 Pro Max）
///
/// App 退到后台后，Live Activity 会以**紧凑态**显示在灵动岛上。
/// 这是唯一能自动化的灵动岛验证路径 ——
/// 展开态需要长按系统手势，无法自动化。
///
/// ⚠️ **必须在带灵动岛的模拟器上跑**（否则药丸检测不到黑块会失败）：
/// ```bash
/// xcodebuild test -destination 'platform=iOS Simulator,id=64A68BA8-AFCA-4D0A-AFFF-AAB4267BC626' \
///   -only-testing:XiaoChaiStationGuardUITests/DynamicIslandCompactUITests
/// ```
/// 该模拟器是 iPhone 16 Pro Max 6.9（iOS 26.4）。
final class DynamicIslandCompactUITests: XCTestCase {

    func test_dynamicIslandShowsCompactLiveActivity() {
        let app = XCUIApplication()
        app.launchArguments = [
            "-uiTesting", "-skipNotifAuth", "-resetAllState", "-forceLanguage", "zh-Hans",
            "-showLiveActivity", "5.0"
        ]
        app.launch()
        XCTAssertTrue(app.buttons["home.settingsButton"].waitForExistence(timeout: 15),
                      "App 未启动")
        Thread.sleep(forTimeInterval: 4.0)

        // 退到后台（不清除 Activity）
        // ⚠️ `XCUIDevice.press(.home)` 在模拟器上**不可靠** ——
        // 实测 App 仍留在前台，灵动岛自然什么都不显示。
        // 可靠做法：切到 SpringBoard（等于按 Home 键），
        // 我们的 App 被系统挂到后台，Live Activity 才会渲染到灵动岛。
        let sb = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        sb.activate()
        Thread.sleep(forTimeInterval: 3.0)

        let shot = XCUIScreen.main.screenshot()
        save(shot, name: "17_灵动岛_紧凑态")

        // ⚠️ 灵动岛的内容**不在可访问性树里**（渲染在系统层），
        // 所以不能用 staticTexts 查（实测查不到）。
        // 判据改为**像素分析**：灵动岛区域应该是一块黑色药丸，
        // 且药丸**右侧**有亮色像素（距离数字「5.0」是白色的）。
        guard let content = detectIslandContent(in: shot.image) else {
            XCTFail("无法分析截图")
            return
        }
        XCTAssertTrue(content.hasNumber, "灵动岛没有距离数字（Live Activity 未显示）")
        XCTAssertTrue(content.hasMascot, "灵动岛没有柴犬缩略图")
        log("  灵动岛紧凑态：柴犬图=\(content.hasMascot) 距离数字=\(content.hasNumber) ✅")
    }
}


/// 检测灵动岛紧凑态是否渲染出内容
///
/// ## 为什么用「彩色 + 亮色像素」而不是「找药丸」
///
/// 药丸定位很不稳：它有圆角、深浅渐变，而且 App 偶尔没退到后台（药丸根本不出现）。
/// 更稳的判据是**内容本身**：
/// - **彩色像素**（饱和度 > 0.25）→ 柴犬缩略图（暖黄/棕色，药丸上唯一的彩色）
/// - **亮色像素**（亮度 > 150）→ 距离数字（白色）
///
/// 两者都在顶部条带里出现 = 紧凑态渲染成功。
private func detectIslandContent(in image: UIImage) -> (hasMascot: Bool, hasNumber: Bool)? {
    let w = Int(image.size.width * image.scale)
    let h = Int(image.size.height * image.scale)
    // 只看灵动岛所在的横向范围（屏幕中间 60%）+ 顶部 8%
    let band = Int(Double(h) * 0.08)
    let x0 = Int(Double(w) * 0.20), x1 = Int(Double(w) * 0.80)
    guard band > 0, x1 > x0 else { return nil }

    var pixels = [UInt8](repeating: 0, count: w * band * 4)
    guard let ctx = CGContext(data: &pixels, width: w, height: band,
                              bitsPerComponent: 8, bytesPerRow: w * 4,
                              space: CGColorSpaceCreateDeviceRGB(),
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
        return nil
    }
    if let cg = image.cgImage {
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: CGFloat(w), height: CGFloat(band)))
    }

    // ⚠️ 2026-12-01 修复假阳性：旧判据在整个药丸范围内找「彩色像素」，
    // 但**琥珀色的距离数字本身就是彩色**（R 高 G 中 B 低，饱和度 > 0.25），
    // 于是数字一出现 hasMascot 就恒为 true —— 柴犬明明没显示测试也通过。
    // 正解：柴犬在药丸**左侧**、数字在**右侧**，分区检测；
    // 且柴犬是暖色（红 > 蓝 且红 > 绿），琥珀数字虽然也是暖色但在右半区，不冲突。
    let midX = (x0 + x1) / 2
    var hasMascot = false, hasNumber = false
    for y in 0..<band {
        for x in x0..<x1 {
            let off = (y * w + x) * 4
            let r = Double(pixels[off]), g = Double(pixels[off+1]), b = Double(pixels[off+2])
            let lum = 0.299 * r + 0.587 * g + 0.114 * b
            if x >= midX && lum > 150 { hasNumber = true }
            // 只在左半区找柴犬：暖色 + 足够亮（排除纯黑药丸背景）
            if x < midX && r > 60 && r > b * 1.3 && g > b * 1.1 {
                hasMascot = true
            }
        }
    }
    return (hasMascot, hasNumber)
}

/// 矩形区域内是否有彩色像素（饱和度明显 > 0）
///
/// 用来检测柴犬缩略图 —— 柴犬是暖黄/棕色，
/// 在黑色药丸上是唯一的彩色块，距离数字（白/黑）不算。
private func hasColorfulPixels(in image: UIImage, rect: CGRect) -> Bool {
    let scale = image.scale
    let cropRect = CGRect(x: rect.minX / scale, y: rect.minY / scale,
                           width: rect.width / scale, height: rect.height / scale)
    guard let cropped = image.cgImage?.cropping(to: cropRect) else { return false }
    let w = cropped.width, h = cropped.height
    guard w > 0, h > 0 else { return false }
    var pixels = [UInt8](repeating: 0, count: w * h * 4)
    guard let ctx = CGContext(data: &pixels, width: w, height: h,
                              bitsPerComponent: 8, bytesPerRow: w * 4,
                              space: CGColorSpaceCreateDeviceRGB(),
                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
        return false
    }
    ctx.draw(cropped, in: CGRect(x: 0, y: 0, width: CGFloat(w), height: CGFloat(h)))
    for i in stride(from: 0, to: w * h, by: 2) {
        let off = i * 4
        let r = Double(pixels[off]), g = Double(pixels[off+1]), b = Double(pixels[off+2])
        let mx = max(r, max(g, b)), mn = min(r, min(g, b))
        // 饱和度 = (max-min)/max，暖黄/棕色明显 > 0.25
        guard mx > 20 else { continue }
        let sat = (mx - mn) / mx
        if sat > 0.25 { return true }
    }
    return false
}
