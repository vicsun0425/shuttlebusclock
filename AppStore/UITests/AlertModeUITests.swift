import XCTest

/// 提醒方式开关（单次提醒 / 每次到站）的 UI 验证
///
/// 覆盖两个关键点：
/// 1. 默认值必须是「每次到站」—— 来回坐地铁要反复提醒是 App 核心价值
/// 2. 普通版与关怀版两条向导路径都能切换，且说明文字跟着选中项变化
final class AlertModeUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        super.setUp()
        continueAfterFailure = false
        app = XCUIApplication()
    }

    private func launch(forceReadable: Bool, showAdd: Bool = false) {
        var args = ["-uiTesting", "-skipNotifAuth", "-resetAllState",
                    "-forceLanguage", "zh-Hans", "-resetReadability"]
        if forceReadable { args.append("-forceReadable") }
        if showAdd { args.append("-showAdd") }
        app.launchArguments = args
        app.launch()
    }

    private func openNormalAddPage() {
        launch(forceReadable: false)
        XCTAssertTrue(app.buttons["home.addDestinationButton"].waitForExistence(timeout: 15),
                      "首页无添加目的地按钮")
        app.buttons["home.addDestinationButton"].tap()
        XCTAssertTrue(app.buttons["add.saveButton"].waitForExistence(timeout: 10),
                      "添加页未打开")
    }

    /// 普通版：默认「每次到站」→ 切到「单次提醒」→ 说明文字随之变化
    func test_alertModeToggleInNormalAddPage() {
        openNormalAddPage()

        let each = app.buttons["add.alertMode.each"]
        let once = app.buttons["add.alertMode.once"]
        XCTAssertTrue(each.waitForExistence(timeout: 10), "普通版找不到「每次到站」按钮")
        XCTAssertTrue(once.exists, "普通版找不到「单次提醒」按钮")

        // 默认：每次到站说明出现，单次说明不出现
        XCTAssertTrue(app.staticTexts["每次到站都会提醒，离开后再回来还能再响。适合坐地铁来回走。"].exists,
                      "默认应选中每次到站并显示其说明")
        XCTAssertFalse(app.staticTexts["今天只提醒一次，离开再回来也不会重复响。适合只去一趟。"].exists,
                       "默认不该显示单次提醒说明")

        // 切到单次：说明文字随之切换
        once.tap()
        XCTAssertTrue(app.staticTexts["今天只提醒一次，离开再回来也不会重复响。适合只去一趟。"].exists,
                      "切到单次后说明文字未更新")
        XCTAssertFalse(app.staticTexts["每次到站都会提醒，离开后再回来还能再响。适合坐地铁来回走。"].exists,
                       "切到单次后旧说明未消失")

        // 再切回每次，确认可来回切换
        each.tap()
        XCTAssertTrue(app.staticTexts["每次到站都会提醒，离开后再回来还能再响。适合坐地铁来回走。"].exists,
                      "切回每次到站后说明文字未更新")
    }

    /// 回归：编辑已保存的目的地时，提醒方式必须回填上次的选择（不能永远是默认「每次到站」）
    ///
    /// 曾经的 bug：编辑页 save() 构造一个同 id 的**新** Destination，
    /// 但编辑入口的 onSave 只 save() 不 insert，新对象被丢弃 → 所有字段
    ///（含 repeatAlert）都没写回原托管对象。「改了却记不住」。
    /// 修法：编辑态直接改原 @Model 对象的属性。此测试锁死该行为。
    func test_alertModePersistsAfterEdit() {
        let onceDesc = "今天只提醒一次，离开再回来也不会重复响。适合只去一趟。"
        let eachDesc = "每次到站都会提醒，离开后再回来还能再响。适合坐地铁来回走。"

        // 1) 新建：选「单次提醒」并保存
        openNormalAddPage()
        let name = app.textFields["add.nameField"]
        XCTAssertTrue(name.waitForExistence(timeout: 10), "名称输入框缺失")
        typeInto(name, "提醒方式持久化", app: app)
        app.buttons["add.alertMode.once"].tap()
        XCTAssertTrue(app.staticTexts[onceDesc].exists, "新建页未切到单次提醒")
        tapSave()

        // 2) 进编辑页：提醒方式应回填「单次提醒」
        openFirstEditPage()
        XCTAssertTrue(app.staticTexts[onceDesc].waitForExistence(timeout: 8),
                      "编辑页未回填上次选的「单次提醒」（提醒方式没保存）")
        XCTAssertFalse(app.staticTexts[eachDesc].exists, "编辑页错误地显示「每次到站」")

        // 3) 编辑页改成「每次到站」并保存
        app.buttons["add.alertMode.each"].tap()
        XCTAssertTrue(app.staticTexts[eachDesc].exists, "编辑页未切到每次到站")
        tapSave()

        // 4) 再次进编辑页：应回填「每次到站」
        openFirstEditPage()
        XCTAssertTrue(app.staticTexts[eachDesc].waitForExistence(timeout: 8),
                      "再次编辑未回填「每次到站」")
        XCTAssertFalse(app.staticTexts[onceDesc].exists, "再次编辑错误地显示「单次提醒」")
    }

    /// 点添加/编辑页的保存按钮（工具栏，identifier 统一）
    private func tapSave() {
        let save = app.buttons["add.saveButton.toolbar"]
        XCTAssertTrue(save.waitForExistence(timeout: 10), "保存按钮缺失")
        save.tap()
    }

    /// 从首页点开第一个目的地卡片进入编辑页（卡片 identifier 带随机 uuid，用前缀匹配）
    private func openFirstEditPage() {
        XCTAssertTrue(app.buttons["home.addDestinationButton"].waitForExistence(timeout: 12),
                      "未回到首页")
        let pred = NSPredicate(format: "identifier BEGINSWITH 'dest.name.'")
        let card = app.descendants(matching: .any).matching(pred).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 10), "首页目的地卡片缺失")
        card.tap()
        XCTAssertTrue(app.textFields["add.nameField"].waitForExistence(timeout: 10),
                      "编辑页未打开")
    }

    /// 关怀版：第 3 步（提醒距离）里也有提醒方式开关，超大按钮可切换
    func test_alertModeToggleInCareAddPage() {
        // 关怀版首页添加按钮没有 identifier，用 -showAdd 启动参数直达向导
        launch(forceReadable: true, showAdd: true)
        XCTAssertTrue(app.buttons["care.add.nextButton"].waitForExistence(timeout: 15),
                      "关怀版向导未打开")

        // 关怀模式是 4 步向导，提醒方式在第 3 步 → 点两次「下一步」
        for _ in 0..<2 {
            let next = app.buttons["care.add.nextButton"]
            XCTAssertTrue(next.waitForExistence(timeout: 10), "关怀版找不到下一步按钮")
            next.tap()
        }

        let each = app.buttons["care.alertMode.each"]
        let once = app.buttons["care.alertMode.once"]
        XCTAssertTrue(each.waitForExistence(timeout: 10), "关怀版第 3 步找不到「每次到站」按钮")
        XCTAssertTrue(once.exists, "关怀版第 3 步找不到「单次提醒」按钮")

        XCTAssertTrue(app.staticTexts["每次到站都会提醒，离开后再回来还能再响。适合坐地铁来回走。"].exists,
                      "关怀版默认应选中每次到站")

        once.tap()
        XCTAssertTrue(app.staticTexts["今天只提醒一次，离开再回来也不会重复响。适合只去一趟。"].exists,
                      "关怀版切到单次后说明文字未更新")
    }
}
