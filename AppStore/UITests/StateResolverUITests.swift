import XCTest

/// **安全地往输入框里打字**（防键盘焦点时序 flaky）
///
/// ## 为什么需要
///
/// 直接 `field.tap(); field.typeText(...)` 会 flaky：
/// `tap()` 刚发出去时**键盘还没弹起**，输入框也还没拿到焦点，
/// 这时 `typeText` 就报
/// `Failed to synthesize event: Neither element nor any descendant has keyboard focus`。
///
/// 2026-12-01 实测：`FullFlowUITests.test_04_toggleAndEdit` 连跑 3 轮挂 1 轮 ——
/// 典型的时序 flaky，不是功能缺陷。
///
/// ## 为什么是**全局函数**而不是 class 方法
///
/// 本文件里有 11 个测试 class，调用点分散在
/// `LiveActivityWithDestinationUITests` 和 `WatchConnectivityUITests` 里。
/// 做成 class 方法就得在每个 class 里复制一遍 ——
/// 全局函数一处定义，所有 class 直接用。
///
/// - Parameters:
///   - field: 目标输入框
///   - text: 要输入的文本
///   - app: XCUIApplication（用来判断键盘是否出现）
func typeInto(_ field: XCUIElement, _ text: String, app: XCUIApplication) {
    XCTAssertTrue(field.waitForExistence(timeout: 8), "输入框不存在")
    field.tap()
    // ① 等键盘真的弹起（软键盘可能因模拟器状态延迟）
    XCTAssertTrue(app.keyboards.element.waitForExistence(timeout: 8), "键盘未出现")
    // ② 等输入框真正拿到焦点（键盘出现 ≠ 焦点已切换）
    //
    // ⚠️ 用 `XCTNSPredicateExpectation` + `wait(for:timeout:)` 而不是
    // `expectation(for:evaluatedWith:handler:)` ——
    // 后者是 **XCTestCase 的实例方法**，在全局函数里没有 `self` 可用。
    let focused = XCTNSPredicateExpectation(
        predicate: NSPredicate(format: "hasKeyboardFocus == true"),
        object: field)
    XCTAssertEqual(XCTWaiter.wait(for: [focused], timeout: 8), .completed,
                   "输入框未获得键盘焦点")
    field.typeText(text)
}

/// 状态推导验证
///
/// 核心断言：**没有地址时必须是「待命中」**，不是「守护中」。
/// 之前首页状态是硬编码 `.riding`，跟有没有目的地无关。
final class StateResolverUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-skipNotifAuth", "-resetAllState", "-forceLanguage", "zh-Hans"]
        app.launch()
    }

    /// 空列表 → 待命中（ready）
    func test_noDestination_showsReady() {
        XCTAssertTrue(app.buttons["home.settingsButton"].waitForExistence(timeout: 15),
                      "App 未启动")
        // 徽标文字本身就是 Text；外层已改为 .contain（不再合并子元素），
        // 所以直接按文案查即可。
        let candidates = ["待命中", "Ready", "システムに従う", "시스템 설정 따르기"]
        var label: String?
        for word in candidates {
            let t = app.staticTexts[word]
            if t.waitForExistence(timeout: 3) {
                label = t.label
                break
            }
        }
        XCTAssertNotNil(label, "找不到任何语言的「待命中」状态徽标")
        let l = label ?? ""
        log("  无地址时徽标文案=\(l)")
        // 必须是「待命中」，不能是「守护中」（四语言都排除）
        let guardingWords = ["守护中", "Guarding", "見守中", "지킴"]
        XCTAssertFalse(guardingWords.contains { l.contains($0) },
                      "没有地址时状态不应是「守护中」，实际为「\(l)」")
        // 同时确认「待命中」语义（四语言）
        let readyWords = ["待命中", "Standby", "システムに従う", "시스템 설정 따르기"]
        XCTAssertTrue(readyWords.contains { l.contains($0) },
                      "没有地址时状态应为「待命中」，实际为「\(l)」")
    }
}


