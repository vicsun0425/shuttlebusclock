# App 结构 · 动画与素材清单（哪些要动、哪些不要）

> 生成：2026-11-28 · 基于 `AppStore/` 全量源码逐文件核对 + Apple 官方文档查证
> 目的：回答「看下 App 结构，什么地方需要动画、什么地方不要（含灵动岛）」「给我所有需要视频或图片的清单」「视频图片先用占位符或文字描述」
> 关联：`6秒状态动作视频_2026版提示词包.md`、`10s扩展与积分预算规划.md`、`LibTV提示词包_角色一致性.md`、`AppIcon提示词包_功能优先.md`

---

## 0. 结论先说（敢下的判断）

**整个 App 只有 1 个位置真正值得放视频：首页柴犬主视觉的常驻循环片。其余全部用静态图或纯代码动效，一处视频都不该加。**

而且这 1 条视频有个前提：**先把它从 132pt 放大到 200–260pt**，否则再厉害的动作也看不见，等于白花积分。

上一轮我给了 A1–A8 共 8 条动作提示词，是按「App 有 4 个状态」推的。这次逐文件核对后发现：**工程里 `ready / approaching / arrived` 三个状态根本没有渲染位置**，只有 `.riding` 被首页写死调用。所以那 8 条里大半是「等 UI 扩展再说」，不该现在生成。

| 位置类别 | 需要视频？ | 原因 |
| --- | --- | --- |
| 首页主视觉（常驻、前台、用户停留） | **唯一值得，P2** | 停留时间长，循环氛围有价值 |
| 到站全屏提醒页 | **否** | 紧急场景，用户 3 秒起身；锁屏/后台不能播；84pt 看不清；Reduce Motion；无障碍播报优先 |
| 灵动岛 / 锁屏实时活动 | **否（系统禁止）** | Apple 不支持连续动画 / 视频 / GIF / Lottie，动画上限 2 秒 |
| 锁屏通知横幅 | **否** | 视频附件默认只显缩略图帧，要播需 Content Extension + 用户展开 + 安全作用域权限 |
| Apple Watch | **否** | 屏小、耗电、工程无播放器、震动才是主力 |
| 启动屏 | **否（系统静态）** | `UILaunchScreen` 是静态配置，不能播视频/动图 |
| 添加目的地 / 设置页 | **否** | 纯表单页，装饰动画只会拖慢操作和干扰可读性 |
| 地图 / 目的地图标 | **否** | MapKit 系统瓦片 + SF Symbol，本来就不是自有素材 |

一句话：**这是一个「防坐过站」的工具，不是一个播片子的 App。** 素材预算应该集中在「一眼看懂还有几站」和「到站那一下」，而不是铺满动画。

---

## 1. 工程实测：现在的 App 到底长什么样

逐文件核对结果（可自行复核路径与行号）：

| 事实 | 证据 |
| --- | --- |
| 根视图是 `TabView` 两页：目的地（首页）/ 设置 | `iOS/ContentView.swift:13-22` |
| 通知点击后 `fullScreenCover` 弹到站全屏页 | `iOS/ContentView.swift:33-35` |
| **柴犬实际只有 2 个 iOS 显示点** | `HomeView.swift:48`（132pt）、`AlarmScreenView.swift:80`（84pt） |
| `ForEach(MascotState.allCases)` 只是画 4 个进度横条，**不显示状态图** | `HomeView.swift:66-72` |
| 首页写死 `.riding`，到站页直接 `bundledImage("mascot_alert")` 绕过状态枚举 | `HomeView.swift:48` / `AlarmScreenView.swift:80` |
| `ready / approaching / arrived` **无任何渲染位置** | 全量 grep 结果 |
| 到站页数字 96pt，柴犬只有 84pt | `AlarmScreenView.swift:91-93` / `:82` |
| **全工程没有视频播放器**（`AVPlayer / VideoPlayer / AVQueuePlayer / AVPlayerLooper` 零结果） | 全量 grep |
| 正式工程 `project.yml` 明确 `excludes: Resources/*.mp4`，`resources:` 只列两张 jpg | `project.yml:20-27` |
| 两段 mp4 只存在于 `VerifyDemo/`，从未进正式包 | 目录核对 |
| `UIBackgroundModes` 只有 `location`，无后台播放 | `iOS/Info.plist:25` |
| **已有代码动效**：径向渐变 `repeatForever` 脉冲、`symbolEffect(.pulse)` ×2、`withAnimation(.spring())` 拖拽关闭、`.approaching` 时 `scaleEffect` 呼吸（该态未被使用） | `AlarmScreenView.swift:19-21,104`、`WatchAlarmView.swift:43`、`MascotImageView.swift:75-81` |
| **灵动岛是空壳**：`Widget/DistanceLiveActivity.swift` 定义了 UI、`Info.plist` 有 `NSSupportsLiveActivities`，但全工程**没有任何 `Activity.request(...)` / `Activity.update(...)` 调用** | 全量 grep 只命中 Widget 定义 |
| Watch 目录另有自己的两张同名 jpg，`project.yml` 的 Watch target 未显式声明 resources | `Watch/mascot_alert.jpg` / `mascot_sleeping.jpg` |
| 无 1024 AppIcon（按你要求已撤回），`project.yml` 0 处图标引用 | 文件核对 |

