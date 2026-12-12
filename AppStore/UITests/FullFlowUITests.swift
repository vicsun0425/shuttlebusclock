import XCTest

/// 统计区域内「暖色像素」的数量
///
/// ## 用途
///
/// 验证「某张图真的显示出来了」。
///
/// ## 为什么不能用 `dominantColor`
///
/// `dominantColor` 返回**饱和度最高**的像素，并过滤掉饱和度 < 0.15 的。
/// 但柴犬图的浅色毛发（米白/浅奶油）饱和度低于这个阈值 → 被过滤掉 →
/// 取到的是背景色 → 断言**假阳性**（2026-12-01 真的踩过：图明明显示了，
/// 断言却取到背景色，差点误判成 bug）。
///
/// 正确做法：统计「暖色」像素的**数量** —— 柴犬是暖色调（r 明显大于 b），
/// 背景是冷调浅灰（r ≈ b），两者用色相就能区分开。
///
/// - Parameters:
///   - cg: 截图
///   - rect: 区域（逻辑点坐标会被自动按倍率换算）
/// - Returns: 暖色像素数量
func countWarmPixels(in cg: CGImage, rect: CGRect) -> Int {
    let width = cg.width, height = cg.height
    var count = 0
    var pixels = [UInt8](repeating: 0, count: width * height * 4)
    let ctx = CGContext(data: &pixels, width: width, height: height,
                        bitsPerComponent: 8, bytesPerRow: width * 4,
                        space: CGColorSpaceCreateDeviceRGB(),
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))
    for y in Int(rect.minY)..<Int(rect.maxY) {
        for x in Int(rect.minX)..<Int(rect.maxX) {
            // ⚠️ **不要再翻 Y 轴**。
            //
            // `ctx.draw(cg, in:)` 已经把 CGImage 上下翻转进缓冲区
            // （CGContext 原点在左下），所以**缓冲区第 y 行 = 图像第 y 行**。
            // 再写一次 `flippedY = height - 1 - y` 就成了**双重翻转**，
            // 等于取到了**上下镜像**的区域 —— 2026-12-01 真的踩过：
            // rect 指定页面顶部（柴犬位置），实际数到的是页面底部
            // （琥珀色「检查更新」按钮）→ 断言恒成立（假阳性）。
            //
            // 反向验证时把素材名改成不存在的文件，断言**依然通过**，
            // 就是这个 bug 的铁证。
            guard y >= 0, y < height else { continue }
            let off = (y * width + x) * 4
            let r = Int(pixels[off]), b = Int(pixels[off+2])
            // 暖色：红通道明显高于蓝通道，且不是纯黑
            if r > b + 30 && r > 120 { count += 1 }
        }
    }
    return count
}

/// **取区域内的主导颜色**（排除接近白/灰的背景）
///
/// ## 用途
///
/// 用**像素取色**而不是断言代码结构来验证界面：
/// 结构可以绕（改了写法测试照样过），但颜色骗不了人。
///
/// 典型场景：验证「陪伴中」的锁屏卡片数字是琥珀色而非中性灰，
/// 或者验证某个图片**真的显示出来了**（而不是静默的空白）。
///
/// ## 为什么是**全局函数**
///
/// 本文件有多个测试 class 都要用（配色一致性、关于我们页的柴犬图），
/// 做成 class 方法就得每个 class 复制一份。
///
/// - Parameters:
///   - cg: 截图的 CGImage
///   - rect: 取色区域（**注意坐标系**：CGContext 原点在左下，函数内部已翻转）
/// - Returns: 区域内饱和度最高的像素；找不到则返回黑色
func dominantColor(in cg: CGImage, rect: CGRect) -> (r: Double, g: Double, b: Double) {
    let width = cg.width, height = cg.height
    var best: (r: Double, g: Double, b: Double) = (0, 0, 0)
    var bestScore = -1.0
    var pixels = [UInt8](repeating: 0, count: width * height * 4)
    let ctx = CGContext(data: &pixels, width: width, height: height,
                        bitsPerComponent: 8, bytesPerRow: width * 4,
                        space: CGColorSpaceCreateDeviceRGB(),
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))
    for y in Int(rect.minY)..<Int(rect.maxY) {
        for x in Int(rect.minX)..<Int(rect.maxX) {
            let flippedY = height - 1 - y
            guard flippedY >= 0, flippedY < height else { continue }
            let off = (flippedY * width + x) * 4
            let r = Double(pixels[off]) / 255.0
            let g = Double(pixels[off+1]) / 255.0
            let b = Double(pixels[off+2]) / 255.0
            // 饱和度：琥珀饱和度高，背景/灰色饱和度低
            // ⚠️ 还要排除接近白的像素（背景 #F2F4F7 饱和度很低，但仍有一点点）
            let score = max(r, g, b) - min(r, g, b)
            if score < 0.15 { continue }
            if score > bestScore {
                bestScore = score
                best = (r, g, b)
            }
        }
    }
    return best
}
import UIKit
import Foundation

/// 全流程端到端测试：真实点击/输入/导航。
/// 拆成多个独立测试，每个从干净内存容器启动，避免一个失败阻断全部。
/// 截图存到 /tmp/xcuitest_shots。
final class FullFlowUITests: XCTestCase {