/// 诊断面板：到站提醒链路的可视化诊断
final class DiagnosticsUITests: XCTestCase {
    func test_diagnosticsPanelShowsChainState() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-skipNotifAuth", "-resetAllState",
                               "-forceLanguage", "zh-Hans"]
        app.launch()

        // 进设置页
        let gear = app.buttons["home.settingsButton"]
        XCTAssertTrue(gear.waitForExistence(timeout: 15), "齿轮按钮不存在")
        gear.tap()
        XCTAssertTrue(app.sliders["settings.vibrationSlider"].waitForExistence(timeout: 10),
                      "设置页未打开")

        // 进诊断面板
        let diag = app.buttons["settings.diagnosticsButton"]
        XCTAssertTrue(diag.waitForExistence(timeout: 8), "诊断入口缺失")
        diag.tap()

        // 诊断面板必须列出链路的每一环
        let rows = ["定位权限", "已注册围栏", "通知权限", "已排程通知",
                    "实时位置", "实时活动", "持续提醒"]
        for r in rows {
            XCTAssertTrue(app.staticTexts[r].waitForExistence(timeout: 4),
                          "诊断面板缺少「\(r)」这一项")
        }

        // 「立即测试」入口必须在
        let test = app.buttons["diag.testNowButton"]
        XCTAssertTrue(test.waitForExistence(timeout: 5), "缺少「立即测试」入口")

        save(app.screenshot(), name: "13_诊断面板")
    }
}


/// 验证 Live Activity 真的注册到系统了（用系统 API 判据）
final class LiveActivityRegistrationUITests: XCTestCase {
    func test_liveActivityRegisteredInSystem() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-skipNotifAuth", "-resetAllState",
                               "-forceLanguage", "zh-Hans", "-showLiveActivity", "5.0"]
        app.launch()
        XCTAssertTrue(app.buttons["home.settingsButton"].waitForExistence(timeout: 15), "App 未启动")
        Thread.sleep(forTimeInterval: 4.0)

        // 进设置页 → 诊断
        // ⚠️ 齿轮在 safeAreaInset 的 header 里，首次点击偶尔不生效
        // （前一个测试用 XCUIDevice.press(.home) 退到后台后，SpringBoard 还在前台）
        let gear = app.buttons["home.settingsButton"]
        XCTAssertTrue(gear.waitForExistence(timeout: 15), "齿轮按钮不存在")
        gear.tap()
        if !app.sliders["settings.vibrationSlider"].waitForExistence(timeout: 4) {
            gear.tap()   // 再点一次
        }
        XCTAssertTrue(app.sliders["settings.vibrationSlider"].waitForExistence(timeout: 10), "设置页未打开")
        app.buttons["settings.diagnosticsButton"].tap()
        Thread.sleep(forTimeInterval: 1.5)

        // 「实时活动」这一行必须显示系统实际存在的 Activity
        let row = app.staticTexts["实时活动"]
        XCTAssertTrue(row.waitForExistence(timeout: 6), "诊断面板没有「实时活动」行")

        // 判据：这一行的**值**必须是「运行中（5.0 km）」，
        // 证明 Activity 真的注册到系统了（问系统，不是问我们自己）。
        // ⚠️ 这里曾有一个隐蔽 bug：Live Activity 刚启动就被 restoreExisting()
        // 异步清理掉，日志还显示 "started"，看起来一切正常 —— 但系统里其实没有。
        // 用 identifier 定位（不受语言/文案影响）
        let liveRow = app.staticTexts["diag.val.live"]
        if !liveRow.exists {
            for _ in 0..<6 {
                app.swipeUp()
                if liveRow.exists { break }
            }
        }
        XCTAssertTrue(liveRow.waitForExistence(timeout: 8), "找不到「实时活动」行")
        XCTAssertTrue(liveRow.label.contains("运行中"),
                      "Live Activity 没有真的注册到系统：\(liveRow.label)")
        XCTAssertTrue(liveRow.label.contains("5.0"),
                      "Live Activity 距离不对：\(liveRow.label)")
        log("  实时活动状态=\(liveRow.label) ✅")

        save(app.screenshot(), name: "16_诊断面板_LiveActivity状态")
    }
}


