import Foundation

/// 四语文案（关于我们 / 常见问题）
///
/// ## 为什么单独一个文件
///
/// 这些文案有 60+ 条，全部塞进 `Localizable.strings` 会让那个文件难以维护
/// （而且历史上就因为它太长，导致批量替换时误删过 key）。
///
/// 单独放一个 Swift 文件的好处：
/// - 一处集中，四语并排，改起来能直接对照语气
/// - 编译期就有类型检查（key 写错编译不过，而不是运行时露出原始 key）
/// - 不影响 `Localizable.strings` 的既有结构
///
/// ## 各语言的语气约定
///
/// - **中文**：简洁口语，不用书面语（"陪你到站" 而不是 "伴随您直至站点"）
/// - **English**：简洁祈使句，不用 marketing 腔（"Tap to check" 不是 "Click here"）
/// - **日本語**：です・ます調，敬語を基本に（"〜できます"）
/// - **한국어**: 해요체（합쇼체가 아니라）
enum AboutStrings {

    /// 一次性格式化为本地化字典并注册
    ///
    /// ⚠️ **必须在 App 启动早期调用**（见 `LanguageManager` 的初始化），
    /// 否则在 `L()` 第一次用到这些 key 时会拿不到值。
    ///
    /// 用 `NSLocalizedString` 的 `value: key` 兜底 —— key 不存在时原样返回 key，
    /// 配合 `LanguageManager` 里的 Debug 告警能立刻发现漏配。
    static func register() {
        for (locale, table) in tables {
            for (key, value) in table {
                registerOne(key: key, value: value, locale: locale)
            }
        }
    }

    /// 注册单条
    private static func registerOne(key: String, value: String, locale: String) {
        // 存到内存字典，`LanguageManager.localized` 优先查它
        LocalizedStore.shared.set(value, forKey: key, locale: locale)
    }

    /// 本地化覆盖表
    private static var tables: [String: [String: String]] {
        ["zh-Hans": zhHans, "en": en, "ja": ja, "ko": ko]
    }

    // MARK: - 简体中文

