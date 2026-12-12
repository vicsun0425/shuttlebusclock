# ICP 备案例外申请 · 照抄模板

> 用途：向 Apple 申请「本 App 无需 ICP 备案号即可在中国大陆 App Store 上架」。
> 你的 App 符合条件（纯本地、无自建服务器、唯一联网是 Apple 自己的检查更新接口）。
> 全程在线填表 + 一封邮件 + 一份 PDF 声明，约 3–6 天出结果。

---

## 第 1 步：在线提交申请

打开 <https://developer.apple.com/cn/> → 拉到页面最底部「联系我们」（Contact Us）→ 依次选：

| 表单项 | 填什么 |
|---|---|
| 主题 | **分发**（Distribution） |
| 子主题 | **有关分发的其它疑问**（Other Distribution Questions） |
| 应用的 Apple ID | ⚠️ **填 App Store Connect 里这个 App 的 Apple ID**（10 位数字），不是你的开发者账号 ID。位置：App Store Connect → 我的 App → 小柴守站 → App 信息 → 右上角「Apple ID」 |
| 重现步骤 | 填「无」 |
| 问题描述 | 复制下面「描述正文」 |

### 描述正文（直接复制）

```
您好。

我方申请对 App「Hachi Stop」（Bundle ID: com.vic.xiaochai.guard，
Apple ID: 【替换为你的 App ID】）在中国大陆 App Store 上架时豁免 ICP 备案号要求。

理由如下：

1. 本 App 是一款 purely local（纯本地运行）的到站提醒工具。所有核心功能
   ——地理围栏判断、距离计算、到站提醒、锁屏 Live Activity、Apple Watch 联动
   ——全部在用户设备本地完成，不依赖任何服务器。

2. 用户添加的目的地名称、坐标、提醒距离、提醒时段等数据，仅通过 iOS 系统的
   SwiftData 与 UserDefaults 存储在用户设备本地。App 没有账号体系，
   没有用户数据库，我方无法读取任何用户数据。

3. App 没有自建服务器，也不提供任何需要联网的在线内容或服务。

4. App 内唯一的主动网络请求是：用户点击设置页「检查更新」时，
   向 Apple 官方接口 itunes.apple.com/lookup?bundleId=com.vic.xiaochai.guard
   发起一次查询，仅发送公开的 Bundle ID，用于获取最新版本号。
   该请求不发送任何用户或设备信息，接收方为 Apple Inc.。

5. 除上述请求外，App 不包含任何 URLSession/URLRequest 网络调用，
   不集成广告、统计、崩溃上报或任何第三方 SDK，不使用 IDFA，不做追踪。
   设置页的隐私政策/条款链接是调用系统 Safari 打开网页，App 自身不加载网页内容。

综上，本 App 属于不依赖境内网络服务的纯本地应用，特此申请 ICP 备案号豁免。
如需补充声明信函或其他材料，请通过邮件告知，我方会及时配合提供。

开发者：Vic Sun
团队 ID：C4QUN943Q9
联系邮箱：vic.sun@outlook.com
```

提交后记下**案例编号**，Apple 一般隔天邮件回复，要求上传一份声明信函 PDF——用下面第 2 步的模板。

---

## 第 2 步：收到邮件后提交声明信函

Apple 回复后会告诉你上传入口（通常是回复邮件或开发者后台的案例页面）。把下面内容存成 PDF 上传。

### 声明信函正文（写进 PDF，直接复制）

```
ICP LICENSE EXEMPTION DECLARATION
ICP 备案号豁免申请声明

Date / 日期: 2026-12-___

App Name / 应用名称: Hachi Stop (小柴守站)
Bundle ID: com.vic.xiaochai.guard
Apple ID (App): 【替换为你的 App ID】
Team ID: C4QUN943Q9
Developer / 开发者: Vic Sun
Contact / 联系邮箱: vic.sun@outlook.com

Case Number / 案例编号: 【替换为 Apple 邮件里的编号】

I declare that the above application is a purely local application
and does not provide any internet information service within mainland China:

本人声明，上述应用为纯本地运行的应用，不在中国大陆境内提供互联网信息服务：

1. All core functions (geofencing, distance calculation, arrival alerts,
   Lock Screen Live Activities, Apple Watch communication) run entirely
   on the user's device. No server is involved.
   所有核心功能（地理围栏、距离计算、到站提醒、锁屏实时活动、Apple Watch 联动）
   均在用户设备本地完成，不涉及任何服务器。

2. All user data is stored locally via SwiftData and UserDefaults.
   There is no account system and no user database.
   所有用户数据通过 SwiftData 与 UserDefaults 本地存储，无账号体系，无用户数据库。

3. The developer operates no server and provides no online content or service.
   开发者不运营任何服务器，不提供任何在线内容或服务。

4. The only network request is a user-initiated version check to
   Apple's own endpoint itunes.apple.com/lookup, sending only the public
   Bundle ID. No user or device information is transmitted.
   唯一的网络请求是用户主动触发的版本检查，访问 Apple 官方接口
   itunes.apple.com/lookup，仅发送公开 Bundle ID，不传输任何用户或设备信息。

5. No third-party SDK, advertising, analytics, crash reporting,
   tracking, or in-app purchase server is integrated.
   未集成任何第三方 SDK、广告、统计、崩溃上报、追踪或内购服务端。

6. Links to the privacy policy and terms open in Safari at the user's
   action; the app itself does not load any web content.
   隐私政策与条款链接由用户点击后在 Safari 中打开，App 自身不加载网页内容。

The information above is true and accurate. I understand that this
exemption applies to this app only and may be revoked if the app's
network behavior changes.

以上信息真实准确。本人知悉该豁免仅针对本应用，如应用联网行为发生变化，
豁免可能被撤销。

Signature / 签名: ______________________
```

生成 PDF 的最简方式：把上面内容粘贴到「 Pages / Word / Google Docs」→ 导出 PDF；或者截图后用系统打印为 PDF。签名处可以打字签名或手写后扫描。

---

## 第 3 步：拿到批准邮件后

- 邮件会明确写「exemption request has been approved」，**截图保存**，后面提交审核时可能要附。
- 豁免**只对这一个 App 有效**，账号下其他 App 不通用。
- 批准后在 App Store Connect 的「在中国大陆的供应情况」处按苹果指引继续，不用再填 ICP 号。

---

## 时间线参考（真实案例）

| 阶段 | 耗时 |
|---|---|
| 在线提交申请 | 当天 |
| Apple 首次邮件回复 | 隔天 |
| 提交 PDF 声明后获批 | 约 3–6 天 |

## 三个坑

1. **Apple ID 填错**——必须是 App 的 Apple ID（数字），不是账号邮箱或团队 ID。这是最常见的退回原因。
2. **声明与实际不符**——代码里已确认有 `itunes.apple.com` 请求，所以声明第 4 条如实写「仅检查更新」，不要写成「完全不联网」。苹果会核。
3. **豁免 ≠ 免其他义务**——只是不用填 ICP 号；隐私政策、年龄分级、AIGC/安全评估声明照常要填。