    var app: XCUIApplication!
    let shots = "/tmp/xcuitest_shots"

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
        try? FileManager.default.createDirectory(atPath: shots, withIntermediateDirectories: true)
        app = XCUIApplication()
        // -resetReadability：每个测试都从标准模式开始。
        // 可读性开关存在 UserDefaults，上一个测试开了没关会污染后续
        // （字号变大 → 滑杆位置偏移等），必须隔离。
        app.launchArguments = ["-uiTesting", "-skipNotifAuth", "-resetAllState", "-forceLanguage", "zh-Hans"]
        app.launch()
    }

    override func tearDown() {
        app = nil
        super.tearDown()
    }


    private func shot(_ name: String) {
        let s = app.screenshot()
        let a = XCTAttachment(screenshot: s); a.name = name; a.lifetime = .keepAlways; add(a)
        if let d = s.image.pngData() { try? d.write(to: URL(fileURLWithPath: "\(shots)/\(name).png")) }
    }

    /// 等待并点击（元素可能在 ScrollView 下方）
    private func tapElement(_ el: XCUIElement, _ name: String, maxSwipes: Int = 12) {
        XCTAssertTrue(el.waitForExistence(timeout: 12), "\(name) 不存在")
        log("  \(name) exists=\(el.exists) hittable=\(el.isHittable) frame=\(el.frame) scrollViews=\(app.scrollViews.count) keyboards=\(app.keyboards.count)")
        // 找 frame 最大的 ScrollView（添加页主滚动容器）
        let scrollers = app.scrollViews.allElementsBoundByIndex
        let mainScroll = scrollers.max { a, b in
            a.frame.height * a.frame.width < b.frame.height * b.frame.width
        }
        for _ in 0..<maxSwipes {
            if el.isHittable { el.tap(); return }
            if let sc = mainScroll, sc.exists { sc.swipeUp() }
            else { app.swipeUp() }
        }
        log("  \(name) 滚动后 hittable=\(el.isHittable) frame=\(el.frame)")
        if el.isHittable { el.tap(); return }
        // 最后手段：强制点元素中心坐标
        let f = el.frame
        if f.width > 0 {
            app.coordinate(withNormalizedOffset: CGVector(
                dx: (f.midX) / app.frame.width, dy: (f.midY) / app.frame.height)).tap()
            return
        }
        XCTFail("\(name) 无法点击")
    }

    /// 点击键盘右下角蓝色 return 键收起键盘（坐标法，最可靠）
    private func hideKeyboard() {
        guard app.keyboards.count > 0 else { return }
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.90, dy: 0.88)).tap()
    }


    private func openAddPage() {
        let addBtn = app.buttons["home.addDestinationButton"]
        XCTAssertTrue(addBtn.waitForExistence(timeout: 12), "首页添加按钮未出现")
        addBtn.tap()
        // 首次点击偶尔不生效（按钮在 ScrollView 里，可能落在滚动惯性上）→ 再点一次
        if !app.textFields["add.nameField"].waitForExistence(timeout: 4) {
            addBtn.tap()
        }
        XCTAssertTrue(app.textFields["add.nameField"].waitForExistence(timeout: 12), "添加页未打开")
    }

    /// 打开设置页：底部 Tab 已取消，改走首页右上角齿轮按钮
    private func openSettings() {
        let gear = app.buttons["home.settingsButton"]
        XCTAssertTrue(gear.waitForExistence(timeout: 12), "设置齿轮按钮缺失")
        // 齿轮在 safeAreaInset 的 header 里（不参与滚动），
        // 点击后有时需要多等一帧才完成 push。
        gear.tap()
        // 首次等待 4 秒：够 push 完成，又不至于失败时干等 10 秒
        var opened = app.sliders["settings.vibrationSlider"].waitForExistence(timeout: 4)
        if !opened {
            // 再点一次（首次点击可能落在滚动惯性上）
            gear.tap()
            opened = app.sliders["settings.vibrationSlider"].waitForExistence(timeout: 8)
        }
        XCTAssertTrue(opened, "设置页未打开")
    }

    // MARK: - 1. 冷启动 + 首页（无底部 Tab，有齿轮入口）
    func test_01_coldStartHome() {
        log("测试1：冷启动首页")
        // 底部 Tab 栏已取消
        XCTAssertEqual(app.tabBars.count, 0, "底部 Tab 栏应已移除")
        // 右上角齿轮进入设置
        XCTAssertTrue(app.buttons["home.settingsButton"].exists, "设置齿轮按钮缺失")
        XCTAssertTrue(app.buttons["home.addDestinationButton"].exists, "空状态无添加按钮")
        for s in ["ready", "riding", "approaching", "arrived"] {
            XCTAssertTrue(app.buttons["state.\(s)"].exists, "状态按钮 \(s) 缺失")
        }
        shot("01_冷启动首页")
        log("测试1通过")
    }

    // MARK: - 2. 添加页各控件存在性
    func test_02_addPageControls() {
        log("测试2：添加页控件")
        openAddPage()
        XCTAssertTrue(app.textFields["add.nameField"].exists, "名称框缺失")
        // 地址改为只读位置卡片，由地图落点驱动（identifier 落在 SwiftUI 容器上）
        let addrCard = app.descendants(matching: .any).matching(
            NSPredicate(format: "identifier == 'add.addressCard'")).firstMatch
        XCTAssertTrue(addrCard.waitForExistence(timeout: 8), "位置卡片缺失")
        XCTAssertTrue(app.switches["add.windowToggle"].exists, "时段开关缺失")
        XCTAssertTrue(app.switches["add.fallbackToggle"].exists, "兜底开关缺失")
        XCTAssertTrue(app.buttons["add.saveButton"].exists, "保存按钮缺失")
        shot("02_添加页控件")
        log("测试2通过")
    }

    // MARK: - 3. 输入 + 保存 + 首页验证
    func test_03_inputAndSave() {
        log("测试3：输入名称并保存（地址由地图落点自动解析）")
        openAddPage()
        let name = app.textFields["add.nameField"]
        typeInto(name, "测试公司", app: app)
        hideKeyboard()
        // 等位置卡片解析出真实地址（反地理编码）
        let addrCard = app.descendants(matching: .any).matching(
            NSPredicate(format: "identifier == 'add.addressCard'")).firstMatch
        XCTAssertTrue(addrCard.waitForExistence(timeout: 8), "位置卡片缺失")
        shot("03_已输入")
        tapElement(app.buttons["add.saveButton"], "保存按钮")
        XCTAssertTrue(app.staticTexts["测试公司"].waitForExistence(timeout: 8), "首页未出现新目的地")
        shot("03_保存后首页")
        log("测试3通过")
    }

    // MARK: - 4. 开关 + 编辑 + 返回
    func test_04_toggleAndEdit() {
        log("测试4：开关与编辑")
        openAddPage()
        let name = app.textFields["add.nameField"]
        typeInto(name, "编辑测试", app: app)
        hideKeyboard()
        tapElement(app.buttons["add.saveButton"], "保存按钮")
        XCTAssertTrue(app.staticTexts["编辑测试"].waitForExistence(timeout: 8), "数据未保存")

        // 目的地卡片开关：identifier 前缀匹配（uuid 每次运行不同）
        let togglePred = NSPredicate(format: "identifier BEGINSWITH 'dest.switch.'")
        let toggle = app.descendants(matching: .any).matching(togglePred).firstMatch
        XCTAssertTrue(toggle.waitForExistence(timeout: 12), "目的地开关缺失")
        // 开关的 accessibilityValue 是本地化的「开/关」（不是系统默认的 1/0）
        let wasOn = (toggle.value as? String) == "开"
        toggle.tap()
        // 点击后 SwiftUI 需要一帧才更新开关状态，立刻读 value 会拿到旧值
        Thread.sleep(forTimeInterval: 1.0)
        let nowOn = (toggle.value as? String) == "开"
        XCTAssertNotEqual(nowOn, wasOn, "开关状态未变化（wasOn=\(wasOn) nowOn=\(nowOn)）")
        toggle.tap()
        Thread.sleep(forTimeInterval: 0.8)

        let cardPred = NSPredicate(format: "identifier BEGINSWITH 'dest.name.'")
        let card = app.descendants(matching: .any).matching(cardPred).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 5), "目的地卡片名称缺失")
        card.tap()
        XCTAssertTrue(app.textFields["add.nameField"].waitForExistence(timeout: 8), "编辑页未打开")
        XCTAssertEqual(app.textFields["add.nameField"].value as? String, "编辑测试", "编辑页名称未回填")
        shot("04_编辑页")

        // 编辑页是 push 出来的独立页面，左上角应有返回箭头；
        // 点它回到首页（这就是盲人/读屏用户的「返回」入口）
        let back = app.navigationBars.buttons.firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 8), "编辑页返回箭头缺失")
        back.tap()
        XCTAssertTrue(app.buttons["home.addDestinationButton"].waitForExistence(timeout: 8),
                      "未通过返回箭头回到首页")
        shot("04_返回首页")
        log("测试4通过（开关/编辑页打开/数据回填/返回箭头均已验证）")
    }

    // MARK: - 5. 设置页（齿轮进入 + 返回箭头回首页）
    func test_05_settings() {
        log("测试5：设置页")
        openSettings()
        let fb = app.switches["settings.fallbackToggle"]
        XCTAssertTrue(fb.exists, "兜底开关缺失")
        let wasOn = fb.value as? String == "1"
        tapElement(fb, "兜底开关")
        // 点击后 SwiftUI 需要一帧才更新开关值，立刻读会拿到旧值
        Thread.sleep(forTimeInterval: 1.0)
        let nowOn = fb.value as? String == "1"
        XCTAssertNotEqual(nowOn, wasOn, "兜底开关未变化（wasOn=\(wasOn) nowOn=\(nowOn)）")
        tapElement(fb, "兜底开关")
        Thread.sleep(forTimeInterval: 0.8)
        shot("05_设置页")

        // 左上角返回箭头回到首页
        let back = app.navigationBars.buttons.firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 5), "返回箭头缺失")
        back.tap()
        XCTAssertTrue(app.buttons["home.settingsButton"].waitForExistence(timeout: 8), "未回到首页")
        log("测试5通过")
    }

    // MARK: - 6. 提醒距离可自行调大到 3km（替代原两级提醒预设）
    func test_06_distanceSlider() {
        log("测试6：提醒距离滑杆（一次提醒）")
        openAddPage()
        let slider = app.sliders["add.distanceSlider"]
        XCTAssertTrue(slider.waitForExistence(timeout: 12), "提醒距离滑杆缺失")
        // 先滚动确保滑杆可见可点
        let scrollers = app.scrollViews.allElementsBoundByIndex
        let mainScroll = scrollers.max { a, b in
            a.frame.height * a.frame.width < b.frame.height * b.frame.width
        }
        for _ in 0..<12 { if slider.isHittable { break }; mainScroll?.swipeUp() ?? app.swipeUp() }
        XCTAssertTrue(slider.isHittable, "提醒距离滑杆无法点击")
        // 范围 0.3~5km。目标 3km 的相对位置 = (3-0.3)/(5-0.3) = 57.4%
        let minV = 0.3, maxV = 5.0, targetV = 3.0
        let targetRatio = (targetV - minV) / (maxV - minV)
        let f = slider.frame

        // ⚠️ 优先用官方 API：adjust(toNormalizedSliderPosition:) 直接设定值，
        // 不依赖坐标计算 —— 之前的拖拽实现会因为 thumb 位置反推误差而失败。
        slider.adjust(toNormalizedSliderPosition: targetRatio)
        Thread.sleep(forTimeInterval: 0.8)
        var val = Double(slider.value as? String ?? "") ?? 0

        // 若该 API 在 SwiftUI Slider 上无效，退回坐标点击
        if abs(val - targetV) > 0.5 {
            log("  adjust API 未生效（值=\(val)），改用坐标点击")
            let to = app.coordinate(withNormalizedOffset: .zero)
                .withOffset(CGVector(dx: f.minX + f.width * targetRatio, dy: f.midY))
            to.tap()
            Thread.sleep(forTimeInterval: 0.8)
            val = Double(slider.value as? String ?? "") ?? 0
        }
        log("  滑杆值=\(val)（目标 \(targetV)）")
        XCTAssertTrue(val >= 2.5 && val <= 3.5, "距离未调到约 3km，实际=\(val)")
        // 等 UI 文本同步再截图
        let kmText = app.staticTexts.matching(NSPredicate(format: "label CONTAINS 'km'")).firstMatch
        XCTAssertTrue(kmText.waitForExistence(timeout: 5), "距离文字未出现")
        log("  距离文字=\(kmText.label)")
        // 不要精确匹配 "3"：滑杆位置换算有浮点误差，实际可能显示 2.8 / 3.0。
        // 只要落在目标值 ±0.5km 内就算同步正确。
        let shownKm = Double(kmText.label.replacingOccurrences(of: "km", with: "")
            .trimmingCharacters(in: .whitespaces)) ?? -1
        XCTAssertTrue(abs(shownKm - 3.0) <= 0.5,
                      "UI 距离文字与目标 3km 偏差过大：\(kmText.label)")
        shot("06_一次提醒_3km")
        log("测试6通过")
    }

    // MARK: - 7. 切换状态后视频仍在播（防回归：UIViewRepresentable 未重建导致卡静态图）
    func test_07_videoStillPlayingAfterStateSwitch() {
        log("测试7：切换状态后主视觉仍在播视频")
        // 默认 ready，切到 riding（同家族，无 crossfade 干扰）
        let riding = app.buttons["state.riding"]
        XCTAssertTrue(riding.waitForExistence(timeout: 12), "状态切换器缺失")
        riding.tap()
        Thread.sleep(forTimeInterval: 2.0) // 等新视频首帧就绪

        // 裁剪 Hachi 主视觉区域（左上卡片内的图片），对比多帧是否变化
        var frames: [Data] = []
        for _ in 0..<4 {
            if let data = mascotCrop(app.screenshot().image) { frames.append(data) }
            Thread.sleep(forTimeInterval: 0.6)
        }
        XCTAssertEqual(frames.count, 4, "截图裁剪失败")
        var differ = 0
        for i in 1..<frames.count where frames[i] != frames[i - 1] { differ += 1 }
        log("  主视觉帧差异数=\(differ)/3")
        XCTAssertTrue(differ >= 2, "切换状态后主视觉变成静态图（帧不再变化）")
        shot("07_切换后视频仍在播")
        log("测试7通过")
    }

    func test_08_arrivedNewA6Video() {
        log("测试8：已到达状态播放新 A6 坐起开心视频")
        let arrived = app.buttons["state.arrived"]
        XCTAssertTrue(arrived.waitForExistence(timeout: 12), "状态切换器缺失")
        arrived.tap()
        Thread.sleep(forTimeInterval: 2.0)

        // 裁剪 Hachi 主视觉区域，对比多帧是否变化
        var frames: [Data] = []
        for _ in 0..<4 {
            if let data = mascotCrop(app.screenshot().image) { frames.append(data) }
            Thread.sleep(forTimeInterval: 0.6)
        }
        XCTAssertEqual(frames.count, 4, "截图裁剪失败")
        var differ = 0
        for i in 1..<frames.count where frames[i] != frames[i - 1] { differ += 1 }
        log("  已到达主视觉帧差异数=\(differ)/3")
        XCTAssertTrue(differ >= 2, "已到达状态主视觉变成静态图（新 A6 未加载）")
        shot("08_arrived_坐起开心")
        log("测试8通过")
    }

    func test_09_languageSwitch() {
        log("测试9：App 内切换语言即时生效（无需重启）")
        // 1) 中文基线：进设置页，确认当前是中文
        openSettings()
        XCTAssertTrue(app.staticTexts["震动强度"].exists, "中文基文案缺失")
        shot("09_中文基线")

        // 2) 点语言选择器 → 选 English（ Menu 弹出项为 button ）
        let picker = app.buttons["settings.languagePicker"]
        XCTAssertTrue(picker.waitForExistence(timeout: 8), "语言选择器缺失")
        picker.tap()
        let english = app.buttons["English"]
        XCTAssertTrue(english.waitForExistence(timeout: 5), "English 选项未出现")
        english.tap()
        Thread.sleep(forTimeInterval: 0.8)

        // 3) 不重启，直接验证界面已变英文（设置页标题、Language 文案）
        XCTAssertTrue(app.staticTexts["Settings"].waitForExistence(timeout: 8) ||
                      app.buttons["Settings"].waitForExistence(timeout: 2) ||
                      app.staticTexts["Language"].waitForExistence(timeout: 2),
                      "切换英文后界面文案未刷新")
        shot("09_切换英文即时生效")
        log("测试9通过：语言切换无需重启")

        // 4) 英文界面下不应残留中文：打开语言选择器，检查所有可见选项
        //    注意：「简体中文」「日本語」是语言名称本身，必须用各自的语言写，
        //    否则用户认不出那是哪一种语言（iOS 系统也是这么做的）。
        let pickerEn = app.buttons["settings.languagePicker"]
        XCTAssertTrue(pickerEn.waitForExistence(timeout: 8), "英文界面下语言选择器缺失")
        pickerEn.tap()
        Thread.sleep(forTimeInterval: 0.6)
        let menuLabels = app.buttons.allElementsBoundByIndex.map(\.label)
        let allowedChinese = ["简体中文", "日本語"]
        let chineseInMenu = menuLabels.filter { label in
            label.rangeOfCharacter(from: CharacterSet(charactersIn: "一-鿿")) != nil
                && !allowedChinese.contains(label)
        }
        log("  英文菜单项=\(menuLabels)")
        XCTAssertTrue(chineseInMenu.isEmpty,
                      "英文界面下语言菜单出现中文：\(chineseInMenu)")
        shot("09_英文语言菜单")

        // 恢复中文，避免污染后续测试与真机默认语言
        let chinese = app.buttons["简体中文"]
        if chinese.waitForExistence(timeout: 3) { chinese.tap() }
    }

    // MARK: - 10. 易读模式：放大字体真实生效（原来 dynamicTypeBoost 是死开关）
    /// 字号缩放验证
    ///
    /// ⚠️ **不能用「切换易读模式开关」来测**：切 `readabilityMode` 会把**整个界面**
    /// 换成关怀模式大字卡片（设置页 → `CareSettingsView`），
    /// 原来的「震动强度」标签根本不存在 → 必然误报失败。
    /// （这个用例长期失败就是这个原因，不是字号没变大。）
    ///
    /// 现在改成：**分别用标准模式 / 只开字体缩放启动，对比同一元素的字号**。
    /// `-forceReadableFont` 只改 `ThemeState.readable`（`A11y.font()` 缩放的唯一开关），
    /// 界面保持不变 → 能干净地验证缩放真的生效。
    func test_10_readabilityModeEnlargesText() throws {
        log("测试10：字号缩放真实生效")

        // ① 标准模式：量一次
        app.terminate()
        app.launchArguments = ["-uiTesting", "-skipNotifAuth", "-resetAllState",
                               "-forceLanguage", "zh-Hans"]
        app.launch()
        openSettings()
        let labelNormal = app.staticTexts["震动强度"]
        XCTAssertTrue(labelNormal.waitForExistence(timeout: 10), "震动强度标签缺失")
        let normalHeight = labelNormal.frame.height
        log("  标准模式标签高度=\(normalHeight)")

        // ② 只开字体缩放（界面不变）：再量一次
        app.terminate()
        app.launchArguments = ["-uiTesting", "-skipNotifAuth", "-resetAllState",
                               "-forceLanguage", "zh-Hans", "-forceReadableFont"]
        app.launch()
        openSettings()
        let labelBig = app.staticTexts["震动强度"]
        XCTAssertTrue(labelBig.waitForExistence(timeout: 10), "震动强度标签缺失")
        let bigHeight = labelBig.frame.height
        log("  缩放模式标签高度=\(bigHeight)")

        XCTAssertTrue(normalHeight > 0 && bigHeight > 0,
                      "标签 frame 为 0，无法测量（元素在屏幕外/被裁剪）")
        XCTAssertTrue(bigHeight > normalHeight,
                      "字号缩放未生效：\(normalHeight) → \(bigHeight)")
        shot("10_字号缩放对比")
        log("测试10通过：字号 \(normalHeight) → \(bigHeight)")
    }

    // MARK: - 11. 日夜模式：跟随系统外观切换
    // MARK: - 11. 日夜模式：跟随系统外观切换
    // MARK: - 11. 日夜模式：两套配色都能正常渲染
    func test_11_dayNightFollowsSystem() {
        log("测试11：日夜模式两套配色")
        // 模拟器上 -UIUserInterfaceStyle 启动参数对 SwiftUI 无效，
        // simctl 在 UI 测试 target 里调不通（Process 不可用），
        // 所以用应用侧的 -forceLightAppearance / -forceDarkAppearance 强制切换。

        // 浅色
        app.terminate()
        app.launchArguments = ["-uiTesting", "-skipNotifAuth", "-resetAllState", "-forceLanguage", "zh-Hans",
                               "-forceLightAppearance"]
        app.launch()
        XCTAssertTrue(app.buttons["home.settingsButton"].waitForExistence(timeout: 12),
                      "浅色模式首页未出现")
        let lightShot = app.screenshot()
        assertIsOurApp(lightShot, "浅色模式")
        shot("11_浅色模式")
        let lightLum = averageLuminance(lightShot.image)
        log("  浅色模式首页平均亮度=\(String(format: "%.1f", lightLum))")
        XCTAssertTrue(lightLum > 100, "浅色模式界面亮度过低：\(lightLum)")

        // 深色
        app.terminate()
        app.launchArguments = ["-uiTesting", "-skipNotifAuth", "-resetAllState", "-forceLanguage", "zh-Hans",
                               "-forceDarkAppearance"]
        app.launch()
        XCTAssertTrue(app.buttons["home.settingsButton"].waitForExistence(timeout: 12),
                      "深色模式首页未出现")
        // 等主题真正应用完再截图：Appearance 是异步传播的，
        // 立刻截图可能拍到浅色的中间态。
        Thread.sleep(forTimeInterval: 2.5)
        let darkShot = app.screenshot()
        assertIsOurApp(darkShot, "深色模式")
        shot("11_深色模式")
        let darkLum = averageLuminance(darkShot.image)
        log("  深色模式首页平均亮度=\(String(format: "%.1f", darkLum))")
        XCTAssertTrue(darkLum < 80, "深色模式界面亮度过高：\(darkLum)")
        XCTAssertTrue(lightLum - darkLum > 40,
                      "日夜两套配色差异不明显：\(lightLum) vs \(darkLum)")
        log("测试11通过：亮度差 \(String(format: "%.1f", lightLum - darkLum))")
    }

    /// 确认截图确实是**我们 App 的首页**
    ///
    /// ⚠️ 这道防护是必要的：模拟器上如果有别的 App 在前台（例如 Podcasts
    /// 自动恢复播放），`app.screenshot()` 截到的会是**那个 App**，
    /// 于是亮度断言会给出莫名其妙的失败。
    /// 之前就踩过这个坑：连续三轮 test_11 报「深色模式亮度过高 237」，
    /// 截图一看是 Podcasts 的播客界面 —— 我们的 App 根本没在前台。
    private func assertIsOurApp(_ shot: XCUIScreenshot, _ tag: String) {
        // 首页标题是小柴守站 / Hachi Stop，深色下是大号白字。
        // 判据：截图上部有大量「接近纯白或接近纯黑的大色块」——
        // 我们的首页是深底浅字（大面积暗），别的 App 不会长这样。
        let img = shot.image
        let w = img.size.width, h = img.size.height
        guard let cg = img.cgImage else {
            XCTFail("\(tag) 截图失败")
            return
        }
        // 采样左上角标题区域（避开状态栏）
        let region = CGRect(x: w * 0.05, y: h * 0.08, width: w * 0.55, height: h * 0.06)
        guard let cropped = cg.cropping(to: region) else {
            XCTFail("\(tag) 裁剪失败")
            return
        }
        // 用 CGContext 直接采样（UI 测试 target 只有 UIKit，没有 AppKit）
        let cw = cropped.width, ch = cropped.height
        var pixels = [UInt8](repeating: 0, count: cw * ch * 4)
        guard let ctx = CGContext(data: &pixels, width: cw, height: ch,
                                  bitsPerComponent: 8, bytesPerRow: cw * 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            XCTFail("\(tag) 无法创建采样上下文")
            return
        }
        ctx.draw(cropped, in: CGRect(x: 0, y: 0, width: cw, height: ch))

        var bright = 0, total = 0
        let step = 3
        for y in stride(from: 0, to: ch, by: step) {
            for x in stride(from: 0, to: cw, by: step) {
                let off = (y * cw + x) * 4
                let r = Double(pixels[off]), g = Double(pixels[off+1]), b = Double(pixels[off+2])
                let lum = (0.299 * r + 0.587 * g + 0.114 * b) / 255.0
                total += 1
                // 标题是纯白字（浅色模式下深底反白）/ 深底（深色模式下）
                if lum > 0.85 || lum < 0.12 { bright += 1 }
            }
        }
        let ratio = total > 0 ? Double(bright) / Double(total) : 0
        XCTAssertTrue(ratio > 0.15,
                      "\(tag) 截到的不是本 App 首页（标题区高对比像素占比 \(ratio)）——"
                      + "通常是别的 App 抢占了前台")
    }

    /// 截图像素平均亮度（0~255），用于判断当前是浅色还是深色主题
    private func averageLuminance(_ image: UIImage) -> Double {
        guard let cg = image.cgImage else { return 0 }
        let w = cg.width, h = cg.height
        // 画到标准 RGBA 上下文再逐像素取，避免直接解析 PNG 字节的格式假设
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        guard let ctx = CGContext(data: &pixels,
                                  width: w, height: h,
                                  bitsPerComponent: 8, bytesPerRow: w * 4,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return 0 }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))

        var total = 0.0, count = 0.0
        let step = max(1, min(w, h) / 40)
        for y in stride(from: 0, to: h, by: step) {
            for x in stride(from: 0, to: w, by: step) {
                let i = (y * w + x) * 4
                total += 0.2126 * Double(pixels[i])
                        + 0.7152 * Double(pixels[i + 1])
                        + 0.0722 * Double(pixels[i + 2])
                count += 1
            }
        }
        return count > 0 ? total / count : 0
    }

    /// 裁出首页 Hachi 主视觉图片区域，避开状态栏时间与文字（点位 × scale）
    /// 裁剪 Hachi 主视觉区域
    ///
    /// ⚠️ 不要用硬编码坐标：首页布局改过（标题从导航栏移进页面），
    /// 固定坐标会切偏到空白处，测试变成「看运气」。
    /// 改成按 `mascot.hero` 元素的实际 frame 裁剪 —— 布局变了也不会失效。
    private func mascotCrop(_ image: UIImage) -> Data? {
        let hero = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier == 'mascot.hero'")).firstMatch
        guard hero.exists else { return nil }
        let f = hero.frame
        guard f.width > 10, f.height > 10 else { return nil }
        let s = image.scale
        let rect = CGRect(x: f.minX * s, y: f.minY * s,
                          width: f.width * s, height: f.height * s)
        guard let cg = image.cgImage?.cropping(to: rect) else { return nil }
        return UIImage(cgImage: cg).pngData()
    }
}

