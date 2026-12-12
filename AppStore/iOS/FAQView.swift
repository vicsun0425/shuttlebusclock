import SwiftUI

/// **常见问题**
///
/// ## 为什么 FAQ 要做在 App 里
///
/// 用户在遇到"到站没提醒"这类问题时，第一反应是打开 App 找答案。
/// 如果只有网页 FAQ，多数用户会在 App Store 页面或反馈邮件里表达不满 ——
/// 那对产品是净损失。
///
/// ## 内容策略
///
/// 只放**用户真正会问**的问题：
/// - 权限相关（为什么需要始终定位）—— 最高频
/// - 功能失效排查（到站没提醒）—— 第二高频
/// - 隐私承诺 —— 决定用户是否敢开权限
///
/// ## 展开动画用原生做法
///
/// 用 `DisclosureGroup` 的替代：`Button` + 条件渲染 + `.transition`。
/// 之所以不用 `DisclosureGroup`，是因为它的展开动画在长文本下有跳动，
/// 而且样式不可控（iOS 16 前无法自定义展开图标）。
struct FAQView: View {
    @Environment(\.dismiss) private var dismiss

    /// 当前展开的条目（单一选择 —— 一次只开一个，避免页面被撑得很长）
    @State private var expanded: FAQItem.ID?

    var body: some View {
        ZStack {
            LinearGradient(colors: [AppTheme.bgTop, AppTheme.bgBottom],
                           startPoint: .top, endPoint: .bottom).ignoresSafeArea()
            ScrollView(showsIndicators: false) {
                content
                    .padding(20)
            }
        }
        .navigationTitle(L("about.faq"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbarBackground(AppTheme.bgTop, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .accessibilityIdentifier("faq.page")
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(L("faq.intro"))
                .font(A11y.font(13))
                .foregroundStyle(AppTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)

            VStack(spacing: 0) {
                ForEach(FAQItem.all) { item in
                    row(item)
                    if item.id != FAQItem.all.last?.id {
                        Divider().background(AppTheme.cardStroke)
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 4)
            .background(AppTheme.card)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(AppTheme.cardStroke, lineWidth: 1))

            // 联系方式只在「关于我们 → 联系开发者」保留一处，
            // 不再在这里重复邮箱卡片（用户反馈多处重复）。
        }
    }

    private func row(_ item: FAQItem) -> some View {
        let isOpen = expanded == item.id
        return VStack(alignment: .leading, spacing: 0) {
            Button {
                withAnimation(.easeInOut(duration: 0.24)) {
                    expanded = isOpen ? nil : item.id
                }
            } label: {
                HStack(alignment: .top, spacing: 10) {
                    Text(L(item.questionKey))
                        .font(A11y.font(14, weight: .medium))
                        .foregroundStyle(AppTheme.textPrimary)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 8)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(AppTheme.textTertiary)
                        .rotationEffect(.degrees(isOpen ? 90 : 0))
                        .padding(.top, 3)
                }
                .padding(.vertical, 14)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("faq.q.\(item.id)")
            .accessibilityLabel(L(item.questionKey))
            .accessibilityHint(isOpen ? L("faq.collapse") : L("faq.expand"))

            if isOpen {
                Text(L(item.answerKey))
                    .font(A11y.font(13))
                    .foregroundStyle(AppTheme.textSecondary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.bottom, 16)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }
}

/// FAQ 条目定义
///
/// ## 为什么用 key 而不是直接写文案
///
/// App 支持中/英/日/韩四种语言，文案必须走 `L()` 本地化。
/// 把 key 集中定义在这里，新增条目时改一处即可。
struct FAQItem: Identifiable {
    let id: String
    let questionKey: String
    let answerKey: String

    static let all: [FAQItem] = [
        FAQItem(id: "free", questionKey: "faq.q.free", answerKey: "faq.a.free"),
        FAQItem(id: "account", questionKey: "faq.q.account", answerKey: "faq.a.account"),
        FAQItem(id: "location", questionKey: "faq.q.location", answerKey: "faq.a.location"),
        FAQItem(id: "notif", questionKey: "faq.q.notif", answerKey: "faq.a.notif"),
        FAQItem(id: "silent", questionKey: "faq.q.silent", answerKey: "faq.a.silent"),
        FAQItem(id: "battery", questionKey: "faq.q.battery", answerKey: "faq.a.battery"),
        FAQItem(id: "network", questionKey: "faq.q.network", answerKey: "faq.a.network"),
        FAQItem(id: "tracking", questionKey: "faq.q.tracking", answerKey: "faq.a.tracking"),
        FAQItem(id: "delete", questionKey: "faq.q.delete", answerKey: "faq.a.delete"),
        FAQItem(id: "watch", questionKey: "faq.q.watch", answerKey: "faq.a.watch"),
        FAQItem(id: "tunnel", questionKey: "faq.q.tunnel", answerKey: "faq.a.tunnel"),
        FAQItem(id: "multi", questionKey: "faq.q.multi", answerKey: "faq.a.multi"),
        FAQItem(id: "care", questionKey: "faq.q.care", answerKey: "faq.a.care"),
        FAQItem(id: "language", questionKey: "faq.q.language", answerKey: "faq.a.language"),
    ]
}
