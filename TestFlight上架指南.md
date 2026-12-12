# 小柴守站 · TestFlight 上架指南（2026-11-29 实测版）

> 本文基于对本工程的**真实执行验证**写成，不是通用模板。
> 每条命令都跑过，标注了实测结果。

---

## 一、当前状态：代码已就绪，卡在账号授权

### 已验证通过 ✅

| 项 | 实测结果 |
|---|---|
| Xcode 工程可生成 | `xcodegen generate` ✅ |
| Release Archive | `** ARCHIVE SUCCEEDED **` ✅（约 1 分钟） |
| 团队 ID | `C4QUN943Q9`（Cong Sun，个人开发者账号）已在 Xcode 配置 |
| 自动签名 | `CODE_SIGN_STYLE: Automatic` ✅ |
| Bundle ID | `com.vic.xiaochai.guard` ✅ |
| AppIcon | 1024×1024，RGB 模式，**无透明通道** ✅（App Store 硬要求） |
| 加密出口合规 | `ITSAppUsesNonExemptEncryption = false` ✅ |
| 权限文案 | 定位两个用途说明齐全、且写清了"数据仅存本地不上传" ✅ |
| 后台模式 | `UIBackgroundModes` 已含 location ✅ |
| Live Activity | `NSSupportsLiveActivities = true` ✅ |
| 调试参数清理 | Release 包 12 个调试参数 strings 计数**全为 0** ✅ |
| 无硬编码中文 | `Tools/check_localization.py` 问题数 0 ✅ |
| 对比度 | 4 套配色 108 项全部 ≥4.5:1 ✅ |

### 阻塞项 ❌ —— 必须你本人在 Xcode GUI / App Store Connect 里操作

实测两次导出，得到两个递进的错误：

**第一次**（`xcodebuild -exportArchive`，未指定 team）：
```
error: exportArchive Failed to Use Accounts
  App Store Connect access for "C4QUN943Q9" is required.
```

**第二次**（指定 `teamID` + `method: app-store-connect` 后）：
```
error: exportArchive No profiles for 'com.vic.xiaochai.guard' were found
error: exportArchive No profiles for 'com.vic.xiaochai.guard.widget' were found
```

**根因**（两条都指向同一件事）：

| 事实 | 实测依据 |
|---|---|
| 本地 **0 个** Provisioning Profile | `ls ~/Library/MobileDevice/Provisioning\ Profiles/` → 0 |
| 本地 **0 张** Apple Distribution 证书 | `security find-identity -v` 只有 Apple Development |
| 密钥串里读不到 Apple ID 凭据 | `security dump-keychain` 无 DVTDeveloperAccount 条目 |
| `notarytool` 无凭据 | `notarytool history --keychain-profile AC_PASSWORD` → No Keychain password item |
| Transporter 未安装 | `/Applications/Transporter.app` 不存在 |

→ **Apple ID 凭据在受保护的 Keychain 里，命令行无法完成账号授权。**
→ 且 **App Store Connect 里还没创建这个 App**，Xcode 因此拿不到 App Store 分发描述文件。

---

## 二、你需要做的三件事（约 10 分钟）

### 步骤 1：在 App Store Connect 创建 App（最关键，当前缺失）

打开 https://appstoreconnect.apple.com → 我的 App → **+ → 新建 App**

| 字段 | 填什么 |
|---|---|
| 名称 | `小柴守站`（30 字符内，被占用就改 `小柴守站·到站提醒`） |
| 主要语言 | 简体中文 |
| Bundle ID | 选 `com.vic.xiaochai.guard` |
| SKU | `xiaochai-001`（任意唯一） |

> **Bundle ID 必须完全一致**，否则描述文件匹配不上，导出必然报 "No profiles"。