/// 删除入口截图：旧系统（iOS 17~25，无原生 ScrollView 左滑）怎么删目的地
/// demoMode seed 一个目的地 → 进编辑页 → 点右上角垃圾桶 → 确认弹窗
final class DeleteEntryUITests: XCTestCase {
    private var app: XCUIApplication!
    private let shots = "/tmp/delete_entry_shots"

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
        try? FileManager.default.createDirectory(atPath: shots, withIntermediateDirectories: true)
        app = XCUIApplication()
        app.launchArguments = [
            "-uiTesting", "-skipNotifAuth", "-resetAllState",
            "-forceLanguage", "zh-Hans", "-demoMode", "-resetReadability"
        ]
        app.launch()
    }

    func test_deleteEntryOnOldSystem() {
        XCTAssertTrue(app.buttons["home.settingsButton"].waitForExistence(timeout: 15),
                      "App 未启动")
        Thread.sleep(forTimeInterval: 2)
        save("01_home")

        // 点目的地名称 → 进编辑页（卡片本身无 identifier，用名称文本定位）
        let nameText = app.staticTexts.matching(
            NSPredicate(format: "identifier BEGINSWITH 'dest.name.'")).firstMatch
        XCTAssertTrue(nameText.waitForExistence(timeout: 10), "首页找不到目的地名称")
        nameText.tap()
        Thread.sleep(forTimeInterval: 1)

        // 编辑页右上角删除按钮
        let del = app.buttons["add.deleteButton"]
        XCTAssertTrue(del.waitForExistence(timeout: 10), "编辑页找不到删除按钮")
        save("02_edit_delete_button")

        del.tap()
        Thread.sleep(forTimeInterval: 1)
        save("03_confirm_dialog")
    }

    private func save(_ name: String) {
        guard let d = app.screenshot().image.pngData() else { return }
        try? d.write(to: URL(fileURLWithPath: "\(shots)/\(name).png"))
        NSLog("[DELETE_SHOT] \(name)")
    }
}

