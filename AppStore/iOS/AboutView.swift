import SwiftUI
import SafariServices

/// **关于我们**
///
/// ## 为什么把法务文档放在 App 里而不是只在网页上
///
/// App Store Connect 要求填「隐私政策 URL」和「技术支持 URL」，
/// 但那只解决了**审核时**的问题 —— 用户在 App 里点「隐私政策」没反应、
/// 或者要在浏览器里翻找，都是体验上的断裂。
///
/// 把入口放进「关于我们」，用户 2 次点击就能读到全文。
///
/// ## 为什么用 SafariServices 而不是内嵌 WebView
///
/// - `SFSafariViewController` 复用**系统浏览器**，不引入 WebKit 进程
///   （WebView 会增加内存占用，也是审核时"隐藏功能"的常见疑点）
/// - 用户看到熟悉的 Safari 界面，知道这是外部页面
/// - 不用自己做前进后退、分享、书签
struct AboutView: View {
    @Environment(\.dismiss) private var dismiss

    /// 站点根地址（与 App Store Connect 里填的隐私政策 URL 保持一致）
    ///
    /// ⚠️ 换域名时这里也要改 —— 否则 App 内点开会是死链。
    ///
    /// 用**子域** `xiaochai.clawkanban.top` 而不是根域名：
    /// 根域名已被其它 Vercel 项目（quant / usstock / astock）占用，
    /// 且阿里云 DNS 根域不能配 CNAME。子域与那三条 CNAME 一致，互不干扰。
    private static let siteRoot = URL(string: "https://xiaochai.clawkanban.top")!

    @State private var showUpdateAlert = false
    @State private var updateMessage: String = ""
    @State private var isChecking = false