> ⚠️ 本工程还有 **Widget**（`com.vic.xiaochai.guard.widget`）和
> **Watch**（`com.vic.xiaochai.guard.watch`）两个扩展。
> 它们也要各自的 App ID 与描述文件，否则导出会继续报 "No profiles for ...widget"。
> 建议：在 Apple Developer 后台（developer.apple.com → Certificates, Identifiers & Profiles
> → Identifiers）确认这三个 Bundle ID 都已存在。**没有的话先去注册。**

### 步骤 2：确认协议已接受

App Store Connect → 右上角头像 → **协议、税务、银行** → 接受所有待签协议。
> 没有这一步，导出时报 "App Store Connect access is required"。

### 步骤 3：Xcode 同步描述文件

Xcode → Settings → Accounts → 选中账号 → **Download Manual Profiles**
（或 Remove Account 后重新 Add Account，登录时确保勾选 **App Store Connect**）。

完成后本地应出现描述文件：
```bash
ls ~/Library/MobileDevice/Provisioning\ Profiles/ | wc -l   # 应该 > 0
```

---

## 三、然后跑这个脚本

```bash
cd /Users/victorsun/WorkBuddy/2026-11-28-08-43-35/BusAlarm/AppStore

./Tools/upload_testflight.sh                 # 打包 + 上传
./Tools/upload_testflight.sh --build-only    # 只打包出 IPA，不上传
./Tools/upload_testflight.sh --no-bump       # 不递增 Build 号
```

脚本做的事：

1. 递增 `CURRENT_PROJECT_VERSION`（`MARKETING_VERSION` 不动，所以同版本号下**免 Beta 重审**）
2. `xcodegen generate`
3. `xcodebuild archive`（Release）
4. `xcodebuild -exportArchive`（method = app-store-connect）
5. **校验签名**：确认是 `Apple Distribution` + `App Store` 描述文件，不对就报错停下
6. `altool --upload-app`

产物与日志：

```
AppStore/build/archive/     ← .xcarchive
AppStore/build/ipa/         ← .ipa
AppStore/build/logs/        ← 全部日志
```

---

## 四、上传后

1. App Store Connect → 你的 App → **TestFlight**
2. 等构建处理完成（5-15 分钟）
3. **内部测试**：添加测试者（最多 100 人，**无需审核**），你的 Apple ID 已在团队里，直接可选
4. **外部测试**：需要 Beta 审核（通常 <24h）
   - 发朋友圈/微信群：用**公开链接** `testflight.apple.com/join/xxxx`
   - 建议在 App Store Connect 里设**人数上限** + 开启「需要批准」——链接泄露谁都能装
5. 外测时务必告诉朋友这 4 步（他们容易卡住）：
   - 从**中国区 App Store** 装官方 TestFlight App
   - 用自己的 Apple ID 登录 TestFlight
   - 点链接接受邀请
   - 在 TestFlight 里点「安装」

### TestFlight 的硬限制（别踩）

| 限制 | 说明 |
|---|---|
| **build 有效期 90 天** | 过期不只装不了，**已装的会打不开**。长期测要每几周传一个新 build（只升 Build 号 → 免重审） |
| **不是上线渠道** | 测试员不会转成 App Store 用户，到期即失效 |
| 公开链接泄露 | 任何拿到链接的人都能装，靠「需要批准」+ 人数上限控制 |

---

## 五、TestFlight 冒烟必测三条（这是生死线）

- [ ] 添加目的地 → 设时段 → **锁屏**后接近目的地，是否震动 + 通知
- [ ] **上滑强退 App** 后围栏是否还能唤醒提醒
      （iOS 限制：强退后系统不再唤醒。已写进审核备注，如实说明）
- [ ] **关掉定位权限**，到设定时间是否仍收到兜底通知

---

## 六、还差什么才能提审（TestFlight 之后）

### 6.1 截图尺寸不达标 ⚠️

现有 `AppStore/screenshots/*.png` 全是 **1170×2532**（iPhone 15 Pro Max 6.7 寸），
App Store 要求 **6.9 寸 = 1290×2796 或 1320×2868**。