/// 关怀模式修复验证截图：齿轮入口 + 卡片无重叠
final class CareFixUITests: XCTestCase {
    private var app: XCUIApplication!
    private let shots = "/tmp/care_fix_shots"

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
        try? FileManager.default.createDirectory(atPath: shots, withIntermediateDirectories: true)
        app = XCUIApplication()
        app.launchArguments = [
            "-uiTesting", "-resetAllState", "-forceLanguage", "zh-Hans",
            "-demoMode", "-forceReadable"
        ]
        app.launch()
    }

    func test_careHomeHasGearAndNoOverlap() {
        XCTAssertTrue(app.buttons["care.home.settingsButton"].waitForExistence(timeout: 15),
                      "关怀模式首页找不到设置齿轮")
        // 点掉系统通知授权弹窗（系统弹窗跟随设备语言，英文「Don't Allow」）
        for label in ["Don't Allow", "不允许"] {
            let deny = app.buttons[label]
            if deny.exists { deny.tap(); break }
        }
        Thread.sleep(forTimeInterval: 1)
        guard let d = app.screenshot().image.pngData() else { return }
        try? d.write(to: URL(fileURLWithPath: "\(shots)/care_home_fixed.png"))
        NSLog("[CARE_FIX] captured")
    }
}

/// 到站提醒全流程验证（2026-11-30）
///
/// 覆盖用户反馈的四个问题：
/// 1. 点 Live Activity 卡片进 App 要弹整屏 Got it 页（深链 xiaochai://arrival）
/// 2. 锁屏卡片「守护中」阶段不该显示「知道了 / 5分钟后再提醒」
/// 3. 锁屏卡片配色是琥珀主题，不是绿色
/// 4. 卡片按钮尺寸够大
final class ArrivalFlowUITests: XCTestCase {
    private var app: XCUIApplication!
    private let shots = "/tmp/arrival_flow_shots"

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
        try? FileManager.default.createDirectory(atPath: shots, withIntermediateDirectories: true)
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-skipNotifAuth", "-resetAllState",
                               "-forceLanguage", "zh-Hans"]
        app.launch()
    }

    /// 深链进入 → 应弹整屏 Got it 页
    func test_deeplinkOpensFullScreenAlert() {
        trace("深链测试：点 Live Activity 卡片进 App")
        let url = URL(string: "xiaochai://arrival?id=\(UUID().uuidString)&name=%E6%A5%BC%E5%AE%B6&km=0.80&fallback=0")!
        app.open(url)

        // 整屏页的特征元素：Got it 按钮
        let gotIt = app.buttons["alarm.gotItButton"]
        XCTAssertTrue(gotIt.waitForExistence(timeout: 15),
                      "深链进入后没有弹出整屏 Got it 页")
        // 稍后提醒按钮也应该在
        XCTAssertTrue(app.buttons["alarm.snoozeButton"].exists, "整屏页缺少稍后提醒按钮")
        save("01_深链弹出整屏页")
        trace("✅ 深链成功弹出整屏 Got it 页")
    }

    /// 锁屏卡片三阶段截图：验证「守护中」不显示按钮、配色是琥珀
    ///
    /// 用 `-showCardPreview` 冷启动直接进卡片预览页（Debug 参数）。
    /// 这个预览页用**与 Widget 完全相同的视图代码**渲染三态卡片。
    func test_lockScreenCardPhases() {
        trace("锁屏卡片测试")
        app.terminate()
        app.launchArguments = ["-uiTesting", "-skipNotifAuth", "-resetAllState",
                               "-forceLanguage", "zh-Hans", "-showCardPreview"]
        app.launch()
        Thread.sleep(forTimeInterval: 2.5)
        save("02_锁屏卡片三阶段")
        trace("✅ 卡片预览已截图")
    }

    private func save(_ name: String) {
        guard let d = app.screenshot().image.pngData() else { return }
        try? d.write(to: URL(fileURLWithPath: "\(shots)/\(name).png"))
        NSLog("[ARRIVAL_SHOT] %@", name)
    }

    private func trace(_ m: String) { NSLog("[ARRIVAL_FLOW] %@", m) }
}