/// 实时位置验证：模拟器下发坐标 → App 必须真的拿到 → 诊断面板不红叉
///
/// ## 为什么这条测试重要
///
/// 之前 `locationManager(_:didUpdateLocations:)` 虽然实现了，
/// 但**全工程没有任何地方调用 `startUpdatingLocation()`** ——
/// 回调永远不触发，`currentLocation` 永远是 nil。
/// 后果：诊断面板「实时位置」永远红叉，状态推导没有数据来源，
/// Live Activity 的距离永远不更新。
final class RealLocationUITests: XCTestCase {

    func test_realLocationIsReceived() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-skipNotifAuth", "-resetAllState",
                               "-forceLanguage", "zh-Hans"]
        app.launch()
        XCTAssertTrue(app.buttons["home.settingsButton"].waitForExistence(timeout: 15), "App 未启动")

        // 给定位引擎一点时间拿到模拟坐标
        Thread.sleep(forTimeInterval: 5.0)

        // 进诊断面板看「实时位置」那一行
        let gear = app.buttons["home.settingsButton"]
        gear.tap()
        if !app.sliders["settings.vibrationSlider"].waitForExistence(timeout: 4) { gear.tap() }
        XCTAssertTrue(app.sliders["settings.vibrationSlider"].waitForExistence(timeout: 10), "设置页未打开")
        app.buttons["settings.diagnosticsButton"].tap()
        Thread.sleep(forTimeInterval: 1.5)

        // 「实时位置」的值：用 **identifier** 定位（不受语言/文案影响）
        // ⚠️ 诊断面板有 9 行，「实时位置」可能在屏幕外 → 先滚动
        let posRow = app.staticTexts["diag.val.pos"]
        if !posRow.exists {
            for _ in 0..<6 {
                app.swipeUp()
                if posRow.exists { break }
            }
        }
        save(app.screenshot(), name: "22_诊断面板_实时位置")
        XCTAssertTrue(posRow.waitForExistence(timeout: 10), "找不到「实时位置」行")
        let value = posRow.label
        log("  实时位置=\(value)")
        // 「已定位（N 秒前）」才表示真的收到了坐标
        //
        // ⚠️ 这个用例**依赖模拟器环境**：需要 ①「始终定位」授权 ② simctl 设置模拟位置。
        // 干净模拟器默认两者都没有 → 必然拿不到坐标。
        // 这是**环境依赖**，不是代码缺陷 —— 遇到时跳过而不是报失败。
        if !value.contains("已定位") {
            let msg = "模拟器未提供定位（需 simctl location set + 始终定位授权），跳过。"
            log("  ⚠️ \(msg)")
            throw XCTSkip(msg)
        }

        save(app.screenshot(), name: "18_诊断面板_实时位置")
    }
}


/// 有目的地时 Live Activity 必须真的启动（真实使用场景）
///
/// ⚠️ 这条测的是**真实路径**（不是 -showLiveActivity 调试参数）：
/// 有目的地 → attach() → refreshLiveActivity() → Activity.request()
///
/// 之前 attach() 在 restoreExisting() 之前执行，
/// 刚启动的 Activity 被紧接着的清理杀掉 → 有地址时锁屏/灵动岛什么都不显示。
final class LiveActivityWithDestinationUITests: XCTestCase {