    static let zhHans: [String: String] = [
        // ── 关于我们 ──
        "about.title": "关于我们",
        "settings.aboutGroup": "关于与帮助",
        "about.aboutUs": "关于我们",
        "about.tagline": "快到了？让 Hachi 叫醒你",
        "about.legal": "协议与政策",
        "about.terms": "用户协议",
        "about.privacy": "隐私政策",
        "about.thirdParty": "第三方信息收集清单",
        "about.faq": "常见问题",
        "about.support": "支持与联系",
        "about.supportEmail": "vic.sun@outlook.com",
        "about.website": "访问官网",
        "about.update": "版本与更新",
        "about.currentVersion": "当前版本",
        "about.checkUpdate": "检查更新",
        "about.checking": "正在检查…",
        "about.updatePrivacyNote": "检查更新会向 Apple 官方服务器查询一次最新版本号，不会发送任何个人信息。这是 App 内唯一的联网动作。",
        "about.update.title": "检查更新",
        "about.update.upToDate": "当前已是最新版本，无需更新。",
        "about.update.available": "发现新版本 %@，要现在去 App Store 更新吗？",
        "about.update.notOnStore": "尚未在 App Store 上架，暂时无法检查更新。",
        "about.update.failed": "检查失败，请检查网络后重试。",
        "about.update.openStore": "去 App Store",
        "about.promise.offline": "除检查更新外，完全离线运行",
        "about.promise.noTracking": "不收集、不上传、不共享任何数据",
        "about.promise.noAds": "无广告、无内购、无账号",
        "about.copyright": "© 2026 小柴守站",

        // ── 常见问题 ──
        "faq.intro": "关于权限、提醒失效和隐私的常见疑问。如需联系开发者，请到「设置 → 关于与帮助」查看邮箱地址。",
        "faq.expand": "展开",
        "faq.collapse": "收起",

        "faq.q.free": "小柴守站是免费的吗？有内购吗？",
        "faq.a.free": "完全免费。没有订阅、没有一次性付费、没有广告，也没有内购。打开即用，不需要注册账号。",

        "faq.q.account": "为什么不用账号？",
        "faq.a.account": "因为一旦有账号，就需要服务器来保存数据，也就意味着要处理隐私问题。去掉账号后，你的所有数据都只在自己的设备上 —— 我们没有服务器，也就没有任何数据可以泄露。",

        "faq.q.location": "为什么需要「始终定位」，用「使用期间」不行吗？",
        "faq.a.location": "到站提醒发生在你锁屏、App 在后台的时候，这是这个 App 存在的全部意义。只有「始终定位」才能让系统在后台通过地理围栏唤醒 App 并触发提醒。如果只想在前台使用，「使用期间」就够了，但通勤场景会失效。关闭路径：设置 → 隐私与安全性 → 定位服务 → 小柴守站。",

        "faq.q.notif": "为什么还要通知权限？",
        "faq.a.notif": "到站时需要弹出横幅、播放提示音、触发持续震动，这些都依赖通知权限。没有通知权限，App 仍会尝试震动，但不会有横幅提示。",

        "faq.q.silent": "到站了为什么没提醒我？",
        "faq.a.silent": "按这个顺序排查：\n1. 「始终定位」开了吗？只有「使用期间」在后台不会触发\n2. 通知权限允许了吗？专注模式 / 勿扰是否屏蔽了通知\n3. 提醒时段设置对了吗？当前时间不在区间内就不会触发\n4. 提醒距离合理吗？设得比实际绕行距离近就可能到站时还没进圈\n5. 是否已经长时间待在目的地附近？iOS 围栏需要你离开才会重新武装 —— 天天在公司的人可能当天收不到第二次提醒",

        "faq.q.battery": "App 会一直耗电吗？",
        "faq.a.battery": "不会。App 用的是系统地理围栏而不是持续 GPS 定位 —— 围栏由 iOS 在系统层面监控，平时几乎不唤醒 App，日常耗电与普通 App 相当，明显低于导航类 App。",

        "faq.q.network": "App 会联网吗？",
        "faq.a.network": "只有你主动点「检查更新」时，会向 Apple 官方接口查询一次最新版本号，该请求只发送 App 的 Bundle ID。除此之外，App 在任何时候都不发起任何网络请求。你可以开飞行模式使用，所有功能都正常。",

        "faq.q.tracking": "你们会看我的位置数据吗？",
        "faq.a.tracking": "不会。我们没有服务器，也没有接收数据的通道。你的目的地和实时位置只在你自己的设备上处理。更彻底地说，我们甚至不知道谁安装了这个 App —— 没有账号，也没有统计 SDK。",

        "faq.q.delete": "怎么删除我所有的数据？",
        "faq.a.delete": "删除 App 即可。所有数据都存在设备本地，卸载时会一并清除，不需要联系我们。你也可以在 App 内逐条删除单个目的地。",

        "faq.q.watch": "一定要用 Apple Watch 吗？",
        "faq.a.watch": "不需要。手表端是可选增强：有手表时到站会多一次震动提醒；没有手表，iPhone 端功能完整。不过如果你希望手机在口袋里也能被叫醒，手表会明显更可靠。",

        "faq.q.tunnel": "地铁隧道里还能提醒吗？",
        "faq.a.tunnel": "隧道内 GPS 信号会丢失，所以 App 提供了「时间兜底」—— 按你设定的时段，到点仍会提醒你。请把「时间兜底」打开，并结合报站广播一起判断。",

        "faq.q.multi": "可以设置多个目的地吗？",
        "faq.a.multi": "可以。每个目的地独立设置名称、图标、提醒距离与提醒时段，可以分别开启或暂停。注意 iOS 对单个 App 的地理围栏数量有上限（通常约 20 个），超过后部分目的地可能无法触发围栏提醒，建议常用目的地优先。",

        "faq.q.care": "什么是「关怀模式」？",
        "faq.a.care": "一个开关，开启后整个 App 切到大字卡片界面：字体放大、对比度提高、点击区域加大，添加目的地改成分步向导（每步一个大按钮），并去掉柴犬插画；锁屏通知和 Apple Watch 也同步用大字布局。适合视力不佳、手部不便的用户，也适合长辈或不熟悉智能手机的人。数据完全共用，随时开关不丢失。配合系统的「粗体文字」「增强对比度」效果更好。",

        "faq.q.language": "支持多语言吗？",
        "faq.a.language": "支持简体中文、English、日本語、한국어四种语言，在设置 → 语言里切换。界面文案与系统语言无关，切换即时生效。",
    ]

