import SwiftUI

/// 柴犬状态：与 App 真实状态绑定，而非独立贴纸

extension MascotState {
    var statusKey: String {
        switch self {
        case .ready:       return "mascot.ready"
        case .riding:      return "mascot.riding"
        case .approaching: return "mascot.approaching"
        case .arrived:     return "mascot.arrived"
        }
    }

    var statusLine: String { L(statusKey) }

    var badgeKey: String {
        switch self {
        case .ready:       return "badge.ready"
        case .riding:      return "badge.riding"
        case .approaching: return "badge.approaching"
        case .arrived:     return "badge.arrived"
        }
    }

    var badge: String { L(badgeKey) }

    /// 状态徽章底色
    ///
    /// ⚠️ **与锁屏 Live Activity 卡片保持同一套琥珀色**（2026-11-30）。
    /// 原来这里用 `info`(蓝) / `success`(绿) / `warning`(橙)，
    /// 而锁屏卡片已经统一成琥珀 —— 同一个状态在 App 内和锁屏上是两个颜色。
    /// 用户反馈「为什么是绿色的」就是这类不一致的累积结果。
    ///
    /// 色弱友好不靠换色，靠「图标 + 形状」双重编码。
    /// 对比度实测：深色 #FFB020/深棕字 = 10.13:1，浅色 #99600A/白字 = 5.21:1，均达 WCAG AA。
    /// 状态徽章底色 —— **查 `AppPalette` 统一映射表**
    ///
    /// ⚠️ 之前这里自己写了一份 switch（琥珀/琥珀深/琥珀），
    /// 而锁屏卡片那边写的是「琥珀/琥珀深/中性灰」——
    /// **「陪伴中」在 App 是琥珀、在锁屏是灰的**，用户反馈配色不一致。
    /// 现在三处（App 徽章 / 锁屏卡片 / 灵动岛）查同一张表，不可能再分叉。
    var badgeColor: Color {
        AppPalette.color(for: self, scheme: ThemeState.shared.scheme)
    }
}

/// 从 bundle 显式加载图片（Image(name) 对根目录 jpg 解析不稳定）
func bundledImage(_ name: String) -> UIImage? {
    if let path = Bundle.main.path(forResource: name, ofType: "jpg"),
       let img = UIImage(contentsOfFile: path) {
        return img
    }
    return UIImage(named: name)
}

/// 大图柴犬主视觉：静态图垫底，有状态视频时叠加静音循环层
struct MascotImageView: View {
    let state: MascotState
    var size: CGFloat = 150

    @State private var animate = false
    @State private var videoReady = false
    /// 跨姿势家族切换时的交叉淡化进度（0 = 旧状态，1 = 新状态）
    @State private var transitionProgress: CGFloat = 1
    /// 切换瞬间保留的旧状态 poster 名，用于交叉淡化
    @State private var previousPosterName: String?
    @Environment(\.scenePhase) private var scenePhase

    private var cornerRadius: CGFloat { size * 0.22 }

    /// 该状态是否有可用视频资源（决定静态图是否要淡出让位）
    ///
    /// 注意：这里不读系统的 Reduce Motion 开关。用户明确希望柴犬动画始终播放，
    /// 即使系统开了「减弱动态效果」也不降级成静态图（静态图仍作为加载兜底保留）。
    private var hasVideo: Bool {
        MascotSlot.availableVideo(for: state) != nil
    }