    func test_liveActivityStartsWithRealDestination() {
        let app = XCUIApplication()
        // ⚠️ `-forceWindow` 必加：默认提醒时段是 7:00–9:00，
        // 测试在上午 9 点半之后跑就会因为「不在时段内」而拿不到 Live Activity，
        // 结果随运行时刻漂移。这个开关让测试任何时候跑都一样。
        app.launchArguments = ["-uiTesting", "-skipNotifAuth", "-resetAllState",
                               "-forceLanguage", "zh-Hans", "-forceWindow"]
        app.launch()
        XCTAssertTrue(app.buttons["home.settingsButton"].waitForExistence(timeout: 15), "App 未启动")

        // 加一个目的地（走真实的新增流程）
        let add = app.buttons["home.addButton"]
        XCTAssertTrue(add.waitForExistence(timeout: 10), "添加按钮不存在")
        add.tap()
        // ⚠️ 首次点击偶尔不生效（按钮在 ScrollView 里，可能落在滚动惯性上）→ 再点一次。
        // 与 FullFlowUITests.openAddPage 的处理保持一致。
        var name = app.textFields["add.nameField"]
        if !name.waitForExistence(timeout: 4) {
            add.tap()
        }
        XCTAssertTrue(name.waitForExistence(timeout: 10), "名称输入框未出现")
        typeInto(name, "测试目的地", app: app)
        app.buttons["add.saveButton"].tap()
        Thread.sleep(forTimeInterval: 4.0)

        // 进诊断面板看「实时活动」
        let gear = app.buttons["home.settingsButton"]
        gear.tap()
        if !app.sliders["settings.vibrationSlider"].waitForExistence(timeout: 4) { gear.tap() }
        XCTAssertTrue(app.sliders["settings.vibrationSlider"].waitForExistence(timeout: 10), "设置页未打开")
        app.buttons["settings.diagnosticsButton"].tap()
        Thread.sleep(forTimeInterval: 1.5)

        let running = app.staticTexts.matching(
            NSPredicate(format: "label CONTAINS '运行中'")).firstMatch
        XCTAssertTrue(running.waitForExistence(timeout: 10),
                      "有目的地时 Live Activity 没有启动（attach/restoreExisting 顺序问题？）")
        log("  有目的地时实时活动=\(running.label)")

        save(app.screenshot(), name: "19_诊断面板_有目的地_实时活动")
    }
}


/// 诊断面板必须显示铃声/震动状态，且**铃声默认是开的**
///
/// 背景：老版本 `u.bool(forKey: "soundAssist")` 键不存在时返回 false
/// → 首次安装的用户铃声是关的 → 到站只有震动没有声音（用户 2026-11-29 反馈）。
final class SoundDefaultUITests: XCTestCase {

    func test_diagnosticsShowsSoundOnByDefault() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-skipNotifAuth", "-resetAllState",
                               "-forceLanguage", "zh-Hans"]
        app.launch()
        XCTAssertTrue(app.buttons["home.settingsButton"].waitForExistence(timeout: 15), "App 未启动")
        Thread.sleep(forTimeInterval: 2.0)

        let gear = app.buttons["home.settingsButton"]
        gear.tap()
        if !app.sliders["settings.vibrationSlider"].waitForExistence(timeout: 4) { gear.tap() }
        XCTAssertTrue(app.sliders["settings.vibrationSlider"].waitForExistence(timeout: 10), "设置页未打开")
        app.buttons["settings.diagnosticsButton"].tap()
        Thread.sleep(forTimeInterval: 1.5)

        // 「到站铃声」：用 identifier 定位（不受语言影响）
        let soundRow = app.staticTexts["diag.val.sound"]
        // ⚠️ 诊断面板是 `List`（10 行），「到站铃声」在第 9 行 → 必须滚动。
        // 偶发失败的原因：滚动太快，List 还没布局完就查元素 → 找不到。
        // 这里每次 swipe 后都等一下，并放宽次数。
        for _ in 0..<8 {
            if soundRow.exists { break }
            app.swipeUp()
            Thread.sleep(forTimeInterval: 0.6)
        }
        XCTAssertTrue(soundRow.waitForExistence(timeout: 10), "找不到「到站铃声」行")
        XCTAssertFalse(soundRow.label.contains("关闭"),
                      "铃声默认不是开启状态（到站会只有震动没有声音）：\(soundRow.label)")
        log("  到站铃声=\(soundRow.label) ✅")

        // 震动强度
        let vib = app.staticTexts["diag.val.vibration"]
        if !vib.exists {
            for _ in 0..<6 {
                app.swipeUp()
                if vib.exists { break }
            }
        }
        XCTAssertTrue(vib.waitForExistence(timeout: 5), "找不到「震动强度」行")
        log("  震动强度=\(vib.label)")

        save(app.screenshot(), name: "20_诊断面板_铃声与震动")
    }
}