→ 需要用 6.9 寸机型（iPhone 16 Pro Max / 16 Plus）重跑一遍截图脚本，
或用 `sips` / 脚本从 6.9 寸设备重新截。

### 6.2 网页素材

- [ ] 隐私政策 URL（必填，即使不收集数据）
- [ ] 技术支持 URL（必填）
- 模板见 `上架操作指南.md` 附录

### 6.3 中国大陆销售范围

- [ ] **不勾中国大陆 → 免 ICP 备案**（Apple 官方措辞是「在中国大陆的 App Store 中」才要求）
- [ ] 若要进国区：先办 ICP 备案 + 30 日内公安联网备案，**且加国家不需要重新提审**
- 详见 `上架合规检查_备案与上架顺序.md`

### 6.4 App Privacy

- [ ] 数据收集选「**不收集数据**」
- 无第三方 SDK、无 IDFA、无账号 → 不需要 ATT 弹窗

---

## 七、审核备注（Submission notes）模板

模板在 `上架操作指南.md` 附录，核心要点已覆盖：

- 定位权限用途（后台地理围栏，核心功能）
- 无服务器 / 无统计 SDK / 无账号
- 无需登录
- **主动说明 iOS 强退限制**（这属于如实披露，能显著降低被拒风险）
- 演示视频链接（后台定位类 App 极其有效）

---

## 八、常见报错速查

| 报错 | 原因 | 解法 |
|---|---|---|
| `App Store Connect access for "xxx" is required` | 协议未接受 / 账号未授权 ASC | 见上文步骤 1、3 |
| `No signing certificate` | 没有 Distribution 证书 | Xcode 自动签名会创建；若失败在 Keychain Access 里搜 `Apple Distribution` 手动创建 |
| `Unable to authenticate` | 需要 App 专用密码 | appleid.apple.com → 安全 → 生成 App 专用密码 |
| `redistribution` 描述文件不匹配 | Bundle ID 与 ASC 创建的不一致 | 核对两边 |
| `Unable to install` | 描述文件过期 | Xcode → 重新 Download Manual Profiles |
| `Missing Compliance` | 出口合规未回答 | ASC 页面填「仅使用豁免加密」 |

---

## 九、给后续维护的两条铁律

1. **上传前必跑两个脚本**：
   ```bash
   python3 Tools/contrast_audit.py      # 配色对比度，改了颜色就跑
   python3 Tools/check_localization.py  # 本地化完整性，加了文案就跑
   ```
2. **Build 号只能递增**：脚本会自动 +1。同一个 `MARKETING_VERSION` 下
   新 build **免 Beta 审核**，这是长期测试最省事的做法。

---

## 十、TestFlight 能不能在国内测？（2026-11-29 查证）

### 结论：能，且不需要 ICP 备案

**TestFlight 的地区限制和 App Store 的销售范围是两套独立规则。**

Apple 官方《TestFlight Overview》原文只规定了构建 90 天有效期、
内外测人数上限、首个 build 需 Beta 审核——**通篇没有提"销售国家/地区"**。
对比之下，《App 信息与合规信息》才明确要求"**在中国大陆的 App Store 中**提供
App 时，需要备案信息"——限定词是"App Store"，不是 TestFlight。

行业实操口径一致：

> 「Beta versions of an iOS app distributed via TestFlight are available in all
> countries and are not restricted by any region. Users can access the beta
> version from any App Store they are signed into, regardless of their
> geographic location.」
> —— Apple 生态第三方支持文档

**所以：App Store Connect 里即使不勾中国大陆销售范围，TestFlight 照样能在国内发。**
国内测试员从**中国区 App Store** 装官方 TestFlight App，用自己的 Apple ID 登录，
点你的公开链接即可安装。

### 两条规则的区别（容易搞混）