    // MARK: - English

    static let en: [String: String] = [
        "about.title": "About",
        "settings.aboutGroup": "About & Help",
        "about.aboutUs": "About Us",
        "about.tagline": "Dozing off? Let Hachi wake you up",
        "about.legal": "Agreements & Policies",
        "about.terms": "Terms of Use",
        "about.privacy": "Privacy Policy",
        "about.thirdParty": "Third-Party Data Collection List",
        "about.faq": "FAQ",
        "about.support": "Support & Contact",
        "about.supportEmail": "vic.sun@outlook.com",
        "about.website": "Visit Website",
        "about.update": "Version & Updates",
        "about.currentVersion": "Current Version",
        "about.checkUpdate": "Check for Updates",
        "about.checking": "Checking…",
        "about.updatePrivacyNote": "Checking for updates sends one request to Apple's servers to look up the latest version number. No personal information is sent. This is the only network request the app makes.",
        "about.update.title": "Check for Updates",
        "about.update.upToDate": "You're up to date. No update needed.",
        "about.update.available": "Version %@ is available. Open the App Store to update?",
        "about.update.notOnStore": "Not on the App Store yet, so updates can't be checked.",
        "about.update.failed": "Check failed. Please check your connection and try again.",
        "about.update.openStore": "App Store",
        "about.promise.offline": "Fully offline except for the update check",
        "about.promise.noTracking": "Nothing collected, uploaded, or shared",
        "about.promise.noAds": "No ads, no in-app purchases, no accounts",
        "about.copyright": "© 2026 Hachi Stop",

        "faq.intro": "Common questions about permissions, missed alerts, and privacy. To contact us, go to Settings → About & Help for our email address.",
        "faq.expand": "Expand",
        "faq.collapse": "Collapse",

        "faq.q.free": "Is Hachi Stop free? Are there in-app purchases?",
        "faq.a.free": "Completely free. No subscription, no one-time purchase, no ads, no in-app purchases. Open it and go — no account needed.",

        "faq.q.account": "Why is there no account?",
        "faq.a.account": "Because an account means a server, and a server means handling privacy. Without one, everything you enter stays on your device — we have no server, so there are no data to leak.",

        "faq.q.location": "Why does it need \"Always\" location instead of \"While Using\"?",
        "faq.a.location": "Arrival alerts fire while your phone is locked and the app is in the background — that's the entire point of this app. Only \"Always\" lets the system wake the app through geofences. \"While Using\" is enough for foreground use, but it won't work for commuting. To turn it off: Settings → Privacy & Security → Location Services → Hachi Stop.",

        "faq.q.notif": "Why does it also ask for notification permission?",
        "faq.a.notif": "Alerts need banners, a sound, and sustained vibration — all of which require notification permission. Without it, the app still tries to vibrate, but no banner appears.",

        "faq.q.silent": "I didn't get an alert when I arrived. Why?",
        "faq.a.silent": "Check these in order:\n1. Is \"Always\" location enabled? \"While Using\" won't fire in the background\n2. Are notifications allowed, and is Focus / Do Not Disturb blocking them?\n3. Is the alert window set to include the current time?\n4. Is the alert distance realistic? If you set it shorter than your actual walking route, the fence may not trigger before you arrive\n5. Have you been sitting near the destination for a long time? iOS re-arms a fence only after you leave — so someone at the office all day may not get a second alert that day",

        "faq.q.battery": "Does it drain battery?",
        "faq.a.battery": "No. The app uses system geofences rather than continuous GPS — iOS monitors fences at the system level and rarely wakes the app. Daily battery impact is comparable to any normal app, and far lower than navigation apps.",

        "faq.q.network": "Does the app use the network?",
        "faq.a.network": "Only when you tap \"Check for Updates\" — one request to Apple's servers to look up the latest version number, sending only the app's bundle ID. Apart from that, the app makes no network requests at all. You can use it in airplane mode and everything works.",

        "faq.q.tracking": "Do you see my location data?",
        "faq.a.tracking": "No. We have no server and no way to receive data. Your destinations and live location are processed only on your device. Put bluntly: we don't even know who installed the app — no accounts, no analytics SDK.",

        "faq.q.delete": "How do I delete all my data?",
        "faq.a.delete": "Delete the app. Everything is stored locally and is removed on uninstall — no need to contact us. You can also delete individual destinations inside the app.",

        "faq.q.watch": "Do I need an Apple Watch?",
        "faq.a.watch": "No. The watch app is an optional extra: with a watch you get an extra vibration at arrival; without one, the iPhone app is fully functional. Still, if you want to be woken with the phone in your pocket, a watch is noticeably more reliable.",

        "faq.q.tunnel": "Will it still alert me in a subway tunnel?",
        "faq.a.tunnel": "GPS drops out in tunnels, so the app offers a time-based fallback: it will still alert you at your scheduled time. Turn on the time fallback and combine it with the station announcements.",

        "faq.q.multi": "Can I set multiple destinations?",
        "faq.a.multi": "Yes. Each destination has its own name, icon, alert distance, and time window, and can be paused independently. Note that iOS caps how many geofences a single app can register (usually around 20), so beyond that some destinations may not trigger — prioritize your most-used ones.",

        "faq.q.care": "What is Care Mode?",
        "faq.a.care": "One switch that turns the whole app into a large-type card interface: bigger text, higher contrast, larger tap targets, and a step-by-step wizard for adding destinations (one big button per step). The mascot illustrations are hidden, and the Lock Screen card and Apple Watch use the same large-type layout. Designed for users with low vision or limited dexterity, and for family members who aren't comfortable with smartphones. Your data is shared across both interfaces, so toggling it never loses anything. It works best alongside the system settings for Bold Text and Increase Contrast.",

        "faq.q.language": "Is it available in multiple languages?",
        "faq.a.language": "Yes — 简体中文, English, 日本語, and 한국어. Switch under Settings → Language. The interface follows the app's own language setting, not the system one, and switches instantly.",
    ]