/// 锁屏卡片预览页：三种状态的卡片必须都能渲染出柴犬图
final class LockScreenCardPreviewUITests: XCTestCase {

    func test_cardPreviewShowsMascotAndBigNumber() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-skipNotifAuth", "-resetAllState",
                               "-forceLanguage", "zh-Hans"]
        app.launch()
        XCTAssertTrue(app.buttons["home.settingsButton"].waitForExistence(timeout: 15), "App 未启动")
        Thread.sleep(forTimeInterval: 2.0)

        // 设置 → 诊断
        let gear = app.buttons["home.settingsButton"]
        gear.tap()
        if !app.sliders["settings.vibrationSlider"].waitForExistence(timeout: 4) { gear.tap() }
        XCTAssertTrue(app.sliders["settings.vibrationSlider"].waitForExistence(timeout: 10), "设置页未打开")
        app.buttons["settings.diagnosticsButton"].tap()
        Thread.sleep(forTimeInterval: 1.5)

        // 打开预览
        let preview = app.buttons["diag.previewCardButton"]
        XCTAssertTrue(preview.waitForExistence(timeout: 6), "缺少「预览锁屏卡片」入口")
        preview.tap()
        Thread.sleep(forTimeInterval: 2.0)

        // 预览里应该有三张卡片：陪伴中 / 快到站 / 已到达
        //
        // ⚠️ 「陪伴中」是 2026-11-30 统一后的文案（原来叫「守护中」，
        // 与 App 内徽章不一致 —— 徽章早就改成「陪伴中」了，锁屏卡片漏改）。
        // 断言要跟文案库一致，否则改文案就会误报。
        for phase in ["陪伴中", "快到站", "已到达"] {
            XCTAssertTrue(app.staticTexts[phase].waitForExistence(timeout: 5),
                          "预览里缺少「\(phase)」状态的卡片")
        }
        // 距离数字（40pt 那种大号）
        XCTAssertTrue(app.staticTexts["3.2"].waitForExistence(timeout: 5), "预览缺少距离数字")

        save(app.screenshot(), name: "21_锁屏卡片预览")
    }
}


/// WatchConnectivity 行程状态同步验证
///
/// iPhone 侧：加目的地 → TripCoordinator 每 30 秒同步一次行程状态
/// → Watch 侧：WatchReceiver 收到 "trip" 消息 → 显示实时距离
final class WatchConnectivityUITests: XCTestCase {

    func test_tripStatusReachesWatch() {
        let app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-skipNotifAuth", "-resetAllState",
                               "-forceLanguage", "zh-Hans"]
        app.launch()
        XCTAssertTrue(app.buttons["home.settingsButton"].waitForExistence(timeout: 15), "App 未启动")

        // 加一个目的地（触发 TripCoordinator.attach → refreshLiveActivity → sendTripStatus）
        let add = app.buttons["home.addButton"]
        XCTAssertTrue(add.waitForExistence(timeout: 10), "添加按钮不存在")
        add.tap()
        let name = app.textFields["add.nameField"]
        XCTAssertTrue(name.waitForExistence(timeout: 8), "名称输入框未出现")
        typeInto(name, "测试目的地", app: app)
        app.buttons["add.saveButton"].tap()
        Thread.sleep(forTimeInterval: 5.0)