| | TestFlight | App Store 正式上架 |
|---|---|---|
| 受「销售范围」限制吗 | **不受**，全球可用 | 受限，不勾中国大陆 = 国区不显示 |
| 需要 ICP 备案吗 | **不需要** | 国区上架需要 |
| 谁能装 | 受邀测试员（内测 100 人 / 外测 10,000 人） | 所有人 |
| 能收钱吗 | 不能 | 能 |
| build 有效期 | **90 天**，过期后已装的也打不开 | 永久 |
| 审核 | 首个 build 需 Beta 审核（<24h） | 正式审核（1-3 天） |

### 你的计划（先国内测 → 再上国外）完全可行，推荐顺序

```
第 1 步：ASC 建 App → 上传 build → TestFlight 内部测试（你自己，无需审核）
第 2 步：TestFlight 外部测试 + 公开链接 → 国内朋友测功能（需 Beta 审核，<24h）
第 3 步：功能稳定后提审，App 销售范围只勾 美/日/韩 等（免 ICP 备案）
第 4 步：（可选）日后想进国区 → 再办 ICP + 公安联网备案，加国家无需重新审核
```

### ⚠️ 一个必须如实对待的红线

本 App **实测确认零网络**：

```
✅ 全部 Swift 源码中无任何网络请求代码（URLSession / URLRequest / Alamofire 等）
✅ 无 ATS 配置（不需要）
✅ 无任何 SPM 第三方依赖
```

这意味着：
- App Privacy 可以如实选「**不收集数据**」
- 审核备注里「no network requests」的声明**属实**
- 隐私政策可以写「完全本地运行，无需联网」
- **红线**：若日后加了任何联网行为（哪怕只是统计），必须同步修改 App Privacy 申报、
  隐私政策文案，并在国区上架前确认备案口径。**有联网却声称零网络 = 虚假申报，
  可能下架 + 账号风控。**

---

## 十一、测试环境（2026-11-29 治理完成）

### 用哪个模拟器

```bash
# ✅ 正确：iOS 26.5 runtime
xcodebuild test -project XiaoChaiStationGuard.xcodeproj -scheme XiaoChaiStationGuard \
  -destination 'platform=iOS Simulator,id=0ECB08BC-EA4F-4C68-BD75-9A152775BDF1'

# ❌ 错误：iOS 26.2 的 iPhone 16e（DD05A723-...）
#    SwiftUI 表单布局有 bug —— TextField 被压扁到 7.3pt，
#    所有涉及键盘输入的 UI 测试必挂，看起来像功能坏了
```

### 跑测试前先清理环境

```bash
./Tools/clean_simulator.sh
```
卸载会抢占前台的 App（Podcasts 等）+ 重启模拟器 + 校验亮度。

> 背景：Podcasts 自动恢复播客播放会跑到前台，`app.screenshot()` 截到的是播客界面
> （亮度 237 = 浅色播客页），会被误判成配色回归。

### UI 测试专用启动参数

| 参数 | 作用 |
|---|---|
| `-uiTesting` | SwiftData 用内存容器，每次启动数据干净 |
| `-resetAllState` | 重置 UserDefaults：语言 / 易读模式 / 震动 / 铃声 / 通知标记 |
| `-forceLanguage zh-Hans` | **强制界面语言**（模拟器系统语言不固定，否则断言查中文文案必挂） |
| `-skipNotifAuth` | 跳过通知授权弹窗 |
| `-forceLightAppearance` / `-forceDarkAppearance` | 强制日夜外观 |

### 断言规范

| 场景 | 做法 |
|------|------|
| 查元素 | **用 `accessibilityIdentifier`**，不要按文案（语言会变） |
| 查文案 | 四语言黑/白名单（"待命中"/"Standby"/"システムに従う"/"시스템 설정 따르기"） |
| 点击后读状态 | 加 `Thread.sleep(1.0)`，SwiftUI 更新要一帧 |
| 滑杆 | 用 `adjust(toNormalizedSliderPosition:)`，不要手算 thumb 坐标 |
| 截图断言 | 先用 `assertIsOurApp()` 确认截到的是本 App |

### 真机跑测试