**两个必须点出的问题：**

1. **灵动岛现在什么都不会显示。** UI 写好了但从没启动过实时活动，用户锁屏和灵动岛上看不到任何东西。这是功能缺口，不是素材缺口——**补图片解决不了**。
2. **App 里还是旧狗。** 你已选定 C 版，但 `iOS/Resources/mascot_alert.jpg`、`mascot_sleeping.jpg` 和 `Watch/` 下两张仍是旧 3D 毛绒形象。视频接入前必须一起换，否则视频里和 App 里是两只狗。

---

## 2. 逐位置清单：需要动画 / 不需要动画

| # | 位置 | 代码位置 | 当前实现 | 尺寸 | 建议素材类型 | 需要视频 | 判断理由 |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 1 | 首页柴犬主视觉 | `HomeView.swift:48` | 静态 jpg + `scaleEffect` | **132pt** | 静态图 → P2 升级为 1 条循环视频 | **唯一值得** | 常驻前台、停留久；但需先放大到 200–260pt |
| 2 | 首页状态进度条 | `HomeView.swift:66-72` | 4 个 `Capsule` 纯色 | 4pt 高 | 纯代码（进度/配色变化） | 否 | 纯状态指示，任何图都是噪音 |
| 3 | 目的地卡片图标 | `HomeView.swift:107-114` | SF Symbol | 46pt | 系统图标 | 否 | 功能性列表，装饰会干扰扫读 |
| 4 | 添加目的地 · 地图 | `AddDestinationView.swift:78` | MapKit `Map` | 220pt 高 | 系统瓦片 | 否 | 系统服务，不可替换；也是全 App 唯一对外网络行为 |
| 5 | 添加目的地 · 表单 | `AddDestinationView.swift` 全页 | 纯控件 | — | 无 | 否 | 表单页，动画拖慢输入、增加晕动 |
| 6 | 设置页 | `SettingsView.swift` 全页 | 纯控件 | — | 无 | 否 | 同上 |
| 7 | **到站全屏 · 柴犬** | `AlarmScreenView.swift:80` | `bundledImage` 84pt | **84pt** | **静态惊醒图** | **否** | 紧急 3 秒；锁屏/后台不播；84pt 看不清；Reduce Motion；旁边 96pt 距离数字才是主角 |
| 8 | 到站全屏 · 背景脉冲 | `AlarmScreenView.swift:17-22` | 径向渐变 `repeatForever` | 全屏 | 代码动效（**已有**） | 否 | 已足够，且已做 Reduce Motion 降级 |
| 9 | 到站全屏 · 震动条 | `AlarmScreenView.swift:103-104` | `symbolEffect(.pulse)` | — | 代码动效（**已有**） | 否 | 已有 |
| 10 | 通知横幅 / 锁屏通知 | `NotificationService.swift:61-78` | 纯文字 + 声音 + 震动 | — | 可选静态缩略图 | 否 | 见 §4 |
| 11 | 灵动岛 compact / minimal | `DistanceLiveActivity.swift:27-33` | 纯文字 | ~20–30pt | 极小静态图 / SF Symbol | **否（系统禁止）** | 见 §4 |
| 12 | 灵动岛 expanded | `DistanceLiveActivity.swift:21-26` | 纯文字 | — | 静态姿势图 + ≤2s 过渡 | 否（系统禁止） | 同上；可切姿势图 |
| 13 | 锁屏实时活动 | `DistanceLiveActivity.swift:7-19` | 纯文字 | — | 静态图 | 否 | 同上，Always-On 下动画不显示 |
| 14 | Watch · 待机 | `WatchAlarmView.swift:67-77` | 64pt 静态 jpg | 64pt | 静态图 | 否 | 屏小、耗电、无播放器 |
| 15 | Watch · 到站 | `WatchAlarmView.swift:14-65` | 32pt 静态 jpg + `symbolEffect` | 32pt | 静态图 | 否 | 震动为主，图只是确认 |
| 16 | 启动屏 | `iOS/Info.plist` `UILaunchScreen` | 纯色 | 全屏 | 可选静态 PNG | 否（系统静态） | Launch Screen 不能播视频/动图 |
| 17 | App 图标 | 无（已撤回） | 无 | 1024 | 静态 PNG | 否 | 独立资产，功能符号优先 |
| 18 | 商店截图 / 宣传视频 | App 外 | — | — | 图片 + 视频 | **是，但不进 App** | App Store 预览、抖音等，与运行时无关 |