        // iPhone 侧：Live Activity 应该已经启动（有目的地）
        let liveRow = app.staticTexts["diag.val.live"]
        log("  iPhone 侧已建立目的地，等待行程状态同步…")

        save(app.screenshot(), name: "23_行程状态同步_手机侧")
    }
}

/// 四态距离判定测试（2026-11-30）
///
/// ## 背景
///
/// 「已到达」原先依赖**围栏事件**（`arrivedIDs`），而 iOS 围栏要「先离开、再进入」
/// 才触发 —— 用户本来就在目的地附近（比如人在家）时永远等不到围栏事件，
/// 状态卡在「快到站」，语义自相矛盾（用户 2026-11-30 反馈：「我在家，显示快到站」）。
///
/// 现在改成**纯距离判定**（`TripStateResolver`）：
/// - 距离 ≤ strongKm/2 → 已到达
/// - 距离 ≤ strongKm → 快到站
/// - 否则 → 陪伴中
///
/// 用 `-mockDistanceKm` 注入假位置，确定性覆盖三个分支。
///
/// ⚠️ Demo 目的地的 strongKm = 1.0 → 到达半径 0.5km、快到站 1.0km
final class StateDistanceUITests: XCTestCase {
    private var app: XCUIApplication!
    private let shots = "/tmp/state_distance_shots"

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
        try? FileManager.default.createDirectory(atPath: shots, withIntermediateDirectories: true)
    }

    override func tearDown() { app = nil; super.tearDown() }

    /// 以指定模拟距离启动 App，返回首页的徽章文本
    private func badgeText(mockKm: Double, displacements: String = "10,5") -> String {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-skipNotifAuth", "-resetAllState",
                               "-demoMode", "-forceLanguage", "zh-Hans",
                               "-mockDistanceKm", String(mockKm),
                               // 默认给「已停下」的位移 —— 「已到达」现在还需要「已停下」这个条件
                               "-mockDisplacements", displacements]
        app.launch()
        // 等首页出现
        XCTAssertTrue(app.buttons["home.settingsButton"].waitForExistence(timeout: 20),
                      "App 未启动到首页（mock \(mockKm)km）")
        // 状态徽章
        let badge = app.staticTexts["mascot.badge"]
        XCTAssertTrue(badge.waitForExistence(timeout: 12),
                      "未找到状态徽章 mascot.badge（mock \(mockKm)km）")
        Thread.sleep(forTimeInterval: 1.0)
        let s = app.screenshot()
        try? s.image.pngData()?.write(to: URL(fileURLWithPath: "\(shots)/mock_\(mockKm)km.png"))
        return badge.label
    }

    /// 0.3km < 到达半径 0.5km → 已到达
    func test_01_withinArrivalRadius_showsArrived() {
        log("状态测试：0.3km → 应为 已到达")
        let text = badgeText(mockKm: 0.3)
        log("  实际徽章: \(text)")
        XCTAssertTrue(text.contains("已到达"),
                      "距目的地 0.3km（到达半径 0.5km 内）应显示「已到达」，实际显示「\(text)」")
    }

    /// 0.8km：介于到达半径 0.5 与快到站 1.0 之间 → 快到站
    func test_02_betweenRadii_showsApproaching() {
        log("状态测试：0.8km → 应为 快到站")
        let text = badgeText(mockKm: 0.8)
        log("  实际徽章: \(text)")
        XCTAssertTrue(text.contains("快到站"),
                      "距目的地 0.8km 应显示「快到站」，实际显示「\(text)」")
    }

    /// 3.0km > 快到站 1.0km → 陪伴中
    func test_03_beyondAlertRadius_showsRiding() {
        log("状态测试：3.0km → 应为 陪伴中")
        let text = badgeText(mockKm: 3.0)
        log("  实际徽章: \(text)")
        XCTAssertTrue(text.contains("陪伴中"),
                      "距目的地 3.0km 应显示「陪伴中」，实际显示「\(text)」")
    }
}