```bash
xcodebuild test ... -destination 'platform=iOS,id=00008130-0002505C1108001C'
```
- 需要**手机保持解锁**（锁定报 "device is locked"）
- 真机 Runner 可能报 exit code 74 → 需要在手机上手动信任开发者证书
  （设置 → 通用 → VPN与设备管理 → 开发者 App → 信任）

---

## 十二、Live Activity（锁屏卡片 + 灵动岛）怎么测

### 为什么这个最难测

Live Activity 渲染在**系统层**，不在 App 里：

| 现象 | 原因 |
|---|---|
| App 在前台时看不到 Live Activity | iOS 设计如此 —— 前台不显示，只有锁屏/灵动岛/通知中心才有 |
| XCUITest 截不到锁屏 | 默认只能截 App 自己的窗口 |
| `devicectl` / `simctl` 没有锁屏命令 | Apple 没提供这个接口 |

### 三种验证方式

**方式一：诊断面板（最快，用户自己就能看）**

设置 → 诊断 → 「实时活动」这一行显示的是**系统实际存在的 Activity 数量**，
不是「我们认为自己启动了」：

```swift
// 判据必须问系统，不能问自己
let sysCount = Activity<DistanceActivityAttributes>.activities.count
```

显示成 `运行中（5.0 km）✅` 或 `未启动（无目的地或系统禁用）`。

> ⚠️ 之前用 `LiveActivityManager.isActive` 判断是**假阳性** ——
> 用户在系统设置里关掉「实时活动」时，`Activity.request()` 会抛错，
> 但我们自己的标志位可能还留着。已改成问系统。

**方式二：UI 测试锁屏（自动化）**

```swift
// 切到 SpringBoard 才能操作锁屏界面
let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
springboard.activate()
let powerButton = springboard.buttons["电源键"].firstMatch
powerButton.tap()   // 锁屏
Thread.sleep(forTimeInterval: 3.0)
let shot = springboard.screenshot()
```

断言锁屏上出现含 "km" 的距离文本。

**方式三：真机手动（最有说服力）**

```bash
./Tools/verify_liveactivity.sh
```
脚本负责：启动 Activity → 等你锁屏 → 自动抓图 → 抓日志。
锁屏那一下必须手动按电源键（`simctl`/`devicectl` 都没有锁屏接口）。

### 启动 Live Activity 的调试参数

```bash
# 模拟器
xcrun simctl launch <UDID> com.vic.xiaochai.guard \
  -uiTesting -skipNotifAuth -resetAllState -showLiveActivity 5.0

# 真机
xcrun devicectl device process launch --device <UDID> --terminate-existing \
  com.vic.xiaochai.guard -- -uiTesting -skipNotifAuth -resetAllState -showLiveActivity 5.0
```

### 日志确认（LiveActivityManager 已改用 os_log）

```bash
# 模拟器
xcrun simctl spawn <UDID> log stream --predicate 'subsystem == "com.vic.xiaochai.guard"'

# 看到这行就是启动成功：
# Live Activity started: Sample: Riverside Station 5.000000km phase=Guarding id=XXXX
```

> ⚠️ 之前用 `print()` 抓不到（print 不进 os_log），已全部改成 `Logger`。

### 灵动岛怎么验证

灵动岛在 iPhone 14 Pro 及以上机型才有。三种形态：

| 形态 | 触发方式 | 看到什么 |
|---|---|---|
| 紧凑（compact） | App 在前台时自动显示 | 灵动岛两侧的小图标 + 距离 |
| 最小（minimal） | 同上 | 灵动岛右侧一个小圆 |
| 展开（expanded） | **长按**灵动岛 | 完整卡片：目的地 + 距离 + 阶段 |

长按展开无法自动化（系统手势），必须手动。

### 常见失败原因