    var body: some View {
        ZStack {
            LinearGradient(colors: [AppTheme.bgTop, AppTheme.bgBottom],
                           startPoint: .top, endPoint: .bottom).ignoresSafeArea()
            ScrollView(showsIndicators: false) {
                content
                    .padding(20)
            }
        }
        .navigationTitle(L("about.title"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbarBackground(AppTheme.bgTop, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .accessibilityIdentifier("about.page")
        // 更新检查结果弹窗
        .alert(L("about.update.title"), isPresented: $showUpdateAlert) {
            if let url = pendingStoreURL {
                Button(L("about.update.openStore")) { openURL(url) }
            }
            Button(L("common.cancel"), role: .cancel) {}
        } message: {
            Text(updateMessage)
        }
    }

    private var content: some View {
        VStack(spacing: 18) {

            // ── App 标识区 ──────────────────────────────
            VStack(spacing: 12) {
                // ⚠️ **必须用 `bundledImage`，不能用 `Image("mascot_A1_poster")`** ——
                //
                // 素材在 `iOS/Resources/mascot_A1_poster.jpg`，是**普通文件**，
                // 不在 Asset Catalog 里（iOS target 下没有 `.xcassets`）。
                // SwiftUI 的 `Image(_:)` 只查 Asset Catalog + bundle 资源名，
                // 对这种「带 .jpg 后缀的裸文件」取不到 → 静默显示空白。
                //
                // `bundledImage` 先按文件路径找，找不到再退回 `UIImage(named:)`，
                // 与首页柴犬主视觉用的是同一个函数，行为一致。
                if let uiImage = bundledImage(MascotSlot.stillImage(for: .ready)) {
                    Image(uiImage: uiImage)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 92, height: 92)
                        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                        .accessibilityHidden(true)
                }

                Text(L("app.name"))
                    .font(A11y.font(22, weight: .bold))
                    .foregroundStyle(AppTheme.textPrimary)

                Text(L("about.tagline"))
                    .font(A11y.font(13))
                    .foregroundStyle(AppTheme.textSecondary)
                    .multilineTextAlignment(.center)
                // 版本号只在「版本与更新」卡片里显示一次，避免重复
            }
            .padding(.top, 8)
            .padding(.bottom, 4)

            // ── 法务文档 ─────────────────────────────────
            settingsGroup(title: "about.legal", icon: "doc.text.fill") {
                VStack(spacing: 0) {
                    linkRow(title: "about.terms", icon: "signature") {
                        openURL(Self.siteRoot.appendingPathComponent("terms.html"))
                    }
                    Divider().background(AppTheme.cardStroke)
                    linkRow(title: "about.privacy", icon: "hand.raised.fill") {
                        openURL(Self.siteRoot.appendingPathComponent("privacy.html"))
                    }
                    Divider().background(AppTheme.cardStroke)
                    linkRow(title: "about.thirdParty", icon: "square.grid.2x2.fill") {
                        openURL(Self.siteRoot.appendingPathComponent("thirdparty.html"))
                    }
                }
            }

            // ── 支持 ─────────────────────────────────────
            settingsGroup(title: "about.support", icon: "lifepreserver.fill") {
                VStack(spacing: 0) {
                    // 纯展示邮箱，不唤起邮件 App（用户明确要求）。
                    // 不带右箭头 = 不可点击，避免误导用户去点。
                    HStack(spacing: 10) {
                        Image(systemName: "envelope.fill")
                            .font(.system(size: 13))
                            .foregroundStyle(AppTheme.accent)
                            .frame(width: 20)
                        Text(L("about.supportEmail"))
                            .font(A11y.font(13, weight: .medium))
                            .foregroundStyle(AppTheme.textPrimary)
                            .textSelection(.enabled)
                        Spacer()
                    }
                    .frame(minHeight: A11y.minTap)
                    Divider().background(AppTheme.cardStroke)
                    linkRow(title: "about.website", icon: "safari.fill") {
                        openURL(Self.siteRoot)
                    }
                }
            }

            // ── 版本与更新 ───────────────────────────────
            settingsGroup(title: "about.update", icon: "arrow.down.circle.fill") {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text(L("about.currentVersion"))
                            .font(A11y.font(13)).foregroundStyle(AppTheme.textPrimary)
                        Spacer()
                        Text(AppVersion.display)
                            .font(A11y.font(13, weight: .semibold))
                            .foregroundStyle(AppTheme.accent)
                    }

                    Button {
                        Task { await performUpdateCheck() }
                    } label: {
                        HStack(spacing: 8) {
                            if isChecking {
                                ProgressView().controlSize(.small).tint(AppTheme.onAccent)
                            } else {
                                Image(systemName: "arrow.clockwise")
                            }
                            Text(isChecking ? L("about.checking") : L("about.checkUpdate"))
                        }
                        .font(A11y.font(14, weight: .semibold))
                        .frame(maxWidth: .infinity, minHeight: A11y.minTap)
                        .foregroundStyle(AppTheme.onAccent)
                        .background(AppTheme.accent)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled(isChecking)
                    .accessibilityIdentifier("about.checkUpdateButton")

                    // ⚠️ **必须告知用户这是唯一的联网动作**
                    // 隐私承诺是"不收集数据"，如果用户以为点这个会泄露什么，
                    // 会削弱信任；反之把网络行为说清楚，反而更可信。
                    Text(L("about.updatePrivacyNote"))
                        .font(A11y.font(11)).foregroundStyle(AppTheme.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            // ── 承诺 ─────────────────────────────────────
            VStack(spacing: 10) {
                promiseRow(icon: "wifi.slash", text: L("about.promise.offline"))
                promiseRow(icon: "hand.raised.fill", text: L("about.promise.noTracking"))
                promiseRow(icon: "creditcard.fill", text: L("about.promise.noAds"))
            }
            .padding(.top, 4)

            Text(L("about.copyright"))
                .font(A11y.font(11)).foregroundStyle(AppTheme.textTertiary)
                .frame(maxWidth: .infinity)
                .padding(.top, 2)
        }
    }

    // MARK: - 组件

    private func settingsGroup<Content: View>(title: String, icon: String,
                                              @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Label(L(title), systemImage: icon)
                .font(A11y.font(14, weight: .semibold)).foregroundStyle(AppTheme.accent)
                .a11yHeading(L(title))
            content()
        }
        .padding(16).frame(maxWidth: .infinity, alignment: .leading)
        .background(AppTheme.card)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
            .stroke(AppTheme.cardStroke, lineWidth: 1))
    }

    /// 链接行（法务文档、联系开发者、官网均在此页打开）
    ///
    /// FAQ 入口不在这里 —— 只在「设置」页保留一处，避免两处重复。
    private func linkRow(title: String, icon: String,
                         action: @escaping () -> Void) -> some View {
        Button(action: action) { rowContent(title: title, icon: icon) }
            .buttonStyle(.plain)
    }

    /// 行内容（图标 + 标题 + 右箭头）
    private func rowContent(title: String, icon: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 13))
                .foregroundStyle(AppTheme.accent)
                .frame(width: 20)
            Text(L(title)).font(A11y.font(13, weight: .medium))
                .foregroundStyle(AppTheme.textPrimary)
            Spacer()
            Image(systemName: "chevron.right")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(AppTheme.textTertiary)
        }
        .frame(minHeight: A11y.minTap)
        .contentShape(Rectangle())
    }

    private func promiseRow(icon: String, text: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(AppTheme.accent)
                .frame(width: 20)
            Text(text).font(A11y.font(12.5))
                .foregroundStyle(AppTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 4)
    }

    // MARK: - 行为

    /// 用 Safari 打开外部链接
    ///
    /// ⚠️ 用 `SFSafariViewController`（而非 `UIApplication.open`）——
    /// 在 App 内展示，用户能看清这是外部网站，信任感更好；
    /// 而且不需要 SafariServices 之外的任何权限。
    private func openURL(_ url: URL) {
        SafariView.open(url)
    }

    private func performUpdateCheck() async {
        isChecking = true
        defer { isChecking = false }

        let result = await UpdateChecker.check(currentVersion: AppVersion.short)
        switch result {
        case .upToDate:
            updateMessage = L("about.update.upToDate")
            showUpdateAlert = true
        case .updateAvailable(let version, _, let url):
            updateMessage = L("about.update.available", version)
            showUpdateAlert = true
            // 有新版本时用系统浏览器打开 App Store 页面
            if url != nil { pendingStoreURL = url }
        case .notOnAppStore:
            updateMessage = L("about.update.notOnStore")
            showUpdateAlert = true
        case .failed:
            updateMessage = L("about.update.failed")
            showUpdateAlert = true
        }
    }

    @State private var pendingStoreURL: URL?

}

/// 轻量 Safari 包装
///
/// 用 `UIViewControllerRepresentable` 包 `SFSafariViewController`。
struct SafariView: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> SFSafariViewController {
        let config = SFSafariViewController.Configuration()
        config.barCollapsingEnabled = true
        let vc = SFSafariViewController(url: url, configuration: config)
        vc.preferredControlTintColor = UIColor(red: 1.0, green: 0.69, blue: 0.125, alpha: 1.0)
        return vc
    }

    func updateUIViewController(_ uiViewController: SFSafariViewController, context: Context) {}

    /// 模态展示
    static func open(_ url: URL) {
        guard let scene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive }),
              let root = scene.keyWindow?.rootViewController else { return }

        let safari = SFSafariViewController(url: url)
        safari.preferredControlTintColor = UIColor(red: 1.0, green: 0.69, blue: 0.125, alpha: 1.0)
        root.present(safari, animated: true)
    }
}