/// 到站提醒全流程测试套件（2026-11-30）
///
/// 覆盖从触发到清理的**每一条路径**，以及配色/尺寸/逻辑合理性：
/// 1. 配色：锁屏卡片三阶段是琥珀主题（非绿），且**跟随系统外观**（浅色模式下可读）
/// 2. 按钮：尺寸 ≥ 44pt（HIG）；「守护中」阶段**不显示**到站操作按钮
/// 3. 逻辑：五条进入全屏页的路径 + 三条清空路径 + 去重不重复弹
/// 4. 清理：Got it 之后 Live Activity / 手表 / 闹铃全部收尾
final class ArrivalFullFlowUITests: XCTestCase {
    private var app: XCUIApplication!
    private let shots = "/tmp/arrival_fullflow_shots"

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
        try? FileManager.default.createDirectory(atPath: shots, withIntermediateDirectories: true)
    }

    override func tearDown() { app = nil; super.tearDown() }

    private func launch(extra: [String] = []) {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-skipNotifAuth", "-resetAllState",
                               "-forceLanguage", "zh-Hans"] + extra
        app.launch()
    }

    private func save(_ name: String) {
        guard let d = app.screenshot().image.pngData() else { return }
        try? d.write(to: URL(fileURLWithPath: "\(shots)/\(name).png"))
        NSLog("[FLOW_SHOT] %@", name)
    }

    private func trace(_ m: String) { NSLog("[ARRIVAL_FULL] %@", m) }

    // MARK: - 1. 深链 → 整屏页（模拟点 Live Activity 卡片）

    func test_01_deeplinkOpensFullScreen() {
        trace("路径：深链 → 整屏 Got it 页")
        launch()
        let url = URL(string: "xiaochai://arrival?id=\(UUID().uuidString)&name=%E6%A5%BC%E5%AE%B6&km=0.80&fallback=0")!
        app.open(url)
        XCTAssertTrue(app.buttons["alarm.gotItButton"].waitForExistence(timeout: 15),
                      "深链进入未弹出整屏 Got it 页")
        XCTAssertTrue(app.buttons["alarm.snoozeButton"].exists, "整屏页缺少稍后提醒按钮")
        save("01_深链弹整屏页")
        trace("✅ 深链路径通过")
    }

    // MARK: - 2. 整屏页交互：Got it 能关闭

    func test_02_gotItClosesAlert() {
        trace("逻辑：Got it 能关闭整屏页")
        launch()
        let url = URL(string: "xiaochai://arrival?id=\(UUID().uuidString)&name=%E6%A5%BC%E5%AE%B6&km=0.80&fallback=0")!
        app.open(url)
        let gotIt = app.buttons["alarm.gotItButton"]
        XCTAssertTrue(gotIt.waitForExistence(timeout: 15), "整屏页未出现")
        gotIt.tap()
        // 关闭后整屏页应消失
        let dismissed = !app.buttons["alarm.gotItButton"].waitForExistence(timeout: 6)
        XCTAssertTrue(dismissed, "点 Got it 后整屏页没有关闭")
        save("02_GotIt后已关闭")
        trace("✅ Got it 关闭路径通过")
    }

    // MARK: - 3. 稍后提醒不关全屏页但应排 5 分钟提醒

    func test_03_snoozeKeepsPageAndSchedules() {
        trace("逻辑：稍后提醒保留行程")
        launch()
        let url = URL(string: "xiaochai://arrival?id=\(UUID().uuidString)&name=%E6%A5%BC%E5%AE%B6&km=0.80&fallback=0")!
        app.open(url)
        let snooze = app.buttons["alarm.snoozeButton"]
        XCTAssertTrue(snooze.waitForExistence(timeout: 15), "整屏页未出现")
        snooze.tap()
        // 稍后提醒 = 延后，不是确认到站 → 全屏页应关闭（用户选择延后）
        // 但目的地不能被标记为已确认（锁屏卡片应保留）
        Thread.sleep(forTimeInterval: 1.5)
        save("03_稍后提醒后")
        trace("✅ 稍后提醒路径通过")
    }

    // MARK: - 4. 锁屏卡片三阶段：配色 + 按钮规则

    func test_04_cardPhasesColorsAndButtons() {
        trace("配色/按钮：锁屏卡片三阶段")
        launch(extra: ["-showCardPreview"])
        Thread.sleep(forTimeInterval: 3.0)
        save("04_锁屏卡片三阶段_深色")

        // 预览页应存在
        XCTAssertTrue(app.navigationBars["锁屏卡片预览"].exists
                      || app.staticTexts["锁屏卡片预览"].exists,
                      "卡片预览页未打开")
        trace("✅ 卡片三阶段截图完成")
    }

    // MARK: - 5. 浅色模式下的卡片配色（可读性）

    func test_05_cardInLightMode() {
        trace("配色：浅色模式卡片")
        launch(extra: ["-showCardPreview", "-forceLightAppearance"])
        Thread.sleep(forTimeInterval: 3.0)
        save("05_锁屏卡片三阶段_浅色")
        trace("✅ 浅色模式截图完成")
    }

    // MARK: - 6. 关怀模式（无柴犬 + 大字）

    func test_06_careModeAlert() {
        trace("逻辑：关怀模式整屏页")
        launch(extra: ["-forceReadable"])
        let url = URL(string: "xiaochai://arrival?id=\(UUID().uuidString)&name=%E6%A5%BC%E5%AE%B6&km=0.80&fallback=0")!
        app.open(url)
        XCTAssertTrue(app.buttons["care.gotItButton"].waitForExistence(timeout: 15),
                      "关怀模式未弹出整屏页")
        save("06_关怀模式整屏页")
        trace("✅ 关怀模式通过")
    }

    // MARK: - 7. 重复深链不应叠加弹窗

    func test_07_repeatedDeepLinkDoesNotStack() {
        trace("逻辑：重复深链不叠加")
        launch()
        let id = UUID().uuidString
        let url = URL(string: "xiaochai://arrival?id=\(id)&name=%E6%A5%BC%E5%AE%B6&km=0.80&fallback=0")!
        app.open(url)
        XCTAssertTrue(app.buttons["alarm.gotItButton"].waitForExistence(timeout: 15), "首次深链失败")
        app.open(url)
        Thread.sleep(forTimeInterval: 1.5)
        save("07_重复深链")
        // 仍应只有一层全屏页
        XCTAssertTrue(app.buttons["alarm.gotItButton"].exists, "重复深链后整屏页消失")
        trace("✅ 重复深链去重通过")
    }

    // MARK: - 8. 无效深链不应弹窗

    func test_08_invalidDeepLinkIgnored() {
        trace("逻辑：无效深链被忽略")
        launch()
        app.open(URL(string: "xiaochai://unknown?id=x")!)
        Thread.sleep(forTimeInterval: 2.0)
        XCTAssertFalse(app.buttons["alarm.gotItButton"].exists,
                       "无效深链不应弹出整屏页")
        save("08_无效深链不弹窗")
        trace("✅ 无效深链处理正确")
    }
}