**读法**：#2 #3 #5 #6 #8 #9 这些位置**不需要任何新素材**，用现有 SwiftUI 代码动效即可；#4 是系统能力；只有 #1 值得为它花视频积分，#7 #10 #11–15 用静态图，#17 独立补图标。

---

## 3. 你要的「所有需要视频或图片的完整清单」

### 3.1 静态图片（P0 · 必须先补齐，不涉及积分）

| 编号 | 用途 | 规格 | 状态 | 说明 |
| --- | --- | --- | --- | --- |
| `IMG-01` | 睁眼坐姿主视觉（ready / approaching / arrived / 首页备用） | 1:1，≥1024²，PNG/JPG | ✅ **你已给** | `图片节点 1 (2).png`，2048×2048，已留档到 `CharacterDesign/C版定稿_用户生成/00_原版_C版定稿_图片节点1.png` |
| `IMG-02` | **打盹闭眼态**（首页 `.riding`、Watch 待机） | 1:1，≥1024² | ❌ **缺** | 你给的 C 版原图是**睁眼**的，工程里 `mascot_sleeping.jpg` 还是旧狗。这是当前最大缺口 |
| `IMG-03` | 惊醒态头肩（到站全屏 84pt） | 1:1，≥512² | ⚠️ 可用 `IMG-01` 裁切暂代 | 到站页 84pt，用原图裁头肩就够；要更戏剧化再单独生成 |
| `IMG-04` | 开心 / 确认态（arrived） | 1:1 | ⬜ 暂不需要 | 该状态当前无渲染位置，等 UI 扩展 |
| `IMG-05` | 灵动岛 / 锁屏活动用极小姿势图 ×2–3 | ≤30pt 可辨，透明 PNG | ⬜ 可选 | 从 `IMG-01/02` 裁耳形或头肩，别用整只狗 |
| `IMG-06` | Watch 用图（64pt / 32pt） | 1:1，小尺寸优化 | ⚠️ 复用 `IMG-01/02` | `Watch/` 下另有独立两份，**要一起替换** |
| `IMG-07` | 通知附件缩略图 | 1:1，PNG ≤10MB | ⬜ 可选 | 复用 `IMG-03` |
| `IMG-08` | 启动屏品牌图 | 全屏尺寸 | ⬜ 可选 | 当前纯色启动屏其实更稳、更快 |
| `IMG-09` | **App 图标** | 1024² 方角 PNG RGB 无 alpha | ❌ **缺**（上架硬阻塞） | 见 `AppIcon提示词包_功能优先.md`，功能符号优先，狗只作附属 |
| `IMG-10` | 四视图转面稿 | 3:2 | ✅ **你已生成** | 只作角色参考，**不进 App 包**，见 `LibTV提示词包_角色一致性.md` |