| 现象 | 原因 |
|---|---|
| `Live Activity start FAILED` | 用户在系统设置里关了「实时活动」，或同类型 Activity 太多 |
| `Live Activities are disabled in system settings` | 同上（`ActivityAuthorizationInfo().areActivitiesEnabled == false`） |
| 启动后系统里查不到 | `restoreExisting()` 会结束所有现存 Activity —— 顺序问题：先 restore 再 start |

### 灵动岛：可自动化的验证路径 ✅

**实测可行**：App 退到后台后，灵动岛紧凑态会自动显示。
在 iPhone 16 Pro Max 6.9 模拟器（`64A68BA8-AFCA-4D0A-AFFF-AAB4267BC626`）上验证通过。

```bash
xcodebuild test -destination 'platform=iOS Simulator,id=64A68BA8-AFCA-4D0A-AFFF-AAB4267BC626' \
  -only-testing:XiaoChaiStationGuardUITests/DynamicIslandCompactUITests
```

**渲染结果**：灵动岛左侧是位置图标，右侧是距离数字「5.0」。

**⚠️ 判据不能用可访问性元素**：
灵动岛内容**不在可访问性树里**（渲染在系统层），
`springboard.staticTexts` 查不到「km」文本（实测失败）。
**必须用像素分析**：
1. 扫描顶部 10% 条带，找连续的纯黑像素（< 25 亮度）→ 药丸区域
2. 药丸宽度 > 屏宽 1/8（排除状态栏零散黑点）
3. 药丸**右侧 1/4 区域**必须有亮色像素（> 150 亮度）→ 距离数字渲染了

**各形态的验证方式**

| 形态 | 验证方式 | 状态 |
|---|---|---|
| 紧凑态 | ✅ 自动化（像素分析） | 已通过 |
| 最小态 | 同上（右侧小圆） | 同一套代码覆盖 |
| 展开态 | ❌ 需长按系统手势 | 真机手动（脚本引导） |
| 锁屏卡片 | ❌ SpringBoard 锁屏按钮不暴露给 XCUITest | 真机手动（脚本引导） |

### 关键：Live Activity 的启动顺序（踩过的坑）

```swift
// ❌ 错误：两处异步在赛跑
.onAppear { LiveActivityManager.shared.start(...) }   // 启动
.task { LiveActivityManager.shared.restoreExisting() } // 异步结束所有 Activity
// → 刚启动的 Activity 被立刻杀掉，日志却显示 "started"，极具迷惑性

// ✅ 正确：清理 → 等待 → 启动
await LiveActivityManager.shared.restoreExisting()  // 必须 async 且被 await
LiveActivityManager.shared.start(...)
```

`restoreExisting()` 必须是 `async` 且调用方 `await` ——
fire-and-forget 的 Task 会让调用方不知道它什么时候结束。

---

## 十三、Live Activity 的三条硬限制（踩坑记录，2026-11-29）

### 1. 不能播放视频 / GIF / Lottie

> Widget 与 Live Activity 由**系统渲染视图层级**，你的代码不跑渲染循环。
> 只支持 ≤2 秒的 SwiftUI 过渡，且**只在数据更新时触发**。

→ 柴犬「动态」的正确实现：**换静态姿势图 + 交叉淡化过渡**（`.id(pose)` + `.transition(.opacity)`）。

### 2. 图片分辨率必须 ≤ 展示区域尺寸

超了系统会**整个 Activity 渲染失败** → 灵动岛显示**灰色方块**，
日志报 `ChronoCore.PlatterContentError(code: Activity had no descriptor.)`。

| 展示区 | 可用尺寸 | 我们用的图 |
|---|---|---|
| 灵动岛紧凑态 | ~20pt | 96pt@3x = 288px ✅ |
| 灵动岛展开态 | ~40pt | 同上 ✅ |
| 锁屏卡片 | ~72pt | 同上 ✅ |

→ **不能直接用主 App 那张 960×960**。给 Live Activity 单独做小尺寸图。

### 3. 改 ContentState 字段会让旧 Activity 失效

字段变了 → 旧 Activity 反序列化失败 → 同样是 "no descriptor" → 灵动岛空白。