    // MARK: - 日本語

    static let ja: [String: String] = [
        "about.title": "このアプリについて",
        "settings.aboutGroup": "アプリ情報とヘルプ",
        "about.aboutUs": "このアプリについて",
        "about.tagline": "乗り過ごしていませんか？Hachi がお呼びします",
        "about.legal": "契約とポリシー",
        "about.terms": "利用規約",
        "about.privacy": "プライバシーポリシー",
        "about.thirdParty": "第三方情報取得に関する一覧",
        "about.faq": "よくある質問",
        "about.support": "サポートとお問い合わせ",
        "about.supportEmail": "vic.sun@outlook.com",
        "about.website": "ウェブサイトを見る",
        "about.update": "バージョンと更新",
        "about.currentVersion": "現在のバージョン",
        "about.checkUpdate": "更新を確認",
        "about.checking": "確認中…",
        "about.updatePrivacyNote": "更新の確認では、最新版を調べるため Apple のサーバーへ 1 回だけリクエストを送信します。個人識別情報は送信しません。これはアプリ内で唯一、ネットワークを使う動作です。",
        "about.update.title": "更新の確認",
        "about.update.upToDate": "すでに最新バージョンです。更新の必要はありません。",
        "about.update.available": "バージョン %@ が公開されています。今 App Store で更新しますか？",
        "about.update.notOnStore": "まだ App Store に公開されていないため、更新を確認できません。",
        "about.update.failed": "確認に失敗しました。通信状況を確認して、もう一度お試しください。",
        "about.update.openStore": "App Store",
        "about.promise.offline": "更新確認以外は、完全にオフラインで動作",
        "about.promise.noTracking": "データの収集・送信・共有は一切なし",
        "about.promise.noAds": "広告なし・アプリ内課金なし・アカウントなし",
        "about.copyright": "© 2026 Hachi Stop",

        "faq.intro": "権限、リマインドが鳴らない理由、プライバシーについてよくある質問です。お問い合わせは「設定 → アプリ情報とヘルプ」のメールアドレスをご確認ください。",
        "faq.expand": "開く",
        "faq.collapse": "閉じる",

        "faq.q.free": "Hachi Stop は無料ですか？アプリ内購入はありますか？",
        "faq.a.free": "完全に無料です。サブスクリプションも有料版も広告もアプリ内購入もありません。アカウント登録なしで、開いてそのまま使えます。",

        "faq.q.account": "アカウントが不要なのはなぜですか？",
        "faq.a.account": "アカウントを作るとサーバーが必要になり、プライバシーの管理も発生するためです。アカウントがなければ、入力したデータはすべて端末の中だけに残ります。開発者にはサーバーがなく、漏えいすべきデータそのものが存在しません。",

        "faq.q.location": "なぜ「使用中」ではなく「常に許可」が必要ですか？",
        "faq.a.location": "到着アラームは、画面がロックされアプリがバックグラウンドにあるときに鳴ります。それがこのアプリの存在意義だからです。ジオフェンスでシステムがアプリを起こせるのは「常に許可」の場合のみです。前面で使うだけなら「使用中」で十分ですが、通勤時には機能しません。停止方法：設定 → プライバシーとセキュリティ → 位置情報サービス → Hachi Stop。",

        "faq.q.notif": "なぜ通知の許可も必要ですか？",
        "faq.a.notif": "到着時にバナーを出し、音声を再生し、振動を続ける —— これらすべてに通知の許可が必要です。許可がないと、振動は試みますがバナーは表示されません。",

        "faq.q.silent": "着いたのに通知が来なかったのはなぜですか？",
        "faq.a.silent": "次の順にご確認ください。\n1. 「常に許可」になっていますか？「使用中」だとバックグラウンドでは鳴りません\n2. 通知は許可されていますか？集中モード／おやすみモードで遮っていませんか？\n3. 通知時間帯に現在の時刻は入っていますか？\n4. 通知距離は妥当ですか？実際の到着経路より近い距離だと、着く前に範囲に入りません\n5. 目的地付近に長く滞在していませんか？iOS のジオフェンスは「離れてから」再武装します。職場に終日いる方は、その日に 2 回目の通知が来ないことがあります",

        "faq.q.battery": "バッテリーを”的要求しつづけませんか？",
        "faq.a.battery": "いいえ。アプリは継続的な GPS ではなくシステムのジオフェンスを使います。ジオフェンスは iOS 側で見守られるため、アプリが起動する頻度はとても低く、通常のアプリとほぼ同じ消費です。ナビゲーションアプリよりはるかに小さいです。",

        "faq.q.network": "アプリはインターネットを使いますか？",
        "faq.a.network": "「更新を確認」をタップしたときのみ、Apple のサーバーへ最新バージョン番号を問い合わせます。送信するのはアプリの Bundle ID だけです。それ以外の場面では一切ネットワーク通信しません。機内モードでもすべての機能が動作します。",

        "faq.q.tracking": "私の位置データを見ていますか？",
        "faq.a.tracking": "見ません。開発者にはサーバーがなく、受け取る手段もありません。目的地と現在位置は端末内だけで処理されます。つまり、誰がインストールしたかすら分かりません —— アカウントも解析 SDK もありません。",

        "faq.q.delete": "データをすべて消すには？",
        "faq.a.delete": "アプリを削除するだけです。データはすべて端末内に保存され、アンインストール時にまとめて削除されます。連絡は不要です。アプリ内から個々の目的地を削除することもできます。",

        "faq.q.watch": "Apple Watch は必須ですか？",
        "faq.a.watch": "いいえ。Watch アプリは追加機能です。Watch があれば到着時に振動が 1 つ増え、なくても iPhone 側は完全に動作します。ただし、ポケットの中のスマホを鳴らしたい場合は、Watch のほうが確実に効きます。",

        "faq.q.tunnel": "地下鉄のトンネルでも通知されますか？",
        "faq.a.tunnel": "トンネル内では GPS 電波が途切れるため、アプリには「時間でのフォールバック」が用意されています。設定した時刻に通知します。時間フォールバックを有効にして、駅のアナウンスと合わせて確認してください。",

        "faq.q.multi": "目的地は複数設定できますか？",
        "faq.a.multi": "できます。目的地ごとに名前・アイコン・通知距離・通知時間帯を個別に設定でき、有効／停止も個別に切り替えられます。ただし iOS には 1 アプリあたりのジオフェンス数の上限（通常 20 程度）があり、超えると一部は発動しないことがあります。よく使うものを優先してください。",

        "faq.q.care": "「ケアモード」とは何ですか？",
        "faq.a.care": "1 つのスイッチで、アプリ全体が大きな文字のカード画面に切り替わります。文字の拡大、コントラスト向上、タップ領域の拡大に加え、目的地の追加は 1 ステップずつ大きなボタンで進むウィザードになり、柴犬のイラストは非表示になります。ロック画面のカードと Apple Watch も同じ大きな文字の表示に切り替わります。見えにくい方や指先の動きにくい方、スマートフォンに慣れていないご家族のための機能です。データは共通なので、切り替えても失われません。システムの「太字」「コントラストを増加」と併用するとさらに読みやすくなります。",

        "faq.q.language": "多言語に対応していますか？",
        "faq.a.language": "はい —— 简体中文、English、日本語、한국어 の 4 言語に対応しています。設定 → 言語 で切り替えられます。表示はシステムの言語ではなくアプリ自身の設定に従い、即座に切り替わります。",
    ]