### 3.2 视频（P2 · 只 1 条值得做）

| 编号 | 用途 | 规格 | 优先级 | 说明 |
| --- | --- | --- | --- | --- |
| `VID-01` | 首页 `.riding` 待机循环 | 1:1，720P，6s 或 10s，H.264 无音轨 | **★ 唯一推荐** | 前提：先把主视觉放大到 200–260pt。首尾无需刻意一致，见 §5 |
| `VID-02` | 到站惊醒一次性片 | 1:1，5–6s | ❌ **不建议** | 紧急场景播不完、锁屏/后台不能播、84pt 看不清、干扰无障碍播报 |
| `A1/A3/A5/A6/A8` | 其余状态片 | — | ❌ 不做 | 工程里没有对应渲染位置，现在生成就是浪费积分 |

> **对照上一版的修正**：`6秒状态动作视频_2026版提示词包.md` 里 A1–A8 是按「四状态」设计的完整动作库，作为**能力清单**保留；但按本清单，当前阶段只需要为 `VID-01` 生成 1 条。3500 积分 / 280 一条 = 12 次额度，**首轮 1 条就够跑通**，别一次铺开。

### 3.3 完全不需要素材的位置（别为它花钱）

`首页状态进度条`、`目的地卡片图标`、`地图`、`添加目的地表单`、`设置页`、`到站页背景脉冲与震动条`、`灵动岛全部文字区` —— 这些用 SwiftUI 代码 / SF Symbol / 系统能力实现，**不需要任何图片或视频**。

---

## 4. 灵动岛专项：能做什么、不能做什么

### 4.1 当前状态：空壳

- `Widget/DistanceLiveActivity.swift` 写好了锁屏视图 + 灵动岛 compactLeading / compactTrailing / minimal / expanded 四区
- `iOS/Info.plist` 有 `NSSupportsLiveActivities = true`
- **但全工程没有任何 `Activity.request(...)`** → 实时活动从未启动 → 灵动岛和锁屏上什么都看不到

**这是代码缺口，不是素材缺口。** 补多少图片都不会让它出现。

### 4.2 系统硬约束（Apple 官方口径）

| 能不能 | 结论 | 依据 |
| --- | --- | --- |
| 在灵动岛播视频 / GIF / Lottie / Rive | ❌ **不行** | Apple《实时活动团队十问十答》：「实时活动视图中并不支持任意动画，App 可以更改实时活动内容的状态过渡」 |
| 连续 / 循环动画（呼吸、眨眼、摇尾） | ❌ **不行** | WidgetKit：动画只在「状态更新」时作为过渡发生，App 代码不在锁屏/灵动岛跑渲染循环；Apple DTS 明确连续动画不受支持且耗电 |
| 动画时长 > 2 秒 | ❌ **不行** | WidgetKit 文档 + HIG：widgets 与 Live Activities 动画最长 2 秒 |
| Always-On 全天候显示下播动画 | ❌ **不行** | 该模式动画不显示 |
| 交互式按钮 | ❌（旧口径，2026 已可用 App Intent） | 十问十答旧版说不支持；WWDC2026 已支持 `LiveActivityIntent`，但**本 App 用不到** |
| 静态图片 / SF Symbol / 文字 + ≤2s 状态过渡 | ✅ **可以** | `transition` / `contentTransition` / `animation(_:value:)` / `id(_:)` |
| 自定义灵动岛背景色 | ❌ 不建议 | 官方：不提供背景色/图像时沉浸感更好 |

补充规格：Live Activity 数据上限 **4 KB**，最长活跃 **8 小时**。

### 4.3 正确做法（也最省积分）

**不要给灵动岛做视频。** 导 2–3 张静态姿势图（`IMG-05`），在数据更新时用 `contentTransition` / `transition(.opacity)` 切一次，0.5s 内完成：

- 平时：耳形极简图标 + 剩余距离数字（compactTrailing）
- 接近：切到睁眼姿势图 / 强调色，一次 0.5s 过渡
- 到站：切到惊醒姿势图 + 红色数字

这既符合系统规则，也正好把你已有的柴犬图片用上，**零视频积分**。

### 4.4 一个交叉约束（和备案那几轮串起来）