    /// 静态图永远在底层：视频首帧未就绪、资源缺失、Reduce Motion 降级时都不会白屏
    ///
    /// 若该状态配了视频，优先用「视频首帧 poster」（与视频同构图），
    /// 避免淡入前闪出另一个形象的柴犬。
    @ViewBuilder
    private var stillLayer: some View {
        if let posterName = MascotSlot.availablePoster(for: state),
           let poster = bundledImage(posterName) {
            Image(uiImage: poster)
                .resizable()
                .scaledToFill()
                .frame(width: size, height: size)
                .clipped()
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(Color.white.opacity(0.14), lineWidth: 1))
                .opacity(videoReady && hasVideo ? 0 : 1)
                .animation(.easeInOut(duration: 0.25), value: videoReady)
        } else if let uiImage = bundledImage(MascotSlot.stillImage(for: state)) {
            Image(uiImage: uiImage)
                .resizable()
                .scaledToFill()
                .frame(width: size, height: size)
                .clipped()
                .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(Color.white.opacity(0.14), lineWidth: 1))
                .scaleEffect(state == .approaching && animate ? 1.04 : 1.0)
                .animation(
                    state == .approaching
                        ? .easeInOut(duration: 0.6).repeatForever(autoreverses: true)
                        : .default,
                    value: animate
                )
                .opacity(videoReady && hasVideo ? 0 : 1)
                .animation(.easeInOut(duration: 0.25), value: videoReady)
        } else {
            ZStack {
                AppTheme.card
                Image(systemName: "dog.circle.fill")
                    .font(.system(size: size * 0.4))
                    .foregroundStyle(AppTheme.accent)
            }
            .frame(width: size, height: size)
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        }
    }

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            stillLayer

            // 有对应资源就叠加循环视频；首帧就绪后淡入，不要求首尾帧一致
            //
            // 注意：判断「是否该播」用 `!= .background`，不能用 `== .active`。
            // iOS 上系统权限弹窗/来电会把 scenePhase 置为 .inactive，此时 App 仍在屏幕上、
            // 视频应当继续播；若按 .active 判断，弹窗一出现视频就永久停住。
            if let name = MascotSlot.availableVideo(for: state),
               let url = Bundle.main.url(forResource: name, withExtension: "mp4") {
                LoopingVideoView(url: url, isActive: scenePhase != .background, isReady: $videoReady)
                    // url 变化必须让 UIViewRepresentable 重建播放器：
                    // 否则 SwiftUI 只调 updateUIView，旧 AVQueuePlayer 仍挂旧视频，
                    // 首帧回调再也不触发 → videoReady 卡在 false → 永远显示静态图。
                    .id(name)
                    .frame(width: size, height: size)
                    .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                        .stroke(Color.white.opacity(0.14), lineWidth: 1))
                    .opacity(videoReady ? 1 : 0)
                    .animation(.easeInOut(duration: 0.3), value: videoReady)
                    .allowsHitTesting(false)
            }

            // 跨姿势家族的交叉淡化层：
            // 两套姿势（侧卧蜷缩 / 俯卧趴着）直接切会跳，
            // 这里让旧状态的 poster 保持不透明、新状态淡入上来，交叉淡化 0.35 秒。
            if let prevPoster = previousPosterName,
               let prevImage = bundledImage(prevPoster) {
                Image(uiImage: prevImage)
                    .resizable()
                    .scaledToFill()
                    .frame(width: size, height: size)
                    .clipped()
                    .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                    .opacity(1 - transitionProgress)
                    .allowsHitTesting(false)
            }

            // 状态徽标（放在图片内部右下角，不再 offset 溢出到右侧文字区）
            //
            // ⚠️ **图标 + 颜色 + 文案 三重编码**：
            // 颜色（琥珀/琥珀深）在红绿色盲下差别很小，靠颜色单独区分状态不可靠。
            // 加一个**形状通道**（点/盾/叹号/对勾）后，色弱用户也能分辨。
            // 图标与颜色都查 `AppPalette`，不会各写各的。
            //
            // 前景色用深色 #1A1208：白字压亮琥珀只有 1.83:1，不达 WCAG AA。
            HStack(spacing: 4) {
                Image(systemName: AppPalette.symbol(for: state))
                    // ⚠️ 图标字号**不随可读性模式放大**：
                    // `A11y.font()` 返回的是 `Font`（没有 `.size` 可读），
                    // 而图标放大后徽章胶囊会被撑破。
                    // 图标只是形状通道，文字才是主要信息，文字已经用 `A11y.font(11)` 缩放了。
                    .font(.system(size: 10, weight: .bold))
                Text(state.badge)
                    .font(A11y.font(11, weight: .bold))
            }
            .foregroundStyle(AppTheme.onStatus)
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(state.badgeColor)
            .clipShape(Capsule())
            .padding(.trailing, 8).padding(.bottom, 8)
                // 徽标要能被读屏读到，也能被 UI 测试查到。
                // ⚠️ 不要在这里加 .accessibilityElement(children: .ignore) ——
                // 那会让它变成独立元素但整体不渲染，测试与读屏都查不到。
                // 直接给 identifier，外层用 .contain 暴露子元素即可。
                .accessibilityIdentifier("mascot.badge")
        }
        .onAppear { animate = true }
        .onChange(of: state) { old, new in
            videoReady = false
            runTransitionIfNeeded(from: old, to: new)
        }
        // 整体标图片语义，**用 .contain 而不是 .combine**：
        // .combine 会把子元素（状态徽标）合并掉，徽标文字就读不到了。
        // ⚠️ 外层不要设 accessibilityLabel —— 设了会覆盖子元素的语义。
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("mascot.hero")
    }

    /// 跨姿势家族时做交叉淡化，把姿态跳变藏进过渡里。
    private func runTransitionIfNeeded(from old: MascotState, to new: MascotState) {
        guard MascotSlot.needsCrossfade(from: old, to: new),
              let prev = MascotSlot.availablePoster(for: old) else {
            previousPosterName = nil
            transitionProgress = 1
            return
        }
        previousPosterName = prev
        withAnimation(.easeInOut(duration: 0.35)) { transitionProgress = 1 }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
            previousPosterName = nil
        }
    }
}