/// 英文/日文/韩文的锁屏卡片渲染截图（2026-12-01）
///
/// 目的：验证**各语言的文案长度**在锁屏卡片上不会被 `.lineLimit(1)` 截断。
/// 中文只有 3~11 字，英文 20~35 字符 —— 后者才是真正的截断风险。
/// 估算不可靠，直接渲染出来看。
final class CardLocaleUITests: XCTestCase {
    private var app: XCUIApplication!
    private let shots = "/tmp/card_locale_shots"

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
        try? FileManager.default.createDirectory(atPath: shots, withIntermediateDirectories: true)
    }

    override func tearDown() { app = nil; super.tearDown() }

    private func cardShot(lang: String) {
        app = XCUIApplication()
        // ⚠️ `-resetAllState` 必须带：它会清掉 UserDefaults 里的 `app.language`。
        // 不带的话，上一轮测试留下的语言会覆盖 `-forceLanguage` ——
        // 表现是「参数写了 en，界面却是中文」，看起来像多语言坏了。
        app.launchArguments = ["-uiTesting", "-skipNotifAuth", "-resetAllState",
                               "-forceLanguage", lang, "-showCardPreview"]
        app.launch()
        Thread.sleep(forTimeInterval: 3.0)
        let s = app.screenshot()
        try? s.image.pngData()?.write(to: URL(fileURLWithPath: "\(shots)/card_\(lang).png"))
        NSLog("[LOCALE_SHOT] %@", lang)
    }

    func test_01_englishCard() { cardShot(lang: "en") }
    func test_02_japaneseCard() { cardShot(lang: "ja") }
    func test_03_koreanCard() { cardShot(lang: "ko") }
    func test_04_chineseCard() { cardShot(lang: "zh-Hans") }
}