我们正在申请 ICP 备案例外，声明是「**无自有服务器 / 域名 / 后端，不上传用户数据，仅系统 MapKit**」。
实时活动有两种更新方式：`Activity.update()` **本地更新** 和 **APNs 远程推送更新**（需要服务器）。
→ **只能用本地更新**，绝不能为了灵动岛引入推送服务端，否则声明失真。同理节日装扮配置也必须内置、本地按日期激活。

---

## 5. 「循环播放不需要首尾帧一致」——你的理解对，我上一轮过度设计了

### 5.1 先认错

上一轮我写了「循环片必须首帧尾帧用同一张图 + `ffmpeg`/PIL 算 MAE 校验 + 交叉淡化补救」，还把它列成硬要求。**这是把两件事混了**：

| 概念 | 是什么 | 需不需要首尾帧一致 |
| --- | --- | --- |
| **循环播放**（`AVPlayerLooper`） | 播放器行为：播到尾自动跳回开头 | **不需要**，任何 mp4 都能循环 ← **你说得对** |
| **视觉无缝**（seamless loop） | 跳回开头那一帧看不出突变 | 只在「画面差异大 + 大画幅」时才需要 |

所以：**技术上只要循环播放就好，首尾帧一致从来不是前置条件。** 我上一轮把「能不能循环」讲成了「循环得完不完美」，还让你为它写校验脚本，属于杀鸡用牛刀。

### 5.2 那什么时候才真的要注意接缝

接缝是否可见，由三个因素决定，不是由「有没有指定首尾同图」决定：

1. **内容是不是周期性的**
   - 周期微动（呼吸、轻微摆尾、耳尖颤）→ 首尾天然接近，直接 `Looper` 就看不出接缝 ✅
   - 一次性叙事（打盹 → 惊醒）→ 首尾状态不同，硬循环会「啪」一下从惊醒弹回打盹 ❌ 但**这类片本来就不该循环**
2. **显示尺寸**：84–132pt 的小框里，细微跳变肉眼几乎不可见
3. **动作幅度**：幅度越大，首尾差越大

我上一轮实测现有素材 MAE = **8.69/255**，属「轻微」。在 132pt 的柴犬上，这个级别的接缝**基本看不见**。

### 5.3 真正该分的类（不是「首尾帧一致 vs 不一致」）

| 类型 | 做法 | 要不要首尾一致 |
| --- | --- | --- |
| **循环片**（待机呼吸、打盹、开心） | 周期性动作 → 直接 `AVPlayerLooper` 循环 | **不必刻意**，内容本身会闭合 |
| **一次性片**（惊醒、到站挥手） | 播一次 → 结尾定格，或加一段「回落到初始姿势」让它自然闭合 | 若要循环才需要回落 |
| **状态切换**（灵动岛） | 静态姿势图 + ≤2s 过渡 | 不适用（根本没有视频） |

**所以正确结论**：`VID-01` 是循环片，提示词里写清「周期性动作、回到起点」即可，**不用把同一张图同时指定为首帧和尾帧，也不用跑 MAE 校验**。省下的时间拿去调动作本身更值。

> 例外：如果将来主视觉放大到整屏、动作幅度很大，接缝才会变明显。那时再考虑本地交叉淡化（零积分）或首尾同图，不迟。

**配套的可视化例子**见本轮对话中的交互演示：上排是周期循环片（首尾都是打盹，接缝平滑），下排是「打盹→惊醒」硬循环（接缝处明显跳变）。切换着看就能明白为什么「循环播放」和「首尾帧一致」不是一回事。

---

## 6. 本次装机版：占位符怎么理解

按你说的「视频和图片先用占位符或者文字描述」，本次装到手机上的版本是：

- **不改动工程业务逻辑**，装的是当前可编译的现状版
- **图片**：现状的两张静态 jpg 就是图片占位（只是旧形象，等 `IMG-01/02` 替换）
- **视频**：工程里本就没有视频，所有视频位置（#1）**在清单里用文字描述**，不塞占位控件
- **灵动岛**：现状未启动，装机后也看不到，属已知缺口，不是故障
- **图标**：无 1024 AppIcon，桌面会显示系统默认占位图标（真机 Debug 安装不受影响）