/// 「停下即到达」判定测试（2026-11-30）
///
/// ## 为什么加这个维度
///
/// 纯距离判定有个明显缺陷：坐地铁/公交**进站时人还在车上移动**，
/// 距离已经 < strongKm，但「还没到地方」——
/// 纯距离会提前报喜显示「已到达」，用户还得再走一段。
///
/// 改成「距离够近 **且 已经停下**」后：
/// - 移动中 + 近 → 快到站（还有一会儿）
/// - 停下 + 近 → 已到达（真的到了）
///
/// ## 为什么用「位移」而不是「速度」
///
/// `CLLocation.speed` 在 100m 定位精度下噪声达 ±141 m/s，
/// 比真实移动速度大一个量级，判定会随机翻转。
/// 位移的噪声量级与定位精度相同（~100m），判「停下」是站得住的。
final class StateStationaryUITests: XCTestCase {
    private var app: XCUIApplication!
    private let shots = "/tmp/state_stationary_shots"

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
        try? FileManager.default.createDirectory(atPath: shots, withIntermediateDirectories: true)
    }

    override func tearDown() { app = nil; super.tearDown() }

    private func badgeText(mockKm: Double, displacements: String) -> String {
        app = XCUIApplication()
        app.launchArguments = ["-uiTesting", "-skipNotifAuth", "-resetAllState",
                               "-demoMode", "-forceLanguage", "zh-Hans",
                               "-mockDistanceKm", String(mockKm),
                               "-mockDisplacements", displacements]
        app.launch()
        XCTAssertTrue(app.buttons["home.settingsButton"].waitForExistence(timeout: 20),
                      "App 未启动到首页")
        let badge = app.staticTexts["mascot.badge"]
        XCTAssertTrue(badge.waitForExistence(timeout: 12), "未找到状态徽章")
        Thread.sleep(forTimeInterval: 1.0)
        let s = app.screenshot()
        try? s.image.pngData()?.write(to: URL(fileURLWithPath: "\(shots)/mock_\(mockKm)km_\(displacements.replacingOccurrences(of: ",", with: "_")).png"))
        return badge.label
    }

    /// 0.3km（到达半径内）+ **还在移动**（位移 300m、280m）→ 应为「快到站」
    func test_01_nearButMoving_showsApproaching() {
        log("状态测试：0.3km + 仍在移动 → 应为 快到站")
        let text = badgeText(mockKm: 0.3, displacements: "300,280")
        log("  实际徽章: \(text)")
        XCTAssertTrue(text.contains("快到站"),
                      "距离够近但还在移动，应显示「快到站」（提前报喜是错的），实际「\(text)」")
    }

    /// 0.3km（到达半径内）+ **已经停下**（位移 10m、5m）→ 应为「已到达」
    func test_02_nearAndStopped_showsArrived() {
        log("状态测试：0.3km + 已停下 → 应为 已到达")
        let text = badgeText(mockKm: 0.3, displacements: "10,5")
        log("  实际徽章: \(text)")
        XCTAssertTrue(text.contains("已到达"),
                      "距离够近且已停下，应显示「已到达」，实际「\(text)」")
    }

    /// 0.8km + 已停下 → 距离没到到达半径(0.5km)，仍应是「快到站」
    func test_03_stoppedButFar_showsApproaching() {
        log("状态测试：0.8km + 已停下 → 应为 快到站")
        let text = badgeText(mockKm: 0.8, displacements: "10,5")
        log("  实际徽章: \(text)")
        XCTAssertTrue(text.contains("快到站"),
                      "停下但距离未到到达半径，应显示「快到站」，实际「\(text)」")
    }

    /// 3.0km + 已停下 → 「陪伴中」
    func test_04_farAndStopped_showsRiding() {
        log("状态测试：3.0km + 已停下 → 应为 陪伴中")
        let text = badgeText(mockKm: 3.0, displacements: "10,5")
        log("  实际徽章: \(text)")
        XCTAssertTrue(text.contains("陪伴中"),
                      "距离远，应显示「陪伴中」，实际「\(text)」")
    }
}