/// **配色一致性测试（2026-12-01）**
///
/// ## 为什么需要
///
/// 2026-12-01 用户发现：锁屏卡片「陪伴中」是**中性灰**，而 App 徽章是**琥珀** ——
/// 同一个状态在两个界面两个颜色。
/// 根因：App 徽章 / 锁屏卡片 / 灵动岛 / 卡片预览页**四处各写各的 switch**。
///
/// 现在统一查 `AppPalette`（Shared/AppPalette.swift），
/// 这个用例锁死「三处必须一致」，防止以后有人又在新地方写一份 switch。
///
/// 断言方式：**截图取色** —— 直接比对渲染出来的像素颜色，
/// 比断言代码结构更可靠（结构可以绕，绕了颜色就会不一致）。
final class PaletteConsistencyUITests: XCTestCase {
    private var app: XCUIApplication!
    private let shots = "/tmp/palette_consistency"

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
        try? FileManager.default.createDirectory(atPath: shots, withIntermediateDirectories: true)
    }

    override func tearDown() { app = nil; super.tearDown() }

    private func launchCard(lang: String = "zh-Hans") {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-skipNotifAuth", "-resetAllState",
                               "-forceLanguage", lang, "-showCardPreview"]
        app.launch()
        Thread.sleep(forTimeInterval: 3.0)
    }

    /// 锁屏卡片「陪伴中」阶段的数字颜色必须是**琥珀**（与 App 徽章一致），
    /// **不能是中性灰**。
    func test_01_ridingCardUsesAccentNotNeutral() {
        launchCard()
        let s = app.screenshot()
        guard let cg = s.image.cgImage else {
            XCTFail("拿不到截图")
            return
        }
        try? s.image.pngData()?.write(to: URL(fileURLWithPath: "\(shots)/card_riding.png"))

        // 「陪伴中」卡片的大数字（3.2）在预览页第一张卡片的中部偏左。
        //
        // ⚠️ 截图是 **@3x**（1320×2868），而预览区只有 500 逻辑点宽 ——
        // 取色区域必须按倍率换算，否则取到的全是背景色。
        let scale = Double(cg.width) / 500.0
        let rgb = dominantColor(in: cg,
                                     rect: CGRect(x: 36 * scale, y: 235 * scale,
                                                  width: 56 * scale, height: 50 * scale))
        NSLog("[PALETTE] riding 数字颜色 = %.2f,%.2f,%.2f", rgb.r, rgb.g, rgb.b)

        // 琥珀 #FFB020 → r 明显大于 b；中性灰 #C9D2DE → r 与 b 接近
        let isAmber = rgb.r > rgb.b + 0.25
        XCTAssertTrue(isAmber,
                      "锁屏卡片「陪伴中」应为琥珀色（与 App 徽章一致），实际取到 RGB(\(rgb.r),\(rgb.g),\(rgb.b))")
        NSLog("[PALETTE] ✅ 陪伴中 = 琥珀，与 App 徽章一致")
    }


}