如果你要的是「**App 里直接画出每个素材位的占位框**」（例如首页看到一个虚线框写着「此处将来放 10s 循环视频」），我可以再做一个带 debug overlay 的结构标注版——那是另一版工程改动，说一声就做。

---

## 7. 接入工程时真正要改的清单（本次未执行）

| 步骤 | 改动 | 备注 |
| --- | --- | --- |
| 1 | 用 `IMG-01/02` 替换 `iOS/Resources/mascot_*.jpg` **和** `Watch/mascot_*.jpg` 共 4 张 | 否则 App / Watch / 视频三处形象不一致 |
| 2 | `project.yml` 去掉 `excludes: Resources/*.mp4`，把 mp4 加进 `resources:` | 现在 mp4 被明确排除 |
| 3 | 新建 `iOS/MascotVideoView.swift`：`AVQueuePlayer + AVPlayerLooper`，`isMuted = true`，预创建 + `preroll(atRate:)` + 静态首帧兜底，进后台暂停 | 全工程目前零播放器 |
| 4 | 首页主视觉 132pt → 200–260pt（或整卡背景） | 不放大就别做视频 |
| 5 | 到站页保持静态图 + 现有代码动效，不接视频 | §2 #7 |
| 6 | 启用实时活动：`Activity.request(...)` + **本地 `Activity.update()`**，切静态姿势图 + ≤2s 过渡 | 不用 APNs，保住备案豁免声明 |
| 7 | 补 1024 AppIcon | 上架硬阻塞 |
| 8 | **验产物，不只看 `BUILD SUCCEEDED`** | 上一轮 `Assets.car` 为空的教训：构建成功 ≠ 资源进包 |

Reduce Motion / 低电量 / Watch 一律降级为静态图；工程已有 `accessibilityReduceMotion` 处理，沿用即可。

---

## 8. 硬边界汇总

- **锁屏 / 后台不播视频**：`UIBackgroundModes` 只有 `location`，AVPlayer 进后台自动暂停视频轨；`UNNotificationAttachment` 视频在锁屏默认只显示缩略图帧（`ThumbnailTimeKey` 选帧），要播需 Content Extension + `startAccessingSecurityScopedResource` + 文件保护权限 + 用户主动展开。附件上限：图片 10MB / 视频 50MB / 音频 5MB
- **到站提醒的主力是震动 + 通知文案 + 无障碍播报**，不是画面
- **无网络**：MapKit 是唯一对外网络行为；节日配置与实时活动更新必须本地，不能引入服务端
- **无障碍**：`AlarmScreenView` 已有 `AccessibilityNotification.Announcement` 播报距离，任何动画都不能盖过 96pt 距离数字
- **合规**：新素材沿用 `CharacterDesign/README_角色设定与素材台账.md` 留痕（模型 / prompt / 参数 / 时间），不后期抹 AI 显式标识

---

## 9. 来源

- `AppStore/` 全量 Swift / `project.yml` / 三个 `Info.plist` 逐文件核对（2026-11-28）
- Apple《实时活动团队十问十答》developer.apple.com/cn/news/?id=qpqf1gru —— 不支持任意动画、只支持状态过渡、不支持交互控件
- Apple WidgetKit / HIG「Animating data updates in widgets and Live Activities」—— 动画上限 2 秒、Always-On 不播、连续动画不受支持（第三方汇编 charmotion.app/guides/live-activity-widget-animation-limits，与官方口径一致）
- Apple `UNNotificationAttachment` 文档 —— 附件类型、尺寸上限、缩略图帧机制
- WWDC2026「ライブアクティビティの基本」—— Activity 家族 / Standby / small family / LiveActivityIntent
- 本机 `ffmpeg/ffprobe` 实测：现有 mp4 H.264 / 768² / yuv420p / 24fps / 5.875s / 无音轨 / 首尾帧 MAE 8.69
- 项目内文档：`6秒状态动作视频_2026版提示词包.md`、`10s扩展与积分预算规划.md`、`节假日装扮体系设计.md`、`国内测试分发与国区上架路径.md`

> 平台规则与系统能力会随版本调整；灵动岛/实时活动的动画限制以 Apple 当前文档与真机实测为准。