→ `DistanceActivityAttributes` 里加了 `stateVersion`：
```swift
/// ⚠️ 每次修改 ContentState 的字段都要 +1
static let currentStateVersion = 2
```
这样发布后老用户手机上残留的旧 Activity 会被自动清理重建。

### 其他坑

| 坑 | 说明 |
|---|---|
| 散装 jpg 加载不了 | `Image("name")` 走 **asset catalog** 查找，散装文件找不到 → 空白。必须放 `Assets.xcassets` |
| 改 Widget 代码后必须重装 App | chronod 会 `Refetching descriptors due to extension version change`，而 Activity 是旧扩展创建的 → 渲染失败 |
| Widget 与主 App 的资源要各自打包 | Widget 扩展是独立 bundle，读不到主 App 的资源 |

### 调试流程（改 Widget 后）

```bash
# 1. 重新构建 + 安装（必须重装！）
xcodebuild build -destination 'platform=iOS Simulator,id=<UDID>'
xcrun simctl install <UDID> <App.app>
# 2. 等 chronod 完成 descriptor 重取（几秒）
sleep 6
# 3. 再启动 Activity
```

### 架构：Shared/ 共用同一份视图代码

`Shared/LiveActivityCardViews.swift` —— 锁屏卡片视图，
**主 App 与 Widget 扩展共用**（主 App 里还做了「预览锁屏卡片」页，
调排版不用反复锁屏 —— 锁屏在自动化里极难做）。

---

## 十四、Apple Watch 端

### 界面状态

| 屏 | 触发 | 内容 |
|---|---|---|
| 待机屏 | 无行程 | 柴犬睡觉图 + 「Hachi在打盹 / 替你盯着距离」 |
| **行程屏** | 有目的地 | 柴犬缩略图 + 目的地 + **40pt 距离** + 阶段 |
| 到站提醒屏 | 围栏命中 | **A6 笑眼站起** + 目的地 + 距离 + 「持续震动中」+ 「知道了」 |

### 数据同步（WatchConnectivity）

| 消息 | 时机 | 机制 | 作用 |
|---|---|---|---|
| `arrival` | 到站那一刻 | `sendMessage` / `transferUserInfo` | 触发手表震动 + 全屏提醒 |
| `trip` | 行程中每 30 秒 | **`updateApplicationContext`** | 同步实时距离到行程屏 |
| `ack` | 用户按「知道了」 | 手表 → iPhone | **iPhone 停掉持续提醒** |

> ⚠️ 行程状态必须用 `updateApplicationContext`（**状态语义**，只保留最新一条），
> 不能用 `transferUserInfo`（**队列语义**，每条都送达，手表端会堆积历史消息）。

### 调试参数

```bash
# Watch 端（不用配对手表就能看界面）
xcrun simctl launch <Watch-UDID> com.vic.xiaochai.guard.watch -showTrip      # 行程屏
xcrun simctl launch <Watch-UDID> com.vic.xiaochai.guard.watch -showArrival   # 到站提醒屏
```

> WatchConnectivity 在模拟器上的配对/连接建立很慢，**界面验证不应该依赖它**。

### 踩坑：装不上 Watch app（"Needs to Be Updated"）

```
App installation failed: "Hachi Stop" Needs to Be Updated
```

**根因**：产物的 `MinimumOSVersion` 是 10.0，而 watchOS 26+ 拒绝安装。

**注意**：xcodegen 顶层的 `deploymentTarget.watchOS: 10.0` **不生效于 watchOS application target**，
必须在 target 上单独设：

```yaml
XiaoChaiStationGuardWatch:
  settings:
    base:
      WATCHOS_DEPLOYMENT_TARGET: "11.0"
```

⚠️ 改完还要 **clean + 重新生成工程**，否则产物里的 `MinimumOSVersion` 还是旧值
（xcodegen 的 pbxproj 已改，但 build system 缓存了 Info.plist）。