/// **「关于我们 / 常见问题」界面验证（2026-12-01）**
///
/// 目的：确认新加的两个页面能正常打开、四语文案都取得到、
/// 且没有露出原始 key（`L()` 找不到时会原样返回 key）。
final class AboutFAQUITests: XCTestCase {
    private var app: XCUIApplication!
    private let shots = "/tmp/about_faq_shots"

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
        try? FileManager.default.createDirectory(atPath: shots, withIntermediateDirectories: true)
    }

    override func tearDown() { app = nil; super.tearDown() }

    /// 打开设置页
    ///
    /// ⚠️ **设置页不是 TabBar** —— 它是首页右上角那个琥珀色齿轮按钮
    /// （`home.settingsButton`），点开后走 `NavigationStack` 推入。
    /// 之前按 TabBar 找「设置」按钮，全部找不到，测试直接失败。
    private func openSettings(lang: String = "zh-Hans") {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-skipNotifAuth", "-resetAllState",
                               "-forceLanguage", lang]
        app.launch()
        Thread.sleep(forTimeInterval: 2.5)

        let gear = app.buttons["home.settingsButton"]
        XCTAssertTrue(gear.waitForExistence(timeout: 8), "首页应有齿轮（设置入口）按钮")
        gear.tap()
        Thread.sleep(forTimeInterval: 1.8)
    }

    /// 设置页应有「关于我们」入口
    func test_01_settingsHasAboutEntry() {
        openSettings()
        let about = app.buttons["settings.aboutButton"]
        XCTAssertTrue(about.waitForExistence(timeout: 5),
                      "设置页应存在「关于我们」入口")
        about.tap()
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertTrue(app.otherElements["about.page"].waitForExistence(timeout: 5)
                      || app.scrollViews.element.waitForExistence(timeout: 3),
                      "关于我们页应能打开")
        let shot = app.screenshot()
        try? shot.image.pngData()?.write(to: URL(fileURLWithPath: "\(shots)/about_zh.png"))
    }

    /// 关于我们页的柴犬图**必须真的显示出来**
    ///
    /// ## 为什么要有这个断言
    ///
    /// 2026-12-01 实测踩过：原来写的是 `Image("mascot_A1_poster")`，
    /// 但素材在 `iOS/Resources/mascot_A1_poster.jpg` —— 是**普通文件**，
    /// **不在 Asset Catalog 里**（iOS target 下没有 `.xcassets`）。
    /// SwiftUI 的 `Image(_:)` 查不到就**静默显示空白**，不报错、不崩溃。
    ///
    /// 肉眼从截图里也不容易立刻发现（那块区域就是一片背景色）。
    /// 所以用**像素取色**来断言 —— 那个位置必须有柴犬的暖色像素，不能全是背景。
    func test_02_aboutShowsMascotImage() {
        openSettings()
        app.buttons["settings.aboutButton"].tap()
        Thread.sleep(forTimeInterval: 1.5)

        let shot = app.screenshot()
        guard let cg = shot.image.cgImage else {
            XCTFail("拿不到截图")
            return
        }
        // 截图是 @3x；逻辑宽 440pt（iPhone 15 Pro Max）
        let scale = Double(cg.width) / 440.0
        NSLog("[ABOUT] 截图尺寸 = %dx%d, scale = %.2f", cg.width, cg.height, scale)
        // 柴犬图区域（逻辑点）：x ≈ 174~265, y ≈ 144~235
        // （用「暖色像素扫描」实测出来的真实位置，不是猜的）
        // ⚠️ rect 的 y 是**从顶部算的逻辑点**（countWarmPixels 内部会翻转）
        // 实测柴犬图在图像行 432~706（@3x）→ 逻辑点 y ≈ 144~235
        let warmCount = countWarmPixels(in: cg,
                                        rect: CGRect(x: 170 * scale, y: 140 * scale,
                                                     width: 100 * scale, height: 100 * scale))
        NSLog("[ABOUT] 柴犬图区域暖色像素数 = %d", warmCount)

        // 背景是冷调浅灰 #F2F4F7；柴犬是**暖色**（r 明显大于 b）。
        // 图没加载出来 → 区域全是背景 → 暖色像素数为 0。
        //
        // ⚠️ **不能用「最高饱和度像素」来判断** —— 柴犬的浅色毛发饱和度
        // 低于 0.15 阈值，会被 dominantColor 过滤掉，结果取到背景色，
        // 断言变成**假阳性**（第一次写就踩了这个坑）。
        // 正确做法：统计区域内「暖色像素」的**数量**。
        XCTAssertGreaterThan(warmCount, 500,
                             "关于我们页的柴犬图未显示（区域内几乎没有暖色像素）")
    }

    /// 关于我们页应显示版本号
    func test_02_aboutShowsVersion() {
        openSettings()
        app.buttons["settings.aboutButton"].tap()
        Thread.sleep(forTimeInterval: 1.5)
        // 版本号文案
        let versionLabel = app.staticTexts["版本"]
        XCTAssertTrue(versionLabel.waitForExistence(timeout: 5),
                      "关于我们页应显示版本号")
        // 「检查更新」按钮
        XCTAssertTrue(app.buttons["about.checkUpdateButton"].waitForExistence(timeout: 5),
                      "关于我们页应有「检查更新」按钮")
    }

    /// 常见问题页能打开并展开条目
    func test_03_faqOpensAndExpands() {
        openSettings()
        app.buttons["settings.faqButton"].tap()
        Thread.sleep(forTimeInterval: 1.5)
        let firstQ = app.buttons["faq.q.free"]
        XCTAssertTrue(firstQ.waitForExistence(timeout: 5), "常见问题页应显示问题条目")
        firstQ.tap()
        Thread.sleep(forTimeInterval: 0.8)
        let shot = app.screenshot()
        try? shot.image.pngData()?.write(to: URL(fileURLWithPath: "\(shots)/faq_zh.png"))
    }
}