    // MARK: - 한국어

    static let ko: [String: String] = [
        "about.title": "정보",
        "settings.aboutGroup": "정보 및 도움말",
        "about.aboutUs": "정보",
        "about.tagline": "잠들어 놓치셨나요? Hachi가 깨워드릴게요",
        "about.legal": "약관 및 정책",
        "about.terms": "이용약관",
        "about.privacy": "개인정보처리방침",
        "about.thirdParty": "제3자 정보 수집 목록",
        "about.faq": "자주 묻는 질문",
        "about.support": "지원 및 문의",
        "about.supportEmail": "vic.sun@outlook.com",
        "about.website": "웹사이트 방문",
        "about.update": "버전 및 업데이트",
        "about.currentVersion": "현재 버전",
        "about.checkUpdate": "업데이트 확인",
        "about.checking": "확인 중…",
        "about.updatePrivacyNote": "업데이트를 확인하면 최신 버전 번호를 조회하기 위해 Apple 서버로 한 번 요청을 보냅니다. 개인정보는 전송되지 않습니다. 이 앱에서 유일하게 네트워크를 사용하는 동작입니다.",
        "about.update.title": "업데이트 확인",
        "about.update.upToDate": "이미 최신 버전입니다. 업데이트할 필요가 없습니다.",
        "about.update.available": "버전 %@ 이(가) 있습니다. 지금 App Store에서 업데이트할까요?",
        "about.update.notOnStore": "아직 App Store에 올라가지 않아 업데이트를 확인할 수 없습니다.",
        "about.update.failed": "확인에 실패했습니다. 연결 상태를 확인한 후 다시 시도해 주세요.",
        "about.update.openStore": "App Store",
        "about.promise.offline": "업데이트 확인 외에는 완전히 오프라인 동작",
        "about.promise.noTracking": "어떤 데이터도 수집·업로드·공유하지 않음",
        "about.promise.noAds": "광고·인앱 결제·계정 모두 없음",
        "about.copyright": "© 2026 Hachi Stop",

        "faq.intro": "권한, 알림이 오지 않는 이유, 개인정보에 대한 자주 묻는 질문입니다. 문의는 '설정 → 정보 및 도움말'에서 이메일 주소를 확인해 주세요.",
        "faq.expand": "펼치기",
        "faq.collapse": "접기",

        "faq.q.free": "Hachi Stop은 무료인가요? 인앱 결제가 있나요?",
        "faq.a.free": "완전히 무료입니다. 구독도, 일회성 결제도, 광고도, 인앱 결제도 없습니다. 계정 가입 없이 열고 바로 쓰면 됩니다.",

        "faq.q.account": "왜 계정이 없나요?",
        "faq.a.account": "계정이 있으면 서버가 필요하고, 그만큼 개인정보 관리도 필요해지기 때문입니다. 계정을 두지 않으면 입력한 모든 데이터가 기기 안에만 남습니다. 저희에게는 서버가 없고, 그래서 유출될 데이터 자체가 없습니다.",

        "faq.q.location": "왜 '사용 중' 말고 '항상' 위치 권한이 필요한가요?",
        "faq.a.location": "도착 알림은 화면이 꺼져 있고 앱이 백그라운드에 있을 때 울려야 합니다. 그게 이 앱의 존재 이유입니다. 지오펜스로 시스템이 앱을 깨울 수 있는 건 '항상 허용'일 때뿐입니다. 화면을 보면서만 쓸 거라면 '사용 중'으로 충분하지만 출퇴근 중에는 동작하지 않습니다. 끄는 방법: 설정 → 개인정보 보호 → 위치 서비스 → Hachi Stop.",

        "faq.q.notif": "알림 권한도 왜 필요한가요?",
        "faq.a.notif": "도착할 때 배너를 띄우고, 소리를 내고, 계속 진동시키는 데 모두 알림 권한이 필요합니다. 권한이 없으면 진동은 시도하지만 배너는 표시되지 않습니다.",

        "faq.q.silent": "도착했는데 알림이 안 울렸어요. 왜죠?",
        "faq.a.silent": "다음 순서로 확인해 주세요.\n1. '항상 허용'으로 되어 있나요? '사용 중'이면 백그라운드에서 울리지 않습니다\n2. 알림 권한이 허용되어 있나요? 집중 모드가 막고 있진 않나요?\n3. 알림 시간대에 현재 시각이 포함되어 있나요?\n4. 알림 거리가 현실적인가요? 실제 이동 경로보다 짧게 설정하면 도착 전에 반경에 못 들어옵니다\n5. 목적지 근처에 오래 머물렀나요? iOS 지오펜스는 '떠났다가 다시 재무장'될 때 작동합니다. 하루 종일 사무실에 계신 분은 당일 두 번째 알림을 못 받을 수 있습니다",

        "faq.q.battery": "배터리를 많이 먹나요?",
        "faq.a.battery": "그렇지 않습니다. 앱은 지속적인 GPS가 아니라 시스템 지오펜스를 사용합니다. 지오펜스는 iOS가 시스템 수준에서 감시하므로 앱이 거의 깨우지 않으며, 평소 소비는 일반 앱과 비슷하고 내비게이션 앱보다 훨씬 적습니다.",

        "faq.q.network": "앱이 인터넷을 사용하나요?",
        "faq.a.network": "'업데이트 확인'을 눌렀을 때만 Apple 서버로 최신 버전 번호를 한 번 조회합니다. 전송되는 건 앱의 Bundle ID뿐입니다. 그 외에는 어떤 네트워크 요청도 하지 않습니다. 비행기 모드로도 모든 기능이 정상 동작합니다.",

        "faq.q.tracking": "제 위치 데이터를 보나요?",
        "faq.a.tracking": "안 봅니다. 저희에게는 서버도, 데이터를 받을 통로도 없습니다. 목적지와 실시간 위치는 기기 안에서만 처리됩니다. 한마디로, 누가 이 앱을 설치했는지도 저희는 알지 못합니다 — 계정도, 분석 SDK도 없으니까요.",

        "faq.q.delete": "모든 데이터를 지우려면?",
        "faq.a.delete": "앱을 삭제하시면 됩니다. 모든 데이터가 기기에만 저장되므로 삭제 시 함께 사라집니다. 별도 문의는 필요 없습니다. 앱 안에서 목적지별로 지우는 것도 가능합니다.",

        "faq.q.watch": "Apple Watch가 꼭 필요한가요?",
        "faq.a.watch": "아니요. Watch 앱은 선택 기능입니다. Watch가 있으면 도착 시 진동이 한 번 더 울리고, 없어도 iPhone 쪽 기능은 완전합니다. 다만 주머니 속 폰을 울리고 싶다면 Watch가 훨씬 확실해요.",

        "faq.q.tunnel": "지하철 터널에서도 알림이 오나요?",
        "faq.a.tunnel": "터널 안에서는 GPS 신호가 끊기므로, 앱에는 '시간 기반 대체 알림' 기능이 있습니다. 설정한 시각에 맞춰 알려드립니다. 시간 대체 알림을 켜고 차내 방송과 함께 확인해 주세요.",

        "faq.q.multi": "목적지를 여러 개 설정할 수 있나요?",
        "faq.a.multi": "가능합니다. 목적지마다 이름·아이콘·알림 거리·시간대를 따로 설정하고 각각 켜고 끌 수 있습니다. 다만 iOS는 앱 하나가 등록할 수 있는 지오펜스 수에 상한(보통 20개 정도)이 있어, 넘으면 일부가 작동하지 않을 수 있습니다. 자주 쓰는 곳을 먼저 등록하세요.",

        "faq.q.care": "「배려 모드」가 뭔가요?",
        "faq.a.care": "하나의 스위치로 앱 전체가 큰 글자 카드 화면으로 바뀝니다. 글자 확대, 대비 강화, 터치 영역 확대는 물론 목적지 추가도 단계마다 큰 버튼 하나로 진행되는 마법사로 바뀌고 강아지 일러스트는 숨겨집니다. 잠금 화면 카드와 Apple Watch도 같은 큰 글자 화면으로 전환됩니다. 보기가 어렵거나 손가락 움직임이 불편한 분, 스마트폰에 익숙하지 않은 가족분을 위한 기능입니다. 데이터는 공유되므로 켜고 꺼도 사라지지 않습니다. 시스템의 '굵은 텍스트', '대비 강화'와 함께 쓰면 더 선명합니다.",

        "faq.q.language": "여러 언어를 지원하나요?",
        "faq.a.language": "네 — 简体中文, English, 日本語, 한국어 네 가지입니다. 설정 → 언어 에서 고르면 됩니다. 화면 언어는 시스템 설정이 아니라 앱 자체 설정을 따르며, 바로 전환됩니다.",
    ]
}

/// 本地化覆盖存储
///
/// ## 为什么需要它
///
/// `NSLocalizedString` 读的是 Bundle 里的 `.strings` 文件，
/// 而这些新文案是 Swift 字典 —— 需要一个「查表优先」层。
///
/// `LanguageManager.localized(_:)` 会先查这里，查不到再退回 `NSLocalizedString`。
final class LocalizedStore {
    static let shared = LocalizedStore()

    private var store: [String: [String: String]] = [:]
    private let lock = NSLock()

    private init() {}

    func set(_ value: String, forKey key: String, locale: String) {
        lock.lock()
        defer { lock.unlock() }
        store[locale, default: [:]][key] = value
    }

    /// 取值
    func value(forKey key: String, locale: String) -> String? {
        lock.lock()
        defer { lock.unlock() }
        return store[locale]?[key]
    }
}