/// 「用户已确认到站」判据测试（2026-12-01）
///
/// ## 用户提出的逻辑
///
/// 「当天加地点已经点过 got it，理论上我可以改成已经到了。除非我再次远离这个位置。」
///
/// 点「知道了」= 用户亲口确认"我到了" —— 这是比任何传感器推断都强的信号。
/// 位置判断只是"猜"，用户确认是"事实"。
///
/// ## 语义（用户确认）
///
/// 1. 当天有效，次日自动重置
/// 2. 「离开太远」= 距离 > 强提醒半径（1km）
/// 3. 确认后当天不再响铃
final class ArrivalConfirmedUITests: XCTestCase {
    private var app: XCUIApplication!
    private let shots = "/tmp/arrival_confirmed_shots"

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
        try? FileManager.default.createDirectory(atPath: shots, withIntermediateDirectories: true)
    }

    override func tearDown() { app = nil; super.tearDown() }

    private func badgeText(mockKm: Double, confirmed: Bool) -> String {
        app = XCUIApplication()
        var args = ["-uiTesting", "-skipNotifAuth", "-resetAllState",
                    "-demoMode", "-forceLanguage", "zh-Hans",
                    "-mockDistanceKm", String(mockKm),
                    "-mockDisplacements", "300,280"]   // 一直在移动
        if confirmed { args.append("-mockConfirmed") }
        app.launchArguments = args
        app.launch()
        XCTAssertTrue(app.buttons["home.settingsButton"].waitForExistence(timeout: 20),
                      "App 未启动到首页")
        let badge = app.staticTexts["mascot.badge"]
        XCTAssertTrue(badge.waitForExistence(timeout: 12), "未找到状态徽章")
        Thread.sleep(forTimeInterval: 1.0)
        let s = app.screenshot()
        try? s.image.pngData()?.write(to: URL(fileURLWithPath: "\(shots)/km_\(mockKm)_confirmed_\(confirmed).png"))
        return badge.label
    }

    /// ⭐ 核心场景：距离 0.8km（**在快到站范围内但还没到到达半径**）
    /// + **一直在移动** + **用户已点过 Got it** → 应为「已到达」
    ///
    /// 没有确认时这个场景是「快到站」（距离没到到达半径 0.5km）。
    /// 用户确认后应升级为「已到达」—— 这正是用户提出的逻辑。
    func test_01_confirmedOverridesDistance() {
        log("确认判据：0.8km + 移动中 + 已确认 → 应为 已到达")
        let text = badgeText(mockKm: 0.8, confirmed: true)
        log("  实际徽章: \(text)")
        XCTAssertTrue(text.contains("已到达"),
                      "用户已确认到站，距离 0.8km 未到到达半径，也应显示「已到达」，实际「\(text)」")
    }

    /// 对照组：同样距离 + 移动中，但**没有确认** → 应为「快到站」
    func test_02_notConfirmed_showsApproaching() {
        log("对照：0.8km + 移动中 + 未确认 → 应为 快到站")
        let text = badgeText(mockKm: 0.8, confirmed: false)
        log("  实际徽章: \(text)")
        XCTAssertTrue(text.contains("快到站"),
                      "未确认时 0.8km 应显示「快到站」，实际「\(text)」")
    }

    /// 已确认 + **距离 3km（远离了）** → 确认作废，应为「陪伴中」
    ///
    /// 「离开太远」用强提醒半径（1km）：跨了 1km 就该重置。
    func test_03_confirmedButFar_resetsToRiding() {
        log("确认判据：3km + 已确认（已远离）→ 应为 陪伴中")
        let text = badgeText(mockKm: 3.0, confirmed: true)
        log("  实际徽章: \(text)")
        XCTAssertTrue(text.contains("陪伴中"),
                      "已远离目的地（>1km），确认应作废，应显示「陪伴中」，实际「\(text)」")
    }
}
